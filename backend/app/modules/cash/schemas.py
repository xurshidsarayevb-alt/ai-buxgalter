from typing import Annotated, Literal
from uuid import UUID

from pydantic import Field, StringConstraints, model_validator

from app.common.money import Money
from app.modules.auth.schemas import StrictInput

PositiveMoney = Annotated[Money, Field(gt=0)]
Reason = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=500)]


class AccountCreate(StrictInput):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=160)]
    type: Literal["CASH", "BANK", "CARD", "OTHER"]
    branch_id: UUID | None = None
    cashier_membership_id: UUID | None = None


class AccountUpdate(StrictInput):
    version: int = Field(ge=0, strict=True)
    is_active: bool | None = Field(default=None, strict=True)
    cashier_membership_id: UUID | None = None

    @model_validator(mode="after")
    def valid_update(self):
        if self.model_fields_set == {"version"}:
            raise ValueError("O‘zgarish kiriting")
        if "is_active" in self.model_fields_set and self.is_active is None:
            raise ValueError("is_active null bo‘lishi mumkin emas")
        return self


class OpeningCreate(StrictInput):
    amount: PositiveMoney
    reason: Reason


class TransferCreate(StrictInput):
    from_account_id: UUID
    to_account_id: UUID
    amount: PositiveMoney
    reason: Reason

    @model_validator(mode="after")
    def different_accounts(self):
        if self.from_account_id == self.to_account_id:
            raise ValueError("Manba va qabul qiluvchi hisob turlicha bo‘lishi kerak")
        return self
