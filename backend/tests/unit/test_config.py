import pytest
from pydantic import ValidationError

from app.core.config import Settings, get_settings


def config(**overrides):
    values = {
        "_env_file": None,
        "jwt_signing_key": "phase2-tests-32bytes-8Fv3Kj5Lq9Nm6sZx",
        "database_url": "postgresql+psycopg://test:test@localhost/db",
        "redis_url": "redis://localhost:6379/0",
    }
    return Settings(**(values | overrides))


@pytest.mark.parametrize("url", ["sqlite:///file.db", "postgresql://localhost/db", "not-a-url"])
def test_postgres_driver_is_required(url):
    with pytest.raises(ValidationError):
        config(database_url=url)


@pytest.mark.parametrize("origin", ["*", "https://*.example.com", "https://example.com/path"])
def test_cors_cannot_use_wildcards_or_paths(origin):
    with pytest.raises(ValidationError):
        config(cors_origins=[origin])


@pytest.mark.parametrize("url", ["http://localhost", "redis:///0", "redis://localhost:invalid"])
def test_redis_url_validation(url):
    with pytest.raises(ValidationError):
        config(redis_url=url)


def test_production_rejects_dev_configuration():
    with pytest.raises(ValidationError):
        config(app_env="production")


def production_values():
    return {
        "app_env": "production",
        "auth_require_verification": True,
        "auth_delivery_provider": "webhook",
        "auth_delivery_url": "https://notify.example/messages",
        "auth_delivery_key": "test-delivery-key-with-at-least-32-characters",
        "storage_provider": "s3",
        "s3_bucket": "test-private-documents",
        "s3_access_key": "test-access",
        "s3_secret_key": "test-secret",
        "docs_enabled": False,
        "database_url": "postgresql+psycopg://app:random-long-test-password@db.example/db?sslmode=verify-full",
        "redis_url": "rediss://:random-long-test-password@redis.example:6379/0",
        "cors_origins": ["https://app.example"],
        "allowed_hosts": ["api.example"],
    }


def test_secure_production_configuration_is_accepted():
    assert config(**production_values()).app_env == "production"


@pytest.mark.parametrize(
    "override",
    [
        {"docs_enabled": True},
        {"cors_origins": ["http://app.example"]},
        {"database_url": "postgresql+psycopg://app:random-long-test-password@db.example/db"},
        {"redis_url": "redis://:random-long-test-password@redis.example:6379/0"},
        {
            "redis_url": "rediss://:random-long-test-password@redis.example:6379/0?ssl_cert_reqs=none"
        },
        {"allowed_hosts": ["*"]},
    ],
)
def test_production_guards(override):
    with pytest.raises(ValidationError):
        config(**(production_values() | override))


def test_secrets_are_not_in_settings_representation():
    settings = config(database_url="postgresql+psycopg://test:sensitive-token@localhost/db")
    assert "sensitive-token" not in repr(settings)


def test_startup_configuration_error_hides_input(monkeypatch):
    monkeypatch.setenv("DATABASE_URL", "invalid-secret-connection-string")
    monkeypatch.setenv("REDIS_URL", "redis://localhost/0")
    get_settings.cache_clear()
    try:
        with pytest.raises(RuntimeError) as error:
            get_settings()
        assert "invalid-secret" not in str(error.value)
        assert "database_url" in str(error.value)
    finally:
        get_settings.cache_clear()
