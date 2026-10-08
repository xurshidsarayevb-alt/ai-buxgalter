from datetime import date as CalendarDate
from datetime import datetime
from decimal import Decimal
from uuid import UUID, uuid4

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Date,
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


class ExpenseCategory(Base):
    __tablename__ = "expense_categories"
    __table_args__ = (UniqueConstraint("company_id", "id"), UniqueConstraint("company_id", "name"))
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    name: Mapped[str] = mapped_column(String(160))
    is_active: Mapped[bool] = mapped_column(Boolean, server_default="true")
    version: Mapped[int] = mapped_column(Integer, server_default="1")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class Expense(Base):
    __tablename__ = "expenses"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "operation_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(["company_id", "branch_id"], ["branches.company_id", "branches.id"]),
        ForeignKeyConstraint(
            ["company_id", "category_id"],
            ["expense_categories.company_id", "expense_categories.id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "payment_account_id"],
            ["financial_accounts.company_id", "financial_accounts.id"],
        ),
        ForeignKeyConstraint(["company_id", "supplier_id"], ["parties.company_id", "parties.id"]),
        CheckConstraint(
            "amount>0 AND paid_amount>=0 AND debt_amount>=0 AND paid_amount+debt_amount=amount",
            name="amounts",
        ),
        CheckConstraint(
            "(paid_amount=0 AND payment_account_id IS NULL) OR "
            "(paid_amount>0 AND payment_account_id IS NOT NULL)",
            name="payment",
        ),
        CheckConstraint("debt_amount=0 OR supplier_id IS NOT NULL", name="supplier"),
        Index("ix_expenses_company_branch_date", "company_id", "branch_id", "date"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    branch_id: Mapped[UUID]
    category_id: Mapped[UUID]
    payment_account_id: Mapped[UUID | None]
    supplier_id: Mapped[UUID | None]
    amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    paid_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    debt_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    description: Mapped[str] = mapped_column(String(500))
    date: Mapped[CalendarDate] = mapped_column(Date)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
