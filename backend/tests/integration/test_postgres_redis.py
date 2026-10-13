import os
import subprocess
import sys
from pathlib import Path
from uuid import uuid4

import pytest
from sqlalchemy import text

from app.core.config import Settings
from app.core.resources import create_resources
from app.db.session import transaction_session
from scripts.test_environment import validate_test_environment

pytestmark = pytest.mark.integration


@pytest.fixture
def integration_settings():
    targets = validate_test_environment(os.environ)
    if targets is None:
        pytest.skip("Dedicated TEST_DATABASE_URL and TEST_REDIS_URL are required")
    return Settings(
        _env_file=None,
        jwt_signing_key="phase2-tests-32bytes-8Fv3Kj5Lq9Nm6sZx",
        app_env="test",
        database_url=targets.admin_url,
        redis_url=targets.redis_url,
        allowed_hosts=["testserver", "localhost"],
    )


def migrate(settings, *args):
    env = dict(os.environ)
    env.update(
        {
            "APP_ENV": "test",
            "DATABASE_URL": os.environ["TEST_OWNER_DATABASE_URL"],
            "JWT_SIGNING_KEY": "phase2-tests-32bytes-8Fv3Kj5Lq9Nm6sZx",
            "REDIS_URL": settings.redis_url.get_secret_value(),
        }
    )
    process = subprocess.run(
        [sys.executable, "-m", "alembic", *args],
        cwd=Path(__file__).resolve().parents[2],
        env=env,
        capture_output=True,
        text=True,
    )
    # Do not print dependency exception details or connection strings on failure.
    assert process.returncode == 0, "Migration command failed; inspect the isolated test services"


async def test_real_migration_round_trip_and_readiness(integration_settings):
    settings = integration_settings
    migrate(settings, "upgrade", "head")
    resources = create_resources(settings)
    try:
        assert await resources.ready(5)
        # The round-trip is destructive and only runs against validated disposable
        # _test services. Remove posted fixtures before a data-loss-guarded downgrade.
        async with resources.engine.begin() as conn:
            await conn.execute(text("TRUNCATE users, companies CASCADE"))
        migrate(settings, "downgrade", "base")
        assert not await resources.postgres_ready()
        migrate(settings, "upgrade", "head")
        migrate(settings, "check")
        assert await resources.ready(5)
        async with resources.engine.connect() as conn:
            names = (
                (
                    await conn.execute(
                        text("SELECT tablename FROM pg_tables WHERE schemaname='public'")
                    )
                )
                .scalars()
                .all()
            )
            assert set(names) == {
                "alembic_version",
                "users",
                "auth_sessions",
                "refresh_tokens",
                "auth_challenges",
                "auth_events",
                "companies",
                "company_memberships",
                "branches",
                "audit_events",
                "membership_scopes",
                "product_categories",
                "products",
                "warehouses",
                "business_operations",
                "inventory_stocks",
                "stock_documents",
                "stock_document_items",
                "inventory_transactions",
                "idempotency_records",
                "parties",
                "financial_accounts",
                "money_transactions",
                "account_transfers",
                "payments",
                "payment_allocations",
                "sales",
                "sale_items",
                "debts",
                "command_keys",
                "expense_categories",
                "expenses",
                "debt_payments",
                "ai_conversations",
                "ai_messages",
                "ai_action_proposals",
                "documents",
                "sync_devices",
                "sync_counters",
                "sync_results",
            }
    finally:
        await resources.close()


async def test_real_transaction_commit_and_rollback(integration_settings):
    resources = create_resources(integration_settings)
    schema = "test_" + uuid4().hex
    try:
        async with resources.engine.begin() as conn:
            await conn.execute(text(f'CREATE SCHEMA "{schema}"'))
            await conn.execute(text(f'CREATE TABLE "{schema}".probe (id INTEGER PRIMARY KEY)'))
        async with transaction_session(resources.sessions) as session:
            await session.execute(text(f'INSERT INTO "{schema}".probe VALUES (1)'))
        with pytest.raises(RuntimeError, match="rollback"):
            async with transaction_session(resources.sessions) as session:
                await session.execute(text(f'INSERT INTO "{schema}".probe VALUES (2)'))
                raise RuntimeError("rollback")
        async with resources.engine.connect() as conn:
            rows = (await conn.execute(text(f'SELECT id FROM "{schema}".probe'))).scalars().all()
            assert rows == [1]
    finally:
        async with resources.engine.begin() as conn:
            await conn.execute(text(f'DROP SCHEMA IF EXISTS "{schema}" CASCADE'))
        await resources.close()


async def test_real_redis_round_trip(integration_settings):
    resources = create_resources(integration_settings)
    key = "foundation-test:" + uuid4().hex
    try:
        await resources.redis.set(key, "ok", ex=30)
        assert await resources.redis.get(key) == "ok"
    finally:
        await resources.redis.delete(key)
        await resources.close()
