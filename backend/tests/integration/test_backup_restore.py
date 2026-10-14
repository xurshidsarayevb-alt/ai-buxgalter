import json
import os
import subprocess
from pathlib import Path
from uuid import uuid4

import psycopg
import pytest
from psycopg import sql
from sqlalchemy.engine import make_url

from scripts.backup import BackupError, backup, restore
from tests.integration.test_sales_cash import setup
from tests.integration.test_sync import client, real_settings  # noqa: F401

pytestmark = pytest.mark.integration


def test_encrypted_backup_restores_data_policies_grants_and_triggers(client, tmp_path):  # noqa: F811
    setup(client)
    source = make_url(os.environ["TEST_DATABASE_URL"])
    name = "aib_" + uuid4().hex[:12] + "_restore_test"
    target = source.set(database=name, drivername="postgresql")
    identity = tmp_path / "age-key.txt"
    subprocess.run(["age-keygen", "-o", str(identity)], check=True, capture_output=True)
    identity.chmod(0o600)
    recipient = subprocess.check_output(["age-keygen", "-y", str(identity)], text=True).strip()
    output, work = tmp_path / "encrypted", tmp_path / "work"
    work.mkdir(mode=0o700)
    env = {
        "BACKUP_ENV": "test",
        "BACKUP_DATABASE_URL": source.render_as_string(hide_password=False),
        "BACKUP_RECIPIENT": recipient,
        "RESTORE_DATABASE_URL": target.render_as_string(hide_password=False),
    }
    archived = backup(output, env=env)
    dump, manifest = output / archived["archive"], output / archived["manifest"]
    assert dump.read_bytes().startswith(b"age-encryption.org/v1")
    with psycopg.connect(
        source.set(drivername="postgresql").render_as_string(hide_password=False), autocommit=True
    ) as admin:
        admin.execute(sql.SQL("CREATE DATABASE {} TEMPLATE template0").format(sql.Identifier(name)))
        try:
            report = restore(dump, manifest, identity, name, work, env=env)
            assert report["status"] == "restored_and_verified" and report["tables"] >= 25
            with psycopg.connect(target.render_as_string(hide_password=False)) as restored:
                assert (
                    restored.execute("SELECT count(*) FROM inventory_transactions").fetchone()[0]
                    > 0
                )
                assert (
                    restored.execute(
                        "SELECT count(*) FROM auth_sessions WHERE revoked_at IS NULL"
                    ).fetchone()[0]
                    == 0
                )
                assert restored.execute(
                    "SELECT relrowsecurity AND relforcerowsecurity FROM pg_class "
                    "WHERE relname='audit_events'"
                ).fetchone()[0]
            with pytest.raises(BackupError, match="not empty"):
                restore(dump, manifest, identity, name, work, env=env)
            assert not list(work.iterdir())
            if path := os.environ.get("BACKUP_REPORT_PATH"):
                Path(path).write_text(json.dumps(report, indent=2) + "\n")
        finally:
            admin.execute(sql.SQL("DROP DATABASE {} WITH (FORCE)").format(sql.Identifier(name)))
