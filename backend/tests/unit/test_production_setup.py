import shutil
import ssl
from pathlib import Path

import certifi
import pytest

from scripts.production import initialize, read_env, validate


def test_private_template_and_no_overwrite(tmp_path):
    path = tmp_path / "deploy.env"
    initialize(path)
    original = path.read_bytes()
    assert path.stat().st_mode & 0o777 == 0o600
    with pytest.raises(FileExistsError):
        initialize(path)
    assert path.read_bytes() == original
    with pytest.raises(ValueError, match="placeholders"):
        read_env(path)
    values = dict(
        line.split("=", 1)
        for line in path.read_text().splitlines()
        if line and not line.startswith("#")
    )
    keys = [
        values[k]
        for k in ("JWT_SIGNING_KEY", "BFF_SESSION_KEY", "DB_OWNER_PASSWORD", "DB_APP_PASSWORD")
    ]
    assert len(set(keys)) == 4 and min(map(len, keys)) >= 48


@pytest.mark.parametrize("content", ["KEY=one\nKEY=two", "KEY=$(command)", "INVALID LINE"])
def test_env_rejects_interpolation_duplicates_and_malformed_input(tmp_path, content):
    path = tmp_path / "private.env"
    path.write_text(content)
    path.chmod(0o600)
    with pytest.raises(ValueError):
        read_env(path)


def production_values(tmp_path):
    path = tmp_path / "private.env"
    initialize(path)
    text = path.read_text()
    replacements = {
        "SET_VERIFIED_COMMIT_SHA": "a" * 40,
        "SET_APP_DOMAIN": "app.example.com",
        "SET_API_DOMAIN": "api.example.com",
        "SET_CERTIFICATE_EMAIL": "ops@example.com",
        "SET_DBA_USER": "test_admin",
        "SET_DBA_PASSWORD": "synthetic-admin-password",
        "SET_DB_HOST": "db.example.com",
        "SET_DB_NAME": "buxgalter",
        "SET_REDIS_PASSWORD": "synthetic-redis-password",
        "SET_REDIS_HOST": "redis.example.com",
        "SET_DELIVERY_HOST": "notify.example.com",
        "SET_DELIVERY_BEARER_SECRET": "synthetic-delivery-key-at-least-32-characters",
        "SET_PRIVATE_DOCUMENT_BUCKET": "private-documents",
        "SET_DOCUMENT_ACCESS_KEY": "synthetic-docs-access",
        "SET_DOCUMENT_SECRET_KEY": "synthetic-docs-secret",
        "SET_BACKUP_USER": "test_backup",
        "SET_BACKUP_PASSWORD": "synthetic-backup-password",
        "SET_AGE_PUBLIC_RECIPIENT": "age1" + "q" * 58,
        "SET_BACKUP_BUCKET": "private-backups",
        "SET_BACKUP_ACCESS_KEY": "test-backup-access",
        "SET_BACKUP_SECRET_KEY": "test-backup-secret",
    }
    for key, value in replacements.items():
        text = text.replace(key, value)
    path.write_text(text)
    (tmp_path / "secrets").mkdir()
    shutil.copyfile(
        Path(ssl.get_default_verify_paths().cafile or certifi.where()),
        tmp_path / "secrets/ca-bundle.pem",
    )
    return read_env(path)


def test_complete_config_checked_without_connecting(tmp_path):
    values = production_values(tmp_path)
    result = validate(values, tmp_path)
    assert result["status"] == "configuration_valid"
    assert values["JWT_SIGNING_KEY"] not in str(result)


@pytest.mark.parametrize(
    "mutation",
    [
        {"WEB_REDIS_URL": "rediss://:synthetic-redis-password@redis.example.com:6379/0"},
        {
            "WEB_REDIS_URL": "rediss://:synthetic-redis-password@redis.example.com:6379/1?ssl_check_hostname=false"
        },
        {"BACKUP_BUCKET": "private-documents"},
        {"APP_ORIGIN": "https://wrong.example.com"},
        {"DB_APP_PASSWORD": "another-synthetic-password"},
    ],
)
def test_dangerous_production_config_rejected(tmp_path, mutation):
    with pytest.raises(ValueError):
        validate(production_values(tmp_path) | mutation, tmp_path)
