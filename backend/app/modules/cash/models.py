from datetime import datetime
from decimal import Decimal
from uuid import UUID, uuid4

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    Index,
    Integer,
    Numeric,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class FinancialAccount(Base):
    __tablename__ = "financial_accounts"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "name"),
        ForeignKeyConstraint(["company_id", "branch_id"], ["branches.company_id", "branches.id"]),
        ForeignKeyConstraint(
            ["company_id", "cashier_membership_id"],
            ["company_memberships.company_id", "company_memberships.id"],
        ),
        CheckConstraint("type IN ('CASH','BANK','CARD','OTHER')", name="type"),
        CheckConstraint("currency='UZS'", name="currency"),
        CheckConstraint("opening_balance>=0 AND current_balance>=0 AND version>=0", name="balance"),
        CheckConstraint(
            "cashier_membership_id IS NULL OR branch_id IS NOT NULL", name="assignment"
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    branch_id: Mapped[UUID | None]
    cashier_membership_id: Mapped[UUID | None]
    name: Mapped[str] = mapped_column(String(160))
    type: Mapped[str] = mapped_column(String(16))
    currency: Mapped[str] = mapped_column(String(3), server_default="UZS")
    opening_balance: Mapped[Decimal] = mapped_column(Numeric(18, 2), server_default="0")
    current_balance: Mapped[Decimal] = mapped_column(Numeric(18, 2), server_default="0")
    version: Mapped[int] = mapped_column(Integer, server_default="0")
    is_active: Mapped[bool] = mapped_column(Boolean, server_default="true")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class MoneyTransaction(Base):
    __tablename__ = "money_transactions"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "operation_id", "account_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "account_id"], ["financial_accounts.company_id", "financial_accounts.id"]
        ),
        CheckConstraint("direction IN ('IN','OUT') AND amount>0", name="amount"),
        CheckConstraint(
            "kind IN ('OPENING','SALE_PAYMENT','TRANSFER','EXPENSE','DEBT_PAYMENT',"
            "'DEBT_PAYMENT_REVERSAL')",
            name="kind",
        ),
        Index(
            "ix_money_transactions_company_account_created",
            "company_id",
            "account_id",
            "created_at",
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    account_id: Mapped[UUID]
    direction: Mapped[str] = mapped_column(String(3))
    amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    kind: Mapped[str] = mapped_column(String(24))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class AccountTransfer(Base):
    __tablename__ = "account_transfers"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "operation_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "from_account_id"],
            ["financial_accounts.company_id", "financial_accounts.id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "to_account_id"],
            ["financial_accounts.company_id", "financial_accounts.id"],
            name="fk_account_transfers_to_account",
        ),
        CheckConstraint("from_account_id<>to_account_id AND amount>0", name="transfer"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    from_account_id: Mapped[UUID]
    to_account_id: Mapped[UUID]
    amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    reason: Mapped[str] = mapped_column(String(500))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class Payment(Base):
    __tablename__ = "payments"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "operation_id", "account_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "account_id"], ["financial_accounts.company_id", "financial_accounts.id"]
        ),
        ForeignKeyConstraint(["company_id", "party_id"], ["parties.company_id", "parties.id"]),
        CheckConstraint("amount>0 AND direction='IN'", name="amount"),
        CheckConstraint("method IN ('CASH','BANK','CARD','OTHER')", name="method"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    account_id: Mapped[UUID]
    party_id: Mapped[UUID | None]
    direction: Mapped[str] = mapped_column(String(3), server_default="IN")
    amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    method: Mapped[str] = mapped_column(String(16))
    paid_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class PaymentAllocation(Base):
    __tablename__ = "payment_allocations"
    __table_args__ = (
        UniqueConstraint("company_id", "payment_id"),
        ForeignKeyConstraint(["company_id", "payment_id"], ["payments.company_id", "payments.id"]),
        ForeignKeyConstraint(["company_id", "sale_id"], ["sales.company_id", "sales.id"]),
        CheckConstraint("amount>0", name="amount"),
        Index("ix_payment_allocations_company_sale", "company_id", "sale_id"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    payment_id: Mapped[UUID]
    sale_id: Mapped[UUID]
    amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
