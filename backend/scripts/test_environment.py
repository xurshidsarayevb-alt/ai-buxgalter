"""Validate isolated integration targets before any connection or migration."""

from collections.abc import Mapping
from dataclasses import dataclass
from urllib.parse import urlsplit

from sqlalchemy.engine import make_url

REQUIRED_VARIABLES = (
    "TEST_DATABASE_URL",
    "TEST_OWNER_DATABASE_URL",
    "TEST_APP_DATABASE_URL",
    "TEST_REDIS_URL",
)


class TestEnvironmentError(ValueError):
    __test__ = False


@dataclass(frozen=True, repr=False)
class TestEnvironment:
    __test__ = False
    admin_url: str
    owner_url: str
    app_url: str
    redis_url: str


def validate_test_environment(
    environ: Mapping[str, str], *, required: bool = False
) -> TestEnvironment | None:
    values = {name: environ.get(name, "") for name in REQUIRED_VARIABLES}
    if not any(values.values()) and not required:
        return None
    missing = [name for name, value in values.items() if not value]
    if missing:
        raise TestEnvironmentError(
            "Missing isolated integration configuration: " + ", ".join(missing)
        )

    urls = []
    for name in REQUIRED_VARIABLES[:3]:
        try:
            url = make_url(values[name])
            valid = (
                url.drivername == "postgresql+psycopg"
                and url.host
                and url.username
                and url.password
                and url.database
                and url.database.endswith("_test")
                and (url.port is None or 1 <= url.port <= 65535)
                # libpq query options such as host/dbname/service could override the URL target.
                and not (set(url.query) - {"sslmode", "sslrootcert"})
            )
        except Exception:
            valid = False
        if not valid:
            raise TestEnvironmentError(
                name + " must identify an isolated PostgreSQL _test database with credentials"
            ) from None
        urls.append(url)

    targets = {(url.host.lower(), url.port or 5432, url.database) for url in urls}
    if len(targets) != 1:
        raise TestEnvironmentError("Admin, owner and app URLs must target the same _test database")
    if urls[1].username != "ai_buxgalter_owner" or urls[2].username != "ai_buxgalter_app":
        raise TestEnvironmentError("Owner and app URLs must use the dedicated restricted roles")
    if urls[0].username in {urls[1].username, urls[2].username}:
        raise TestEnvironmentError("The test administrator must use a separate role")
    if any(len(url.password) < 16 for url in urls[1:]):
        raise TestEnvironmentError(
            "Owner and app test passwords must contain at least 16 characters"
        )

    try:
        redis = urlsplit(values["TEST_REDIS_URL"])
        valid = (
            redis.scheme in {"redis", "rediss"}
            and redis.hostname
            and (redis.port is None or 1 <= redis.port <= 65535)
            and redis.path == "/15"
            and not redis.query
            and not redis.fragment
        )
    except ValueError:
        valid = False
    if not valid:
        raise TestEnvironmentError("TEST_REDIS_URL must explicitly select dedicated Redis DB 15")
    return TestEnvironment(*(values[name] for name in REQUIRED_VARIABLES))
