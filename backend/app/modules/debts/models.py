from datetime import date, datetime
from decimal import Decimal
from uuid import UUID, uuid4

from sqlalchemy import (
    CheckConstraint,
    Date,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    Index,
    Numeric,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class Debt(Base):
    __tablename__ = "debts"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "sale_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(["company_id", "party_id"], ["parties.company_id", "parties.id"]),
        ForeignKeyConstraint(["company_id", "sale_id"], ["sales.company_id", "sales.id"]),
        CheckConstraint("type='RECEIVABLE'", name="type"),
        CheckConstraint(
            "original_amount>0 AND remaining_amount>=0 AND remaining_amount<=original_amount",
            name="amounts",
        ),
        CheckConstraint(
            "(settlement_status='OPEN' AND remaining_amount=original_amount) OR "
            "(settlement_status='PARTIAL' AND remaining_amount>0 AND "
            "remaining_amount<original_amount) OR (settlement_status='PAID' AND "
            "remaining_amount=0)",
            name="settlement",
        ),
        Index("ix_debts_company_party_due", "company_id", "party_id", "due_date"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    party_id: Mapped[UUID]
    sale_id: Mapped[UUID]
    type: Mapped[str] = mapped_column(String(16), server_default="RECEIVABLE")
    original_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    remaining_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    due_date: Mapped[date | None] = mapped_column(Date)
    settlement_status: Mapped[str] = mapped_column(String(16), server_default="OPEN")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
