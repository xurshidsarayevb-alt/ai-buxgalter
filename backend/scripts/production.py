"""Create private deployment settings and validate them without contacting providers."""

import argparse
import json
import os
import re
import secrets
import ssl
from pathlib import Path
from urllib.parse import urlsplit

from sqlalchemy.engine import make_url

from app.core.config import Settings

ROOT = Path(__file__).resolve().parents[2]


def read_env(path):
    if path.stat().st_mode & 0o077:
        raise ValueError("Deployment environment must have mode 0600")
    values = {}
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        key, separator, value = line.partition("=")
        if not separator or not re.fullmatch(r"[A-Z][A-Z0-9_]*", key) or key in values:
            raise ValueError("Malformed or duplicate environment key")
        if value.startswith("'") and value.endswith("'"):
            value = value[1:-1]
        if any(character in value for character in ("\n", "\r", "\0", "$", "'")):
            raise ValueError("Use URL encoding; interpolation is forbidden")
        if "SET_" in value or "GENERATE_" in value:
            raise ValueError("Replace all deployment placeholders")
        values[key] = value
    return values


def initialize(path):
    content = (ROOT / "infra/production.env.example").read_text()
    for marker, secret in {
        "GENERATE_JWT_KEY": secrets.token_urlsafe(48),
        "GENERATE_BFF_KEY": secrets.token_hex(32),
        "GENERATE_OWNER_PASSWORD": secrets.token_urlsafe(36),
        "GENERATE_APP_PASSWORD": secrets.token_urlsafe(36),
    }.items():
        content = content.replace(marker, secret)
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w") as output:
        output.write(content)


def validate(values, root=ROOT):
    if values.get("APP_ENV") != "production":
        raise ValueError("Production environment must be explicit")
    if not re.fullmatch(r"[a-f0-9]{40}", values.get("RELEASE_ID", "")):
        raise ValueError("Use a full verified commit SHA")
    for key in ("APP_DOMAIN", "API_DOMAIN"):
        if not re.fullmatch(r"[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?\.[a-z]{2,}", values[key]):
            raise ValueError("Explicit public DNS hostnames required")
    if values["APP_DOMAIN"] == values["API_DOMAIN"]:
        raise ValueError("App and API require separate hostnames")
    if values["APP_ORIGIN"] != "https://" + values["APP_DOMAIN"]:
        raise ValueError("APP_ORIGIN must match APP_DOMAIN")
    config = {key.lower(): value for key, value in values.items()}
    for key in ("cors_origins", "allowed_hosts"):
        config[key] = json.loads(config[key])
    settings = Settings(_env_file=None, **config)
    if settings.cors_origins != [values["APP_ORIGIN"]]:
        raise ValueError("CORS must name only this web origin")
    if set(settings.allowed_hosts) != {values["API_DOMAIN"], "backend", "localhost", "127.0.0.1"}:
        raise ValueError("ALLOWED_HOSTS must match the proxy and readiness probes")
    urls = {
        key: make_url(values[key])
        for key in (
            "ADMIN_DATABASE_URL",
            "MIGRATION_DATABASE_URL",
            "DATABASE_URL",
            "BACKUP_DATABASE_URL",
        )
    }
    if len({(u.host, u.port or 5432, u.database) for u in urls.values()}) != 1:
        raise ValueError("All database URLs must target the same database")
    for url in urls.values():
        if (
            url.query.get("sslmode") != "verify-full"
            or url.query.get("sslrootcert") != "/run/certs/ca-bundle.pem"
            or not url.password
            or len(url.password) < 16
        ):
            raise ValueError("Every database connection needs verified TLS and a strong password")
    if urls["DATABASE_URL"].username != "ai_buxgalter_app":
        raise ValueError("Runtime requires the restricted app role")
    if urls["MIGRATION_DATABASE_URL"].username != "ai_buxgalter_owner":
        raise ValueError("Migrations require the owner role")
    if len({url.username for url in urls.values()}) != 4:
        raise ValueError("Admin, owner, app and backup identities must be separate")
    for key, password_key in (
        ("DATABASE_URL", "DB_APP_PASSWORD"),
        ("MIGRATION_DATABASE_URL", "DB_OWNER_PASSWORD"),
    ):
        if urls[key].password != values[password_key]:
            raise ValueError("Role passwords and connection URLs must match")
    redis = [urlsplit(values[key]) for key in ("REDIS_URL", "WEB_REDIS_URL")]
    if any(
        u.scheme != "rediss" or not u.password or len(u.password) < 16 or u.query or u.fragment
        for u in redis
    ):
        raise ValueError("Redis requires verified TLS without option overrides")
    if (redis[0].hostname, redis[0].port, redis[0].path) == (
        redis[1].hostname,
        redis[1].port,
        redis[1].path,
    ):
        raise ValueError("Web and API require separate Redis DBs or instances")
    if not re.fullmatch(r"[a-f0-9]{64}", values["BFF_SESSION_KEY"]):
        raise ValueError("BFF requires a generated 32-byte hex key")
    if (
        len(
            {
                values[k]
                for k in (
                    "JWT_SIGNING_KEY",
                    "BFF_SESSION_KEY",
                    "DB_OWNER_PASSWORD",
                    "DB_APP_PASSWORD",
                )
            }
        )
        != 4
    ):
        raise ValueError("Service keys must be independent")
    if not re.fullmatch(r"age1[0-9a-z]{58}", values["BACKUP_RECIPIENT"]):
        raise ValueError("Use an age X25519 public recipient")
    if not values["BACKUP_BUCKET"] or values["BACKUP_BUCKET"] == values["S3_BUCKET"]:
        raise ValueError("Backups require a separate private bucket")
    if not values["BACKUP_ACCESS_KEY"] or not values["BACKUP_SECRET_KEY"]:
        raise ValueError("Separate backup bucket credentials required")
    ssl.create_default_context(cafile=str(root / "secrets/ca-bundle.pem"))
    return {
        "status": "configuration_valid",
        "app_origin": values["APP_ORIGIN"],
        "api_origin": "https://" + values["API_DOMAIN"],
        "release": values["RELEASE_ID"],
        "note": "Offline check only; connectivity and restore drill are separate gates",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["init", "check"])
    parser.add_argument("--env-file", type=Path, default=ROOT / ".env.production")
    args = parser.parse_args()
    try:
        if args.action == "init":
            initialize(args.env_file)
            print("Private template created. Fill provider details; existing files are preserved.")
        else:
            print(json.dumps(validate(read_env(args.env_file)), indent=2))
    except Exception as error:
        print(
            f"Deployment {args.action} failed ({type(error).__name__}). "
            "Check required fields, permissions and CA bundle. No services changed."
        )
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
