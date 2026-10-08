from datetime import date
from typing import Literal
from uuid import UUID

from app.modules.auth.schemas import StrictInput
from app.modules.cash.schemas import PositiveMoney, Reason


class DebtOpeningCreate(StrictInput):
    branch_id: UUID
    party_id: UUID
    type: Literal["RECEIVABLE", "PAYABLE"]
    amount: PositiveMoney
    due_date: date | None = None
    reason: Reason


class DebtPaymentCreate(StrictInput):
    account_id: UUID
    amount: PositiveMoney
    reason: Reason


class DebtPaymentReverse(StrictInput):
    reason: Reason
