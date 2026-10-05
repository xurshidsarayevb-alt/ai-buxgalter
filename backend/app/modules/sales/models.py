from datetime import datetime
from decimal import Decimal
from uuid import UUID, uuid4

from sqlalchemy import (
    CheckConstraint,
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


class Sale(Base):
    __tablename__ = "sales"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "operation_id"),
        UniqueConstraint("company_id", "document_number"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "warehouse_id"], ["warehouses.company_id", "warehouses.id"]
        ),
        ForeignKeyConstraint(["company_id", "branch_id"], ["branches.company_id", "branches.id"]),
        ForeignKeyConstraint(["company_id", "customer_id"], ["parties.company_id", "parties.id"]),
        CheckConstraint(
            "gross_amount>=0 AND line_discount_amount>=0 AND discount_amount>=0 AND "
            "total_amount>=0 AND paid_amount>=0 AND debt_amount>=0 AND "
            "cogs_amount>=0",
            name="amounts",
        ),
        CheckConstraint(
            "gross_amount-line_discount_amount-discount_amount=total_amount AND "
            "paid_amount+debt_amount=total_amount",
            name="totals",
        ),
        CheckConstraint("debt_amount=0 OR customer_id IS NOT NULL", name="credit_customer"),
        CheckConstraint("status='POSTED'", name="status"),
        CheckConstraint(
            "(payment_status='PAID' AND debt_amount=0) OR (payment_status='UNPAID' "
            "AND paid_amount=0 AND debt_amount>0) OR (payment_status='PARTIAL' AND "
            "paid_amount>0 AND debt_amount>0)",
            name="payment_status",
        ),
        Index("ix_sales_company_branch_created", "company_id", "branch_id", "created_at"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    branch_id: Mapped[UUID]
    warehouse_id: Mapped[UUID]
    customer_id: Mapped[UUID | None]
    cashier_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    document_number: Mapped[str] = mapped_column(String(40))
    status: Mapped[str] = mapped_column(String(16), server_default="POSTED")
    payment_status: Mapped[str] = mapped_column(String(16))
    gross_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    line_discount_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    discount_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    total_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    paid_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    debt_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    cogs_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class SaleItem(Base):
    __tablename__ = "sale_items"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "sale_id", "product_id"),
        ForeignKeyConstraint(["company_id", "sale_id"], ["sales.company_id", "sales.id"]),
        ForeignKeyConstraint(["company_id", "product_id"], ["products.company_id", "products.id"]),
        CheckConstraint(
            "quantity>0 AND price>=0 AND gross_amount>=0 AND discount_amount>=0 AND "
            "allocated_discount>=0 AND total_amount>=0 AND unit_cost_snapshot>=0 AND "
            "cogs_amount>=0",
            name="amounts",
        ),
        CheckConstraint(
            "gross_amount-discount_amount-allocated_discount=total_amount", name="total"
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    sale_id: Mapped[UUID]
    product_id: Mapped[UUID]
    product_name: Mapped[str] = mapped_column(String(200))
    sku: Mapped[str] = mapped_column(String(80))
    unit: Mapped[str] = mapped_column(String(16))
    quantity: Mapped[Decimal] = mapped_column(Numeric(18, 6))
    price: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    gross_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    discount_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    allocated_discount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    total_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    unit_cost_snapshot: Mapped[Decimal] = mapped_column(Numeric(24, 8))
    cogs_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
