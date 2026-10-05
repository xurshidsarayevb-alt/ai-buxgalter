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


class Warehouse(Base):
    __tablename__ = "warehouses"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        ForeignKeyConstraint(["company_id", "branch_id"], ["branches.company_id", "branches.id"]),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    branch_id: Mapped[UUID]
    name: Mapped[str] = mapped_column(String(160))
    is_active: Mapped[bool] = mapped_column(Boolean, server_default="true")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class InventoryStock(Base):
    __tablename__ = "inventory_stocks"
    __table_args__ = (
        UniqueConstraint("company_id", "warehouse_id", "product_id"),
        ForeignKeyConstraint(
            ["company_id", "warehouse_id"], ["warehouses.company_id", "warehouses.id"]
        ),
        ForeignKeyConstraint(["company_id", "product_id"], ["products.company_id", "products.id"]),
        CheckConstraint(
            "quantity>=0 AND inventory_value>=0 AND average_cost>=0", name="nonnegative"
        ),
        CheckConstraint("quantity<>0 OR (inventory_value=0 AND average_cost=0)", name="zero_stock"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    warehouse_id: Mapped[UUID]
    product_id: Mapped[UUID]
    quantity: Mapped[Decimal] = mapped_column(Numeric(18, 6), server_default="0")
    inventory_value: Mapped[Decimal] = mapped_column(Numeric(18, 2), server_default="0")
    average_cost: Mapped[Decimal] = mapped_column(Numeric(24, 8), server_default="0")
    version: Mapped[int] = mapped_column(Integer, server_default="0")


class StockDocument(Base):
    __tablename__ = "stock_documents"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "operation_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "warehouse_id"], ["warehouses.company_id", "warehouses.id"]
        ),
        ForeignKeyConstraint(
            ["company_id", "destination_warehouse_id"],
            ["warehouses.company_id", "warehouses.id"],
            name="fk_stock_documents_destination_warehouse",
        ),
        CheckConstraint(
            "type IN ('OPENING','RECEIPT','WRITE_OFF','TRANSFER','ADJUSTMENT')", name="type"
        ),
        CheckConstraint(
            "(type='TRANSFER' AND destination_warehouse_id IS NOT NULL "
            "AND destination_warehouse_id<>warehouse_id) OR "
            "(type<>'TRANSFER' AND destination_warehouse_id IS NULL)",
            name="destination",
        ),
        CheckConstraint("total_value>=0", name="value"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    warehouse_id: Mapped[UUID]
    destination_warehouse_id: Mapped[UUID | None]
    type: Mapped[str] = mapped_column(String(16))
    reason: Mapped[str] = mapped_column(String(500))
    total_value: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    created_by: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class StockDocumentItem(Base):
    __tablename__ = "stock_document_items"
    __table_args__ = (
        UniqueConstraint("company_id", "document_id", "product_id"),
        ForeignKeyConstraint(
            ["company_id", "document_id"], ["stock_documents.company_id", "stock_documents.id"]
        ),
        ForeignKeyConstraint(["company_id", "product_id"], ["products.company_id", "products.id"]),
        CheckConstraint("quantity>0 AND unit_cost>=0 AND value_amount>=0", name="amounts"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    document_id: Mapped[UUID]
    product_id: Mapped[UUID]
    quantity: Mapped[Decimal] = mapped_column(Numeric(18, 6))
    unit_cost: Mapped[Decimal] = mapped_column(Numeric(24, 8))
    value_amount: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    quantity_delta: Mapped[Decimal] = mapped_column(Numeric(18, 6))


class InventoryTransaction(Base):
    __tablename__ = "inventory_transactions"
    __table_args__ = (
        UniqueConstraint("company_id", "operation_id", "warehouse_id", "product_id"),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "warehouse_id"], ["warehouses.company_id", "warehouses.id"]
        ),
        ForeignKeyConstraint(["company_id", "product_id"], ["products.company_id", "products.id"]),
        CheckConstraint("quantity_delta<>0", name="quantity"),
        CheckConstraint(
            "(quantity_delta>0 AND value_delta>=0) OR (quantity_delta<0 AND value_delta<=0)",
            name="value_sign",
        ),
        Index(
            "ix_inventory_transactions_company_warehouse_product",
            "company_id",
            "warehouse_id",
            "product_id",
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    operation_id: Mapped[UUID]
    warehouse_id: Mapped[UUID]
    product_id: Mapped[UUID]
    type: Mapped[str] = mapped_column(String(16))
    quantity_delta: Mapped[Decimal] = mapped_column(Numeric(18, 6))
    value_delta: Mapped[Decimal] = mapped_column(Numeric(18, 2))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class IdempotencyRecord(Base):
    __tablename__ = "idempotency_records"
    __table_args__ = (
        UniqueConstraint("company_id", "actor_id", "route", "key"),
        ForeignKeyConstraint(
            ["company_id", "document_id"], ["stock_documents.company_id", "stock_documents.id"]
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    actor_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    route: Mapped[str] = mapped_column(String(32))
    key: Mapped[str] = mapped_column(String(128))
    request_hash: Mapped[str] = mapped_column(String(64))
    document_id: Mapped[UUID]
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
