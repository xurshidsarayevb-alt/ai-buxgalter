import asyncio
from logging.config import fileConfig

from alembic import context
from sqlalchemy import pool
from sqlalchemy.ext.asyncio import create_async_engine

from app.core.config import get_settings
from app.db.base import Base
from app.modules.accounting import models as accounting_models  # noqa: F401
from app.modules.ai import models as ai_models  # noqa: F401
from app.modules.auth import models as auth_models  # noqa: F401
from app.modules.cash import models as cash_models  # noqa: F401
from app.modules.companies import models as company_models  # noqa: F401
from app.modules.customers import models as customer_models  # noqa: F401
from app.modules.debts import models as debt_models  # noqa: F401
from app.modules.documents import models as document_models  # noqa: F401
from app.modules.expenses import models as expense_models  # noqa: F401
from app.modules.inventory import models as inventory_models  # noqa: F401
from app.modules.products import models as products_models  # noqa: F401
from app.modules.sales import models as sale_models  # noqa: F401
from app.modules.sync import models as sync_models  # noqa: F401

config = context.config
if config.config_file_name is not None:
    fileConfig(config.config_file_name, disable_existing_loggers=False)

target_metadata = Base.metadata


def run_migrations_offline() -> None:
    # Offline SQL generation needs the dialect, never a live URL or credentials.
    context.configure(
        dialect_name="postgresql",
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
        compare_type=True,
    )
    with context.begin_transaction():
        context.run_migrations()


def run_with_connection(connection) -> None:
    context.configure(connection=connection, target_metadata=target_metadata, compare_type=True)
    with context.begin_transaction():
        context.run_migrations()


async def run_online() -> None:
    engine = create_async_engine(
        get_settings().database_url.get_secret_value(),
        poolclass=pool.NullPool,
        hide_parameters=True,
        connect_args={"connect_timeout": 5},
    )
    try:
        async with engine.connect() as connection:
            await connection.run_sync(run_with_connection)
    finally:
        await engine.dispose()


if context.is_offline_mode():
    run_migrations_offline()
else:
    asyncio.run(run_online())
