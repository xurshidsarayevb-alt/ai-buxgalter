from datetime import date as Date
from typing import Annotated
from uuid import UUID

from pydantic import Field, StringConstraints, model_validator

from app.common.money import Money
from app.modules.auth.schemas import StrictInput
from app.modules.cash.schemas import PositiveMoney, Reason


class CategoryCreate(StrictInput):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=160)]


class CategoryUpdate(CategoryCreate):
    version: int = Field(ge=1, strict=True)
    is_active: bool = Field(strict=True)


class ExpenseCreate(StrictInput):
    branch_id: UUID
    category_id: UUID
    amount: PositiveMoney
    paid_amount: Money
    payment_account_id: UUID | None = None
    supplier_id: UUID | None = None
    due_date: Date | None = None
    date: Date | None = None
    description: Reason

    @model_validator(mode="after")
    def valid_payment(self):
        if self.paid_amount > self.amount:
            raise ValueError("To‘lov xarajatdan katta bo‘lishi mumkin emas")
        if bool(self.paid_amount) != bool(self.payment_account_id):
            raise ValueError("To‘lov va hisob birga ko‘rsatilishi kerak")
        if self.paid_amount < self.amount and self.supplier_id is None:
            raise ValueError("To‘lanmagan xarajat uchun yetkazib beruvchi kerak")
        if self.paid_amount == self.amount and self.due_date:
            raise ValueError("To‘liq to‘langan xarajatga qarz muddati berilmaydi")
        return self
