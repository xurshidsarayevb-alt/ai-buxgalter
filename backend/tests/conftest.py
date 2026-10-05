from dataclasses import dataclass

import pytest

from app.core.config import Settings
from app.main import create_app

pytest_plugins = ("tests.integration_gate",)


@dataclass
class FakeResources:
    healthy: bool = True
    closed: bool = False

    async def ready(self, deadline_seconds: float) -> bool:
        return self.healthy

    async def validate_app_role(self):
        return None

    async def close(self) -> None:
        self.closed = True


@pytest.fixture
def settings():
    return Settings(
        _env_file=None,
        jwt_signing_key="phase2-tests-32bytes-8Fv3Kj5Lq9Nm6sZx",
        app_env="test",
        database_url="postgresql+psycopg://test:test@localhost/ai_buxgalter_test",
        redis_url="redis://localhost:6379/15",
        allowed_hosts=["testserver", "localhost"],
    )


@pytest.fixture
def resources():
    return FakeResources()


@pytest.fixture
def app(settings, resources):
    return create_app(settings, resource_factory=lambda _: resources)
