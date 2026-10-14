"""Encrypted PostgreSQL snapshots; restore only into a new isolated database."""

import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
from datetime import UTC, datetime
from pathlib import Path
from uuid import uuid4

import psycopg
from psycopg import sql
from psycopg.conninfo import conninfo_to_dict


class BackupError(RuntimeError):
    pass


def connection_info(url, *, test=False):
    info = conninfo_to_dict(url.replace("postgresql+psycopg://", "postgresql://", 1))
    if not all(info.get(key) for key in ("host", "dbname", "user", "password")):
        raise BackupError("Explicit target and credentials required")
    if test:
        if info["host"] not in {"localhost", "127.0.0.1", "postgres-test"} or not info[
            "dbname"
        ].endswith("_test"):
            raise BackupError("Tests must target an isolated local *_test database")
    elif info.get("sslmode") != "verify-full" or not info.get("sslrootcert"):
        raise BackupError("Certificate-verified TLS required")
    return info


def postgres_environment(info):
    env = {k: v for k, v in os.environ.items() if not k.startswith("PG")}
    names = {
        "host": "PGHOST",
        "hostaddr": "PGHOSTADDR",
        "port": "PGPORT",
        "dbname": "PGDATABASE",
        "user": "PGUSER",
        "password": "PGPASSWORD",
        "sslmode": "PGSSLMODE",
        "sslrootcert": "PGSSLROOTCERT",
        "sslcert": "PGSSLCERT",
        "sslkey": "PGSSLKEY",
    }
    env.update({names[k]: str(v) for k, v in info.items() if k in names})
    env.update(PGCONNECT_TIMEOUT="10", PGOPTIONS="-c timezone=UTC")
    return env


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as data:
        for chunk in iter(lambda: data.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def run(command, **kwargs):
    try:
        subprocess.run(command, check=True, timeout=3600, stderr=subprocess.DEVNULL, **kwargs)
    except (OSError, subprocess.SubprocessError):
        raise BackupError("Backup tool failed; sensitive diagnostics suppressed") from None


def fingerprint(conn):
    result = {}
    tables = conn.execute(
        "SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename"
    ).fetchall()
    for (name,) in tables:
        digest, count = hashlib.sha256(), 0
        with conn.cursor() as cursor:
            query = sql.SQL(
                'SELECT to_jsonb(t)::text FROM public.{} t ORDER BY to_jsonb(t)::text COLLATE "C"'
            ).format(sql.Identifier(name))
            for (row,) in cursor.stream(query):
                digest.update(row.encode() + b"\n")
                count += 1
        result[name] = {"rows": count, "sha256": digest.hexdigest()}
    return result


def assert_backup_role(conn):
    if not conn.execute(
        "SELECT rolsuper OR rolbypassrls FROM pg_roles WHERE rolname=current_user"
    ).fetchone()[0]:
        raise BackupError("A dedicated read-only BYPASSRLS backup role is required")


def schema_security(conn):
    tables = conn.execute(
        "SELECT c.relname,c.relrowsecurity,c.relforcerowsecurity,r.rolname,"
        "coalesce(c.relacl::text,'') FROM pg_class c "
        "JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_roles r ON r.oid=c.relowner "
        "WHERE n.nspname='public' AND c.relkind='r' ORDER BY c.relname"
    ).fetchall()
    policies = conn.execute(
        "SELECT tablename,policyname,permissive,roles,cmd,qual,with_check FROM pg_policies "
        "WHERE schemaname='public' ORDER BY tablename,policyname"
    ).fetchall()
    triggers = conn.execute(
        "SELECT c.relname,t.tgname,pg_get_triggerdef(t.oid) FROM pg_trigger t "
        "JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace "
        "WHERE n.nspname='public' AND NOT t.tgisinternal ORDER BY c.relname,t.tgname"
    ).fetchall()
    return json.loads(json.dumps({"tables": tables, "policies": policies, "triggers": triggers}))


def archive_snapshot(conn, env, recipient, dump):
    conn.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
    conn.execute("SET LOCAL timezone='UTC'")
    assert_backup_role(conn)
    revision = conn.execute("SELECT version_num FROM alembic_version").fetchall()
    if len(revision) != 1:
        raise BackupError("Ambiguous migration head")
    snapshot = conn.execute("SELECT pg_export_snapshot()").fetchone()[0]
    tables, security = fingerprint(conn), schema_security(conn)
    process = subprocess.Popen(
        ["pg_dump", "--format=custom", "--no-password", "--snapshot=" + snapshot],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    try:
        with dump.open("xb") as encrypted:
            dump.chmod(0o600)
            run(
                ["age", "--encrypt", "--recipient", recipient],
                stdin=process.stdout,
                stdout=encrypted,
            )
        process.stdout.close()
        if process.wait(timeout=60) != 0:
            raise BackupError("PostgreSQL snapshot failed")
    finally:
        if process.poll() is None:
            process.kill()
            process.wait(timeout=10)
    return {
        "format": 1,
        "created_at": datetime.now(UTC).isoformat(),
        "revision": revision[0][0],
        "archive_sha256": sha256(dump),
        "tables": tables,
        "security": security,
    }


def upload_backup(paths, env):
    import boto3

    bucket = env["BACKUP_BUCKET"]
    client = boto3.client(
        "s3",
        region_name=env["BACKUP_REGION"],
        aws_access_key_id=env["BACKUP_ACCESS_KEY"],
        aws_secret_access_key=env["BACKUP_SECRET_KEY"],
    )
    if client.get_bucket_versioning(Bucket=bucket).get("Status") != "Enabled":
        raise BackupError("Backup bucket versioning required")
    block = client.get_public_access_block(Bucket=bucket)["PublicAccessBlockConfiguration"]
    if not all(
        block.get(key) is True
        for key in (
            "BlockPublicAcls",
            "IgnorePublicAcls",
            "BlockPublicPolicy",
            "RestrictPublicBuckets",
        )
    ):
        raise BackupError("Backup bucket must block all public access")
    for path in paths:
        key = "database/" + path.name
        digest = sha256(path)
        client.upload_file(
            str(path),
            bucket,
            key,
            ExtraArgs={"ServerSideEncryption": "AES256", "Metadata": {"sha256": digest}},
        )
        stored = client.head_object(Bucket=bucket, Key=key)
        if (
            stored["ContentLength"] != path.stat().st_size
            or stored.get("Metadata", {}).get("sha256") != digest
        ):
            raise BackupError("Off-site verification failed")


def backup(output, *, upload=False, env=None):
    env = os.environ if env is None else env
    info = connection_info(env["BACKUP_DATABASE_URL"], test=env.get("BACKUP_ENV") == "test")
    recipient = env["BACKUP_RECIPIENT"]
    if not re.fullmatch(r"age1[0-9a-z]{58}", recipient):
        raise BackupError("An age X25519 public recipient is required")
    output.mkdir(mode=0o700, parents=True, exist_ok=True)
    if output.stat().st_mode & 0o077:
        raise BackupError("Backup directory must have mode 0700")
    stem = "buxgalter-" + datetime.now(UTC).strftime("%Y%m%dT%H%M%SZ-") + uuid4().hex[:12]
    dump, manifest = output / (stem + ".dump.age"), output / (stem + ".manifest.age")
    try:
        with psycopg.connect(**info, connect_timeout=10) as conn:
            data = archive_snapshot(conn, postgres_environment(info), recipient, dump)
        with manifest.open("xb") as encrypted:
            manifest.chmod(0o600)
            run(
                ["age", "--encrypt", "--recipient", recipient],
                input=json.dumps(data, sort_keys=True).encode(),
                stdout=encrypted,
            )
    except BaseException:
        dump.unlink(missing_ok=True)
        manifest.unlink(missing_ok=True)
        raise
    if upload:
        upload_backup([dump, manifest], env)
    return {
        "status": "backed_up",
        "archive": dump.name,
        "manifest": manifest.name,
        "off_site": upload,
        "tables": len(data["tables"]),
        "revision": data["revision"],
    }


def assert_restore_target(conn, expected):
    database = conn.execute("SELECT current_database()").fetchone()[0]
    if database != expected or not database.endswith(("_restore", "_restore_test")):
        raise BackupError("Restore requires an explicit NEW *_restore database")
    conn.execute("SELECT pg_advisory_lock(hashtext('ai-buxgalter-restore'))")
    objects = conn.execute(
        "SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace "
        "WHERE n.nspname NOT IN ('pg_catalog','information_schema') "
        "AND n.nspname NOT LIKE 'pg_toast%' AND n.nspname NOT LIKE 'pg_temp%'"
    ).fetchone()[0]
    routines = conn.execute(
        "SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace "
        "WHERE n.nspname NOT IN ('pg_catalog','information_schema')"
    ).fetchone()[0]
    if objects or routines:
        raise BackupError("Restore target is not empty; existing data is never replaced")
    if conn.execute(
        "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() "
        "AND pid <> pg_backend_pid() AND backend_type='client backend'"
    ).fetchone()[0]:
        raise BackupError("Restore target must be isolated from application connections")
    roles = conn.execute(
        "SELECT rolname FROM pg_roles WHERE rolname IN ('ai_buxgalter_owner','ai_buxgalter_app') "
        "AND NOT rolsuper AND NOT rolbypassrls AND NOT rolcreaterole AND NOT rolcreatedb"
    ).fetchall()
    if len(roles) != 2:
        raise BackupError("Provision safe owner and runtime roles before restoring")
    assert_backup_role(conn)


def restore(dump, manifest, identity, expected, work, *, env=None):
    env = os.environ if env is None else env
    info = connection_info(env["RESTORE_DATABASE_URL"], test=env.get("BACKUP_ENV") == "test")
    if info["dbname"] != expected or not expected.endswith(("_restore", "_restore_test")):
        raise BackupError("Explicit new restore database name required")
    if not work.is_dir() or work.stat().st_mode & 0o077:
        raise BackupError("An encrypted restore work directory with mode 0700 is required")
    if identity.stat().st_mode & 0o077:
        raise BackupError("Restore identity must have mode 0600")
    # Authenticate the whole encrypted file before importing any plaintext into PostgreSQL.
    with tempfile.TemporaryDirectory(dir=work, prefix="restore-") as temporary:
        folder = Path(temporary)
        clear_manifest, clear_dump = folder / "manifest.json", folder / "snapshot.dump"
        for source, target in ((manifest, clear_manifest), (dump, clear_dump)):
            with target.open("xb") as output:
                target.chmod(0o600)
                run(["age", "--decrypt", "--identity", str(identity), str(source)], stdout=output)
        if clear_manifest.stat().st_size > 16 * 1024 * 1024:
            raise BackupError("Invalid manifest size")
        data = json.loads(clear_manifest.read_text())
        if data.get("format") != 1 or data.get("archive_sha256") != sha256(dump):
            raise BackupError("Archive and encrypted manifest do not match")
        with psycopg.connect(**info, connect_timeout=10, autocommit=True) as conn:
            assert_restore_target(conn, expected)
            run(
                [
                    "pg_restore",
                    "--dbname",
                    expected,
                    "--single-transaction",
                    "--exit-on-error",
                    "--no-password",
                    str(clear_dump),
                ],
                env=postgres_environment(info),
                stdout=subprocess.DEVNULL,
            )
            conn.execute("SET timezone='UTC'")
            if fingerprint(conn) != data["tables"]:
                raise BackupError("Restored data mismatch; keep database isolated")
            if schema_security(conn) != data["security"]:
                raise BackupError("Restored RLS, grants or triggers mismatch")
            if conn.execute("SELECT version_num FROM alembic_version").fetchall() != [
                (data["revision"],)
            ]:
                raise BackupError("Restored migration head mismatch")
            with conn.transaction():
                conn.execute("UPDATE auth_sessions SET revoked_at=now() WHERE revoked_at IS NULL")
                conn.execute("UPDATE auth_challenges SET used_at=now() WHERE used_at IS NULL")
    return {
        "status": "restored_and_verified",
        "revision": data["revision"],
        "tables": len(data["tables"]),
        "sessions_revoked": True,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    create = sub.add_parser("backup")
    create.add_argument("--output-dir", required=True, type=Path)
    create.add_argument("--upload", action="store_true")
    recover = sub.add_parser("restore")
    for name in ("archive", "manifest", "identity", "work-dir"):
        recover.add_argument("--" + name, required=True, type=Path)
    recover.add_argument("--expected-database", required=True)
    args = parser.parse_args()
    try:
        result = (
            backup(args.output_dir, upload=args.upload)
            if args.action == "backup"
            else restore(
                args.archive, args.manifest, args.identity, args.expected_database, args.work_dir
            )
        )
        print(json.dumps(result, sort_keys=True))
        return 0
    except Exception as error:
        print(
            json.dumps(
                {
                    "status": "failed",
                    "operation": args.action,
                    "error_type": type(error).__name__,
                    "reason": "Operation incomplete. Keep restore target isolated.",
                }
            )
        )
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
