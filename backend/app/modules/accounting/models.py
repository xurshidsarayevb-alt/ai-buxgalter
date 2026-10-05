from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class BusinessOperation(Base):
    """Immutable posting identity; a double-entry journal is not implemented yet."""

    __tablename__ = "business_operations"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        CheckConstraint("status='POSTED'", name="status"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    actor_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    type: Mapped[str] = mapped_column(String(32))
    status: Mapped[str] = mapped_column(String(16), server_default="POSTED")
    posted_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class CommandKey(Base):
    """Durable successful financial command; permissions are checked on every replay."""

    __tablename__ = "command_keys"
    __table_args__ = (
        UniqueConstraint("company_id", "actor_id", "route", "key"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    actor_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    route: Mapped[str] = mapped_column(String(32))
    key: Mapped[str] = mapped_column(String(128))
    request_hash: Mapped[str] = mapped_column(String(64))
    operation_id: Mapped[UUID]
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
