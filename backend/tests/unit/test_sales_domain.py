import hashlib
from datetime import date
from decimal import Decimal as D
from random import Random
from uuid import UUID, uuid4

import pytest
from pydantic import ValidationError

from app.common.idempotency import request_hash
from app.core.errors import AppError
from app.modules.cash.schemas import OpeningCreate, TransferCreate
from app.modules.sales.domain import allocate_discount, line_amount, settlement
from app.modules.sales.schemas import SaleCreate


def test_discount_tiny_lines_never_produces_negative_remainder():
    bases = {UUID(int=i): D("0.01") for i in range(1, 5)}
    allocated = allocate_discount(bases, D("0.02"))
    assert allocated == {
        UUID(int=1): D("0.01"),
        UUID(int=2): D("0.01"),
        UUID(int=3): D(0),
        UUID(int=4): D(0),
    }
    assert allocate_discount(dict(reversed(list(bases.items()))), D("0.02")) == allocated


def test_discount_allocation_conserves_money_across_many_baskets():
    rng = Random(17)
    for _ in range(500):
        bases = {
            UUID(int=i + 1): D(rng.randrange(0, 100000)) / 100 for i in range(rng.randrange(1, 101))
        }
        discount = D(rng.randrange(int(sum(bases.values()) * 100) + 1)) / 100
        allocated = allocate_discount(bases, discount)
        assert sum(allocated.values()) == discount
        assert all(0 <= allocated[key] <= base for key, base in bases.items())
        assert all(amount == amount.quantize(D(".01")) for amount in allocated.values())


def test_discount_large_values_uses_exact_integer_cents():
    bases = {UUID(int=1): D("9999999999999999.98"), UUID(int=2): D(".01")}
    allocations = allocate_discount(bases, D("9999999999999999.99"))
    assert allocations == bases


@pytest.mark.parametrize(
    "quantity,price,discount,gross,net",
    [
        ("0.000001", "5000", "0", ".01", ".01"),
        ("3", "33.33", ".99", "99.99", "99.00"),
        ("1", "100", "100", "100", "0"),
        ("1", "0", "0", "0", "0"),
    ],
)
def test_line_calculation(quantity, price, discount, gross, net):
    actual = line_amount(D(quantity), D(price), D(discount))
    assert actual == (D(gross), D(net))


@pytest.mark.parametrize(
    "action",
    [
        lambda: line_amount(D("1"), D("10"), D("10.01")),
        lambda: allocate_discount({UUID(int=1): D("1")}, D("1.01")),
        lambda: line_amount(D("999999999999"), D("9999999999999999"), D("0")),
    ],
)
def test_invalid_discount_or_overflow_rejected(action):
    with pytest.raises(AppError):
        action()


@pytest.mark.parametrize(
    "total,paid,has_customer,due,expected",
    [
        ("100", "100", False, None, ("0.00", "PAID")),
        ("100", "40", True, date(2030, 1, 1), ("60.00", "PARTIAL")),
        ("100", "0", True, None, ("100.00", "UNPAID")),
        ("0", "0", False, None, ("0.00", "PAID")),
    ],
)
def test_payment_and_credit_split(total, paid, has_customer, due, expected):
    amount, status = settlement(D(total), D(paid), uuid4() if has_customer else None, due)
    assert str(amount) == expected[0] and status == expected[1]


@pytest.mark.parametrize(
    "total,paid,customer,due,code",
    [
        ("100", "101", None, None, "OVERPAYMENT"),
        ("100", "0", None, None, "CREDIT_CUSTOMER_REQUIRED"),
        ("100", "100", None, date(2030, 1, 1), "DUE_DATE_NOT_ALLOWED"),
    ],
)
def test_invalid_settlement(total, paid, customer, due, code):
    with pytest.raises(AppError) as raised:
        settlement(D(total), D(paid), customer, due)
    assert raised.value.code == code


def test_sale_request_hash_includes_prices_dates_and_normalizes_order():
    warehouse = uuid4()
    products = [uuid4(), uuid4()]
    accounts = [uuid4(), uuid4()]
    payload = {
        "warehouse_id": warehouse,
        "customer_id": uuid4(),
        "due_date": "2030-01-01",
        "items": [{"product_id": p, "quantity": "1.000", "price": "10.00"} for p in products],
        "payments": [{"account_id": a, "amount": "5.00"} for a in accounts],
    }
    original = SaleCreate(**payload)
    payload["items"].reverse()
    payload["payments"].reverse()
    payload["items"][0]["quantity"] = "1"
    assert request_hash(original) == request_hash(SaleCreate(**payload))
    payload["due_date"] = "2030-01-02"
    assert request_hash(original) != request_hash(SaleCreate(**payload))


def test_optional_product_version_preserves_pre_web_release_idempotency_hash():
    # The canonical JSON was emitted by the 0.8 SaleCreate schema, before the new field.
    old_json = (
        '{"customer_id":null,"discount_amount":"0","due_date":null,"items":'
        '[{"discount_amount":"0","price":null,"product_id":'
        '"00000000-0000-0000-0000-000000000002","quantity":"1"}],"payments":[], '
        '"warehouse_id":"00000000-0000-0000-0000-000000000001"}'
    ).replace(", ", ",")
    payload = SaleCreate(
        warehouse_id=UUID(int=1), items=[{"product_id": UUID(int=2), "quantity": "1"}]
    )
    assert request_hash(payload) == hashlib.sha256(old_json.encode()).hexdigest()
    payload.items[0].expected_product_version = 1
    assert request_hash(payload) != hashlib.sha256(old_json.encode()).hexdigest()


@pytest.mark.parametrize(
    "change",
    [
        {"total_amount": "10"},
        {"discount_amount": "-1"},
        {"discount_amount": 1.25},
        {"items": []},
        {"payments": [{"account_id": str(uuid4()), "amount": "0"}]},
    ],
)
def test_sale_input_rejects_client_totals_and_invalid_money(change):
    payload = {
        "warehouse_id": uuid4(),
        "items": [{"product_id": uuid4(), "quantity": "1"}],
        **change,
    }
    with pytest.raises(ValidationError):
        SaleCreate(**payload)


def test_duplicate_products_and_payment_accounts_rejected():
    product = {"product_id": uuid4(), "quantity": "1"}
    payment = {"account_id": uuid4(), "amount": "1"}
    for items, payments in (([product, product], []), ([product], [payment, payment])):
        with pytest.raises(ValidationError):
            SaleCreate(warehouse_id=uuid4(), items=items, payments=payments)


def test_transfer_same_account_and_zero_opening_rejected():
    account = uuid4()
    with pytest.raises(ValidationError):
        TransferCreate(from_account_id=account, to_account_id=account, amount="1", reason="Test")
    with pytest.raises(ValidationError):
        OpeningCreate(amount="0", reason="Test")


def test_zero_discount_handles_zero_subtotal():
    for base in (D("0"), D("100")):
        assert allocate_discount({UUID(int=1): base}, D("0")) == {UUID(int=1): D("0")}


def test_opening_request_hash_is_bound_to_target_account():
    payload = OpeningCreate(amount="100", reason="Opening")
    assert request_hash(payload, UUID(int=1)) != request_hash(payload, UUID(int=2))
