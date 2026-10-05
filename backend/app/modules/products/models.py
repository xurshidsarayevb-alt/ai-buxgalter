from datetime import datetime
from decimal import Decimal
from uuid import UUID, uuid4

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    Integer,
    Numeric,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class ProductCategory(Base):
    __tablename__ = "product_categories"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "name"),
        ForeignKeyConstraint(
            ["company_id", "parent_id"], ["product_categories.company_id", "product_categories.id"]
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    name: Mapped[str] = mapped_column(String(160))
    parent_id: Mapped[UUID | None]


class Product(Base):
    __tablename__ = "products"
    __table_args__ = (
        UniqueConstraint("company_id", "id"),
        UniqueConstraint("company_id", "sku"),
        UniqueConstraint("company_id", "barcode"),
        ForeignKeyConstraint(
            ["company_id", "category_id"],
            ["product_categories.company_id", "product_categories.id"],
        ),
        CheckConstraint(
            "purchase_price>=0 AND sale_price>=0 AND minimum_stock>=0", name="nonnegative"
        ),
        CheckConstraint("unit IN ('dona','kg','gram','litr','metr','quti','paket')", name="unit"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    sku: Mapped[str] = mapped_column(String(80))
    barcode: Mapped[str | None] = mapped_column(String(80))
    name: Mapped[str] = mapped_column(String(200))
    description: Mapped[str | None] = mapped_column(String(2000))
    category_id: Mapped[UUID | None]
    unit: Mapped[str] = mapped_column(String(16))
    purchase_price: Mapped[Decimal] = mapped_column(Numeric(18, 2), server_default="0")
    sale_price: Mapped[Decimal] = mapped_column(Numeric(18, 2), server_default="0")
    minimum_stock: Mapped[Decimal] = mapped_column(Numeric(18, 6), server_default="0")
    is_active: Mapped[bool] = mapped_column(Boolean, server_default="true")
    version: Mapped[int] = mapped_column(Integer, server_default="1")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
