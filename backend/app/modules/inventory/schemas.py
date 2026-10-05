from typing import Annotated
from uuid import UUID

from pydantic import Field, StringConstraints, model_validator

from app.common.money import Cost, PositiveQuantity, Quantity
from app.modules.auth.schemas import StrictInput


class WarehouseCreate(StrictInput):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=160)]
    branch_id: UUID


class WarehouseUpdate(StrictInput):
    is_active: bool = Field(strict=True)


class ReceiptItem(StrictInput):
    product_id: UUID
    quantity: PositiveQuantity
    unit_cost: Cost


class OutgoingItem(StrictInput):
    product_id: UUID
    quantity: PositiveQuantity


class AdjustmentItem(StrictInput):
    product_id: UUID
    counted_quantity: Quantity
    expected_version: int = Field(ge=0, strict=True)
    unit_cost: Cost | None = None


class DocumentBase(StrictInput):
    warehouse_id: UUID
    reason: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=500)]

    @model_validator(mode="after")
    def unique_items(self):
        ids = [item.product_id for item in self.items]
        if len(ids) != len(set(ids)):
            raise ValueError("Bir hujjatda mahsulot takrorlanmasin")
        return self


class ReceiptCreate(DocumentBase):
    items: list[ReceiptItem] = Field(min_length=1, max_length=100)


class OutgoingCreate(DocumentBase):
    items: list[OutgoingItem] = Field(min_length=1, max_length=100)


class TransferCreate(OutgoingCreate):
    destination_warehouse_id: UUID

    @model_validator(mode="after")
    def different_warehouses(self):
        if self.warehouse_id == self.destination_warehouse_id:
            raise ValueError("Manba va qabul qiluvchi ombor turlicha bo‘lishi kerak")
        return self


class AdjustmentCreate(DocumentBase):
    items: list[AdjustmentItem] = Field(min_length=1, max_length=100)
