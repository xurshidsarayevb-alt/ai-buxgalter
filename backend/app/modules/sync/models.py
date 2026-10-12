from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import (
    BigInteger,
    CheckConstraint,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class Device(Base):
    __tablename__ = "sync_devices"
    __table_args__ = (UniqueConstraint("company_id", "id", "user_id"),)
    id: Mapped[UUID] = mapped_column(primary_key=True)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    auth_session_id: Mapped[UUID] = mapped_column(ForeignKey("auth_sessions.id"))
    name: Mapped[str] = mapped_column(String(120))
    platform: Mapped[str] = mapped_column(String(16))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class SyncCounter(Base):
    __tablename__ = "sync_counters"
    __table_args__ = (CheckConstraint("last_sequence>=1", name="positive_sequence"),)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"), primary_key=True)
    last_sequence: Mapped[int] = mapped_column(BigInteger)


class SyncResult(Base):
    __tablename__ = "sync_results"
    __table_args__ = (
        UniqueConstraint("company_id", "client_operation_id"),
        ForeignKeyConstraint(
            ["company_id", "device_id", "user_id"],
            ["sync_devices.company_id", "sync_devices.id", "sync_devices.user_id"],
        ),
        CheckConstraint("status IN ('APPLIED','CONFLICT','REJECTED')", name="status"),
        CheckConstraint(
            "(status='APPLIED' AND receipt IS NOT NULL AND error_code IS NULL) OR "
            "(status<>'APPLIED' AND receipt IS NULL AND error_code IS NOT NULL)",
            name="outcome",
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    device_id: Mapped[UUID]
    client_operation_id: Mapped[UUID]
    request_hash: Mapped[str] = mapped_column(String(64))
    kind: Mapped[str] = mapped_column(String(32))
    status: Mapped[str] = mapped_column(String(16))
    receipt: Mapped[dict | None] = mapped_column(JSONB(none_as_null=True))
    error_code: Mapped[str | None] = mapped_column(String(64))
    client_created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
