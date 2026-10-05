import asyncio
from dataclasses import dataclass
from pathlib import Path

from alembic.config import Config
from alembic.script import ScriptDirectory
from redis.asyncio import Redis
from sqlalchemy import text
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)

from app.core.config import Settings


def expected_schema_revision() -> str:
    config = Config()
    config.set_main_option(
        "script_location", str(Path(__file__).resolve().parents[2] / "migrations")
    )
    head = ScriptDirectory.from_config(config).get_current_head()
    if head is None:
        raise RuntimeError("A baseline migration is required")
    return head


@dataclass
class Resources:
    engine: AsyncEngine
    sessions: async_sessionmaker[AsyncSession]
    redis: Redis
    expected_revision: str

    async def validate_app_role(self) -> None:
        async with self.engine.connect() as connection:
            safe = await connection.scalar(
                text("""
                SELECT NOT (rolsuper OR rolbypassrls OR rolcreaterole OR rolcreatedb)
                  AND NOT EXISTS (
                    SELECT 1 FROM pg_tables WHERE schemaname='public'
                      AND tableowner=current_user
                  )
                  AND NOT has_schema_privilege(current_user, 'public', 'CREATE')
                  AND NOT pg_has_role(current_user, 'ai_buxgalter_owner', 'MEMBER')
                FROM pg_roles WHERE rolname=current_user
            """)
            )
            if not safe:
                raise RuntimeError("Unsafe application database role; use the restricted app login")

    async def close(self) -> None:
        try:
            await self.redis.aclose()
        finally:
            await self.engine.dispose()

    async def postgres_ready(self) -> bool:
        async with self.engine.connect() as connection:
            versions = await connection.execute(text("SELECT version_num FROM alembic_version"))
            return versions.scalars().all() == [self.expected_revision]

    async def redis_ready(self) -> bool:
        return bool(await self.redis.ping())

    async def ready(self, deadline_seconds: float) -> bool:
        async def bounded(probe) -> bool:
            try:
                return bool(await asyncio.wait_for(probe(), timeout=deadline_seconds))
            except (Exception, TimeoutError):
                return False

        results = await asyncio.gather(bounded(self.postgres_ready), bounded(self.redis_ready))
        return all(results)


def create_resources(settings: Settings) -> Resources:
    revision = expected_schema_revision()
    engine = create_async_engine(
        settings.database_url.get_secret_value(),
        pool_pre_ping=True,
        pool_size=settings.db_pool_size,
        max_overflow=settings.db_max_overflow,
        pool_timeout=settings.dependency_timeout_seconds,
        hide_parameters=True,
        echo=False,
        connect_args={"connect_timeout": 3, "options": "-c statement_timeout=5000"},
    )
    return Resources(
        engine=engine,
        sessions=async_sessionmaker(engine, expire_on_commit=False, autoflush=False),
        redis=Redis.from_url(
            settings.redis_url.get_secret_value(),
            decode_responses=True,
            socket_connect_timeout=settings.dependency_timeout_seconds,
            socket_timeout=settings.dependency_timeout_seconds,
        ),
        expected_revision=revision,
    )
