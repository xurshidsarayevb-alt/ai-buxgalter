from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.core.errors import AppError
from app.core.permissions import Role, require_permission
from app.modules.debts.schemas import DebtPaymentCreate
from app.modules.expenses.schemas import ExpenseCreate


@pytest.mark.parametrize("amount", [0, -1, 0.1, True, "1e3", "0.001"])
def test_debt_payment_rejects_nonpositive_or_inexact_amount(amount):
    with pytest.raises(ValidationError):
        DebtPaymentCreate(account_id=uuid4(), amount=amount, reason="To‘lov")


@pytest.mark.parametrize(
    "changes",
    [
        {"paid_amount": "11"},
        {"payment_account_id": None},
        {"paid_amount": "0", "payment_account_id": None},
        {"due_date": "2030-01-01"},
        {"amount": 10.5},
        {"total_amount": "1"},
    ],
)
def test_expense_rejects_inconsistent_financial_input(changes):
    body = {
        "branch_id": uuid4(),
        "category_id": uuid4(),
        "amount": "10",
        "paid_amount": "10",
        "payment_account_id": uuid4(),
        "description": "Ijara",
    }
    with pytest.raises(ValidationError):
        ExpenseCreate(**(body | changes))


@pytest.mark.parametrize(
    "role", [Role.DIRECTOR, Role.MANAGER, Role.CASHIER, Role.VIEWER, Role.WAREHOUSE_MANAGER]
)
def test_expense_and_debt_administration_are_restricted(role):
    for permission in ("expenses.write", "debts.opening", "debts.pay", "debts.reverse"):
        with pytest.raises(AppError):
            require_permission(role, permission)
