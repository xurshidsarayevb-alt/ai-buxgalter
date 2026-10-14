import pytest

from scripts import backup as module
from scripts.backup import BackupError, connection_info, postgres_environment


@pytest.mark.parametrize(
    "url,test",
    [
        ("postgresql://backup:synthetic-password@db.example/live", False),
        ("postgresql://backup:synthetic-password@db.example/live?sslmode=require", False),
        ("postgresql://backup:synthetic-password@db.example/live?sslmode=verify-full", False),
        ("postgresql://test:synthetic-password@localhost/live", True),
        ("postgresql://test:synthetic-password@remote.example/aib_test", True),
    ],
)
def test_backup_target_tls_and_test_isolation(url, test):
    with pytest.raises(BackupError):
        connection_info(url, test=test)


def test_process_environment_cannot_override_database_or_tls(monkeypatch):
    monkeypatch.setenv("PGHOST", "another-host")
    monkeypatch.setenv("PGSERVICE", "unsafe-service")
    monkeypatch.setenv("PGSSLMODE", "disable")
    info = connection_info(
        "postgresql://backup:synthetic-password@db.example/live"
        "?sslmode=verify-full&sslrootcert=/certs/root.pem"
    )
    env = postgres_environment(info)
    assert env["PGHOST"] == "db.example" and env["PGSSLMODE"] == "verify-full"
    assert "PGSERVICE" not in env


def test_failed_snapshot_removes_incomplete_outputs(tmp_path, monkeypatch):
    class Connection:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            pass

    monkeypatch.setattr(module.psycopg, "connect", lambda **kwargs: Connection())

    def failed(conn, env, recipient, path):
        path.write_bytes(b"incomplete-ciphertext")
        raise BackupError("snapshot failure")

    monkeypatch.setattr(module, "archive_snapshot", failed)
    output = tmp_path / "backup"
    with pytest.raises(BackupError):
        module.backup(
            output,
            env={
                "BACKUP_ENV": "test",
                "BACKUP_RECIPIENT": "age1" + "q" * 58,
                "BACKUP_DATABASE_URL": "postgresql://test:test@localhost/aib_test",
            },
        )
    assert not list(output.iterdir())


def test_restore_rejects_live_target_before_decryption_or_connection(tmp_path, monkeypatch):
    def forbidden(*args, **kwargs):
        pytest.fail("Unsafe restore attempted a command or connection")

    monkeypatch.setattr(module, "run", forbidden)
    monkeypatch.setattr(module.psycopg, "connect", forbidden)
    with pytest.raises(BackupError):
        module.restore(
            tmp_path / "dump",
            tmp_path / "manifest",
            tmp_path / "identity",
            "live",
            tmp_path,
            env={
                "RESTORE_DATABASE_URL": "postgresql://admin:synthetic-password@db.example/live"
                "?sslmode=verify-full&sslrootcert=/certs/root.pem"
            },
        )


def test_restore_rejects_shared_work_directory(tmp_path):
    work = tmp_path / "work"
    work.mkdir(mode=0o755)
    with pytest.raises(BackupError, match="0700"):
        module.restore(
            tmp_path / "dump",
            tmp_path / "manifest",
            tmp_path / "identity",
            "isolated_restore",
            work,
            env={
                "RESTORE_DATABASE_URL": "postgresql://admin:synthetic-password@db.example/isolated_restore"
                "?sslmode=verify-full&sslrootcert=/certs/root.pem"
            },
        )
    assert not list(work.iterdir())
