from datetime import date
from decimal import Decimal
from uuid import UUID

from pydantic import Field, model_serializer, model_validator

from app.common.money import Money, PositiveQuantity
from app.modules.auth.schemas import StrictInput
from app.modules.cash.schemas import PositiveMoney


class SaleLine(StrictInput):
    product_id: UUID
    expected_product_version: int | None = Field(default=None, ge=1, strict=True)
    quantity: PositiveQuantity
    price: Money | None = None
    discount_amount: Money = Decimal("0")

    @model_serializer(mode="wrap")
    def preserve_legacy_command_hash(self, handler):
        data = handler(self)
        # Old requests must retain their pre-0.9 idempotency fingerprint.
        if self.expected_product_version is None:
            data.pop("expected_product_version", None)
        return data


class SalePayment(StrictInput):
    account_id: UUID
    amount: PositiveMoney


class SaleCreate(StrictInput):
    warehouse_id: UUID
    customer_id: UUID | None = None
    items: list[SaleLine] = Field(min_length=1, max_length=100)
    discount_amount: Money = Decimal("0")
    payments: list[SalePayment] = Field(default_factory=list, max_length=10)
    due_date: date | None = None

    @model_validator(mode="after")
    def unique_lines(self):
        if len({line.product_id for line in self.items}) != len(self.items):
            raise ValueError("Bir mahsulot takrorlanmasin")
        if len({payment.account_id for payment in self.payments}) != len(self.payments):
            raise ValueError("Bir hisobga to‘lovni bitta satrda birlashtiring")
        return self
