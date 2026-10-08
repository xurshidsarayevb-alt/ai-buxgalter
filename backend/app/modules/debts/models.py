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
        UniqueConstraint("company_id", "expense_id"),
        UniqueConstraint("company_id", "operation_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(["company_id", "party_id"], ["parties.company_id", "parties.id"]),
        ForeignKeyConstraint(["company_id", "sale_id"], ["sales.company_id", "sales.id"]),
        ForeignKeyConstraint(["company_id", "branch_id"], ["branches.company_id", "branches.id"]),
        ForeignKeyConstraint(["company_id", "expense_id"], ["expenses.company_id", "expenses.id"]),
        CheckConstraint("type IN ('RECEIVABLE','PAYABLE')", name="type"),
        CheckConstraint(
            "(source_kind='SALE' AND sale_id IS NOT NULL AND expense_id IS NULL AND "
            "type='RECEIVABLE') OR (source_kind='EXPENSE' AND expense_id IS NOT NULL AND "
            "sale_id IS NULL AND type='PAYABLE') OR (source_kind='OPENING' AND "
            "sale_id IS NULL AND expense_id IS NULL)",
            name="source",
        ),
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
    sale_id: Mapped[UUID | None]
    expense_id: Mapped[UUID | None]
    branch_id: Mapped[UUID]
    source_kind: Mapped[str] = mapped_column(String(16), server_default="SALE")
    reason: Mapped[str | None] = mapped_column(String(500))
    type: Mapped[str] = mapped_column(String(16), server_default="RECEIVABLE")
    original_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    remaining_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    due_date: Mapped[date | None] = mapped_column(Date)
    settlement_status: Mapped[str] = mapped_column(String(16), server_default="OPEN")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class DebtPayment(Base):
    """Immutable settlement or complete compensating reversal; never changes the sale."""

    __tablename__ = "debt_payments"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "operation_id"),
        UniqueConstraint("company_id", "reversal_of_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(["company_id", "debt_id"], ["debts.company_id", "debts.id"]),
        ForeignKeyConstraint(
            ["company_id", "account_id"], ["financial_accounts.company_id", "financial_accounts.id"]
        ),
        ForeignKeyConstraint(
            ["company_id", "reversal_of_id"], ["debt_payments.company_id", "debt_payments.id"]
        ),
        CheckConstraint("amount>0 AND remaining_after>=0", name="amount"),
        CheckConstraint("direction IN ('IN','OUT')", name="direction"),
        CheckConstraint("reversal_of_id IS NULL OR reversal_of_id<>id", name="reversal"),
        Index("ix_debt_payments_company_debt_created", "company_id", "debt_id", "created_at"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    debt_id: Mapped[UUID]
    account_id: Mapped[UUID]
    reversal_of_id: Mapped[UUID | None]
    amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    remaining_after: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    direction: Mapped[str] = mapped_column(String(3))
    reason: Mapped[str] = mapped_column(String(500))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
