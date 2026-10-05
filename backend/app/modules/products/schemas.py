from decimal import Decimal
from typing import Annotated, Literal
from uuid import UUID

from pydantic import Field, StringConstraints, model_validator

from app.common.money import Money, Quantity
from app.modules.auth.schemas import StrictInput

Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)]
Code = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]


class CategoryCreate(StrictInput):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=160)]
    parent_id: UUID | None = None


class ProductCreate(StrictInput):
    sku: Code
    barcode: Code | None = None
    name: Name
    description: str | None = Field(default=None, max_length=2000)
    category_id: UUID | None = None
    unit: Literal["dona", "kg", "gram", "litr", "metr", "quti", "paket"] = "dona"
    purchase_price: Money = Decimal("0")
    sale_price: Money = Decimal("0")
    minimum_stock: Quantity = Decimal("0")


class ProductUpdate(StrictInput):
    version: int = Field(ge=1, strict=True)
    name: Name | None = None
    barcode: Code | None = None
    description: str | None = Field(default=None, max_length=2000)
    category_id: UUID | None = None
    purchase_price: Money | None = None
    sale_price: Money | None = None
    minimum_stock: Quantity | None = None
    is_active: bool | None = Field(default=None, strict=True)

    @model_validator(mode="after")
    def nonnull_fields(self):
        for field in self.model_fields_set & {
            "name",
            "purchase_price",
            "sale_price",
            "minimum_stock",
            "is_active",
        }:
            if getattr(self, field) is None:
                raise ValueError(f"{field} null bo‘lishi mumkin emas")
        if self.model_fields_set == {"version"}:
            raise ValueError("Kamida bitta o‘zgarish kerak")
        return self
