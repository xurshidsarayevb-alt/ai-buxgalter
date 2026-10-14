from functools import lru_cache
from typing import Literal
from urllib.parse import urlsplit

from pydantic import Field, SecretStr, ValidationError, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy.engine import make_url


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env", env_file_encoding="utf-8", extra="ignore", hide_input_in_errors=True
    )

    app_env: Literal["development", "test", "staging", "production"] = "development"
    database_url: SecretStr
    redis_url: SecretStr
    jwt_signing_key: SecretStr
    jwt_issuer: str = "ai-buxgalter"
    jwt_audience: str = "ai-buxgalter-clients"
    access_token_minutes: int = Field(default=15, ge=1, le=60)
    refresh_token_days: int = Field(default=30, ge=1, le=90)
    auth_ip_limit: int = Field(default=30, ge=1, le=300)
    auth_identifier_limit: int = Field(default=10, ge=1, le=100)
    auth_require_verification: bool = False
    auth_delivery_provider: Literal["disabled", "webhook"] = "disabled"
    auth_delivery_url: str | None = None
    auth_delivery_key: SecretStr | None = None

    @model_validator(mode="after")
    def recovery_config(self):
        if self.auth_delivery_provider == "webhook":
            url = urlsplit(self.auth_delivery_url or "")
            if (
                url.scheme != "https"
                or not url.hostname
                or url.username
                or url.password
                or url.query
                or url.fragment
                or not self.auth_delivery_key
                or len(self.auth_delivery_key.get_secret_value()) < 32
            ):
                raise ValueError("Auth delivery requires a fixed HTTPS URL and a secret key")
        if self.app_env in {"staging", "production"} and (
            not self.auth_require_verification or self.auth_delivery_provider != "webhook"
        ):
            raise ValueError("Public deployments require account verification and delivery")
        return self

    ai_provider: Literal["rules", "openai"] = "rules"
    openai_api_key: SecretStr | None = None
    openai_model: str | None = Field(default=None, min_length=1, max_length=100)
    ai_requests_per_minute: int = Field(default=20, ge=1, le=60)

    storage_provider: Literal["filesystem", "s3"] = "filesystem"
    file_storage_path: str = "data/documents"
    s3_endpoint_url: str | None = None
    s3_region: str = "us-east-1"
    s3_bucket: str | None = Field(default=None, min_length=3, max_length=63)
    s3_access_key: SecretStr | None = None
    s3_secret_key: SecretStr | None = None
    ocr_languages: Literal["uzb+rus+eng", "rus+eng", "eng"] = "uzb+rus+eng"
    ocr_requests_per_minute: int = Field(default=5, ge=1, le=30)

    @field_validator("s3_endpoint_url", mode="before")
    @classmethod
    def empty_endpoint(cls, value):
        return None if value == "" else value

    @model_validator(mode="after")
    def storage_config(self):
        if self.storage_provider == "s3":
            if not self.s3_bucket or not self.s3_access_key or not self.s3_secret_key:
                raise ValueError("S3 requires a private bucket and scoped credentials")
            if (
                not self.s3_access_key.get_secret_value().strip()
                or not self.s3_secret_key.get_secret_value().strip()
            ):
                raise ValueError("S3 credentials cannot be blank")
        if self.s3_endpoint_url:
            url = urlsplit(self.s3_endpoint_url)
            if (
                url.scheme not in {"http", "https"}
                or not url.hostname
                or url.username
                or url.password
                or url.query
                or url.fragment
                or url.path not in {"", "/"}
            ):
                raise ValueError("S3 endpoint must be an explicit HTTP(S) origin")
        if self.app_env in {"staging", "production"}:
            if self.storage_provider != "s3":
                raise ValueError("Production documents require private S3 storage")
            if self.s3_endpoint_url and not self.s3_endpoint_url.startswith("https://"):
                raise ValueError("Production storage requires HTTPS")
        return self

    @model_validator(mode="after")
    def ai_config(self):
        if self.ai_provider == "openai" and (
            not self.openai_api_key
            or not self.openai_api_key.get_secret_value().strip()
            or not self.openai_model
            or not self.openai_model.strip()
        ):
            raise ValueError("OpenAI provider needs OPENAI_API_KEY and OPENAI_MODEL")
        return self

    @field_validator("jwt_signing_key")
    @classmethod
    def strong_signing_key(cls, value: SecretStr) -> SecretStr:
        key = value.get_secret_value()
        if len(key.encode()) < 32 or len(set(key)) < 12 or "change-me" in key.lower():
            raise ValueError("JWT_SIGNING_KEY must be a generated secret of at least 32 bytes")
        return value

    cors_origins: list[str] = Field(default_factory=lambda: ["http://localhost:3000"])
    allowed_hosts: list[str] = Field(default_factory=lambda: ["localhost", "127.0.0.1"])
    docs_enabled: bool = True
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR"] = "INFO"
    db_pool_size: int = Field(default=5, ge=1, le=50)
    db_max_overflow: int = Field(default=5, ge=0, le=50)
    dependency_timeout_seconds: float = Field(default=2.0, gt=0, le=10)

    @field_validator("database_url")
    @classmethod
    def valid_database_url(cls, value: SecretStr) -> SecretStr:
        try:
            url = make_url(value.get_secret_value())
            if url.drivername != "postgresql+psycopg" or not url.host or not url.database:
                raise ValueError
        except Exception:
            raise ValueError(
                "DATABASE_URL must use postgresql+psycopg with host and database"
            ) from None
        return value

    @field_validator("redis_url")
    @classmethod
    def valid_redis_url(cls, value: SecretStr) -> SecretStr:
        try:
            url = urlsplit(value.get_secret_value())
            if url.scheme not in {"redis", "rediss"} or not url.hostname or url.port == 0:
                raise ValueError
        except ValueError:
            raise ValueError("REDIS_URL must use redis or rediss with a host") from None
        return value

    @field_validator("cors_origins")
    @classmethod
    def explicit_origins(cls, values: list[str]) -> list[str]:
        for origin in values:
            url = urlsplit(origin)
            if (
                url.scheme not in {"http", "https"}
                or not url.hostname
                or url.username
                or url.password
                or url.path
                or url.query
                or url.fragment
                or "*" in origin
            ):
                raise ValueError("CORS_ORIGINS must contain explicit origins without paths")
        return values

    @field_validator("allowed_hosts")
    @classmethod
    def explicit_hosts(cls, values: list[str]) -> list[str]:
        if not values or any(not h or "*" in h or "/" in h or ":" in h for h in values):
            raise ValueError("ALLOWED_HOSTS must contain explicit hostnames")
        return values

    @model_validator(mode="after")
    def production_guards(self) -> "Settings":
        if self.app_env in {"staging", "production"}:
            db = make_url(self.database_url.get_secret_value())
            redis = urlsplit(self.redis_url.get_secret_value())
            forbidden = {"postgres", "password", "changeme", "dev-only-password"}
            if not db.password or db.password.lower() in forbidden or len(db.password) < 16:
                raise ValueError("Production requires a non-default database password (16+ chars)")
            if db.query.get("sslmode") != "verify-full":
                raise ValueError("Production DATABASE_URL requires sslmode=verify-full")
            if redis.scheme != "rediss" or not redis.password or len(redis.password) < 16:
                raise ValueError("Production Redis requires TLS and a password (16+ chars)")
            if redis.password.lower() in forbidden:
                raise ValueError("Production Redis cannot use a default password")
            if redis.query or redis.fragment:
                raise ValueError("Production Redis cannot override TLS verification in its URL")
            if self.docs_enabled:
                raise ValueError("Public API documentation must be disabled in production")
            if any(not origin.startswith("https://") for origin in self.cors_origins):
                raise ValueError("Production CORS origins must use HTTPS")
        return self


@lru_cache
def get_settings() -> Settings:
    try:
        return Settings()
    except ValidationError as exc:
        fields = sorted({".".join(map(str, e["loc"])) or "configuration" for e in exc.errors()})
        raise RuntimeError("Invalid configuration: " + ", ".join(fields)) from None
