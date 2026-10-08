import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock

from app.core.resources import Resources, expected_schema_revision


def resource():
    return Resources(
        engine=SimpleNamespace(dispose=AsyncMock()),
        sessions=None,
        redis=SimpleNamespace(aclose=AsyncMock()),
        expected_revision="0001_foundation",
    )


def test_revision_matches_baseline():
    assert expected_schema_revision() == "0005_expenses_debts"


async def test_readiness_requires_both_dependencies():
    r = resource()
    r.postgres_ready = AsyncMock(return_value=True)
    r.redis_ready = AsyncMock(return_value=False)
    assert await r.ready(0.1) is False
    r.redis_ready = AsyncMock(return_value=True)
    assert await r.ready(0.1) is True


async def test_readiness_timeout_and_errors_fail_closed():
    r = resource()

    async def slow():
        await asyncio.sleep(10)
        return True

    r.postgres_ready = slow
    r.redis_ready = AsyncMock(side_effect=RuntimeError("secret DSN"))
    assert await asyncio.wait_for(r.ready(0.01), timeout=0.5) is False


async def test_shutdown_disposes_database_even_when_redis_close_fails():
    import pytest

    r = resource()
    r.redis.aclose.side_effect = RuntimeError("connection failure")
    with pytest.raises(RuntimeError):
        await r.close()
    r.engine.dispose.assert_awaited_once()
