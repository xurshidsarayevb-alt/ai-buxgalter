from decimal import Decimal as D
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.core.errors import AppError
from app.modules.inventory.domain import apply_delta, incoming_value, outgoing_value
from app.modules.inventory.schemas import ReceiptCreate


def test_weighted_average_and_rounding_residual_are_conserved():
    balance = apply_delta(D("0"), D("0"), D("3"), D("100.00"))
    assert balance.average_cost == D("33.33333333")
    values = []
    for _ in range(3):
        value = outgoing_value(balance.quantity, balance.value, D("1"))
        values.append(value)
        balance = apply_delta(balance.quantity, balance.value, D("-1"), -value)
    assert values == [D("33.33"), D("33.34"), D("33.33")]
    assert sum(values) == D("100")
    assert balance.quantity == balance.value == balance.average_cost == 0


def test_receipt_half_up_and_high_precision_multiplication():
    assert incoming_value(D("0.000001"), D("5000")) == D("0.01")
    assert incoming_value(D("999999999999.999999"), D("0.00000001")) == D("10000.00")


@pytest.mark.parametrize(
    "q,v,dq,dv", [("1", "10", "-2", "-20"), ("1", "10", "-1", "-9"), ("1", "10", "0", "-11")]
)
def test_invalid_balance_fails(q, v, dq, dv):
    with pytest.raises(AppError):
        apply_delta(D(q), D(v), D(dq), D(dv))


@pytest.mark.parametrize(
    "quantity,cost",
    [
        (1.2, "1"),
        (True, "1"),
        ("NaN", "1"),
        ("1", "Infinity"),
        ("0", "1"),
        ("0.0000001", "1"),
        ("1", "0.000000001"),
        ("1", "0e-999999999"),
        ("1", "1e-999999999"),
        ("1e-999999999", "1"),
    ],
)
def test_financial_inputs_reject_imprecise_and_nonfinite_values(quantity, cost):
    with pytest.raises(ValidationError):
        ReceiptCreate(
            warehouse_id=uuid4(),
            reason="Test",
            items=[{"product_id": uuid4(), "quantity": quantity, "unit_cost": cost}],
        )


def test_money_and_quantity_overflow_are_domain_errors():
    with pytest.raises(AppError):
        incoming_value(D("999999999999"), D("9999999999999999"))
    with pytest.raises(AppError):
        apply_delta(D("999999999999.999999"), D("0"), D("0.000001"), D("0"))
