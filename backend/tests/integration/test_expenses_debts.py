import os
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient

from app.core.errors import AppError
from app.main import create_app
from tests.integration.test_auth_tenants import account, add_member, headers
from tests.integration.test_inventory import create
from tests.integration.test_sales_cash import (  # noqa: F401
    cash_balance,
    post,
    sale_body,
    setup,
)
from tests.integration.test_sales_cash import (
    client as client,
)
from tests.integration.test_sales_cash import (
    real_settings as real_settings,
)

pytestmark = pytest.mark.integration


def finance(client):
    owner, cid, h, branches, w, p, a, customer = setup(client)
    post(client, f"/financial-accounts/{a[0]}/opening", h, {"amount": "100", "reason": "Opening"})
    category = create(client, "/expense-categories", h, {"name": "Ijara"})["id"]
    supplier = create(client, "/suppliers", h, {"name": "Yetkazib beruvchi"})["id"]
    return owner, cid, h, branches, w, p, a, customer, category, supplier


def expense_body(b, category, a, amount="30"):
    return {
        "branch_id": b,
        "category_id": category,
        "payment_account_id": a,
        "amount": amount,
        "paid_amount": amount,
        "description": "Xarajat",
    }


def opening(client, h, branch, party, *, kind="RECEIVABLE", amount="100", due="2000-01-01"):
    return post(
        client,
        "/debts/openings",
        h,
        {
            "branch_id": branch,
            "party_id": party,
            "type": kind,
            "amount": amount,
            "due_date": due,
            "reason": "Boshlang‘ich qarz",
        },
    ).json()["data"]


def debt(client, h, did):
    response = client.get("/api/v1/debts/" + did, headers=h)
    assert response.status_code == 200, response.text
    return response.json()["data"]


def payment_body(a, amount):
    return {"account_id": a, "amount": str(amount), "reason": "To‘lov"}


def counts(cid):
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        return [
            db.execute(f"SELECT count(*) FROM {table} WHERE company_id=%s", (cid,)).fetchone()[0]
            for table in (
                "expenses",
                "debts",
                "debt_payments",
                "money_transactions",
                "business_operations",
                "command_keys",
                "audit_events",
            )
        ]


def test_expense_partial_payment_payable_and_reversal_are_atomic(client):
    _, cid, h, b, _, _, a, _, category, supplier = finance(client)
    payload = expense_body(b[0], category, a[0], "80") | {
        "paid_amount": "30",
        "supplier_id": supplier,
    }
    key = uuid4().hex
    result = post(client, "/expenses", h, payload, key=key).json()["data"]
    assert result["paid_amount"] == "30.00" and result["debt_amount"] == "50.00"
    did = result["debt_id"]
    assert cash_balance(client, h, a[0]) == 70
    assert debt(client, h, did)["type"] == "PAYABLE"
    before = counts(cid)
    retry = post(client, "/expenses", h, payload, key=key).json()
    assert retry["meta"]["replayed"] and retry["data"] == result
    assert counts(cid) == before
    paid = post(client, f"/debts/{did}/payments", h, payment_body(a[0], 20)).json()["data"]
    assert paid["direction"] == "OUT" and paid["remaining_after"] == "30.00"
    assert cash_balance(client, h, a[0]) == 50
    rev = post(
        client, f"/debt-payments/{paid['id']}/reversals", h, {"reason": "Xato hisob"}
    ).json()["data"]
    assert rev["direction"] == "IN" and rev["remaining_after"] == "50.00"
    assert cash_balance(client, h, a[0]) == 70
    assert debt(client, h, did)["settlement_status"] == "OPEN"
    assert client.get("/api/v1/expenses/" + result["id"], headers=h).json()["data"] == result
    post(client, f"/debt-payments/{paid['id']}/reversals", h, {"reason": "Again"}, status=409)
    post(
        client,
        f"/debt-payments/{rev['id']}/reversals",
        h,
        {"reason": "Reverse reversal"},
        status=409,
    )


def test_sale_debt_partial_full_payment_preserves_sale_and_replays(client):
    _, cid, h, _, w, p, a, customer, _, _ = finance(client)
    sale = post(
        client,
        "/sales",
        h,
        sale_body(w[0], p[0], a[0])
        | {"payments": [], "customer_id": customer, "due_date": "2000-01-01"},
    ).json()["data"]
    did = sale["debt_id"]
    key = uuid4().hex
    part = post(client, f"/debts/{did}/payments", h, payment_body(a[0], 7), key=key).json()["data"]
    assert debt(client, h, did)["remaining_amount"] == "13.00"
    assert debt(client, h, did)["is_overdue"]
    assert cash_balance(client, h, a[0]) == 107
    post(client, f"/debts/{did}/payments", h, payment_body(a[0], 13))
    assert debt(client, h, did)["settlement_status"] == "PAID"
    assert not debt(client, h, did)["is_overdue"]
    assert client.get("/api/v1/debts?overdue=true", headers=h).json()["data"] == []
    assert client.get("/api/v1/sales/" + sale["id"], headers=h).json()["data"] == sale
    before = counts(cid)
    assert (
        post(client, f"/debts/{did}/payments", h, payment_body(a[0], "7.00"), key=key).json()[
            "data"
        ]
        == part
    )
    post(client, f"/debts/{did}/payments", h, payment_body(a[0], 1), status=409)
    post(client, f"/debts/{did}/payments", h, payment_body(a[0], 8), key=key, status=409)
    assert counts(cid) == before
    revkey = uuid4().hex
    reverse = post(
        client, f"/debt-payments/{part['id']}/reversals", h, {"reason": "Qaytarish"}, key=revkey
    ).json()["data"]
    assert debt(client, h, did)["remaining_amount"] == "7.00"
    assert cash_balance(client, h, a[0]) == 113
    assert (
        post(
            client, f"/debt-payments/{part['id']}/reversals", h, {"reason": "Qaytarish"}, key=revkey
        ).json()["data"]
        == reverse
    )
    rows = client.get("/api/v1/debt-payments?debt_id=" + did, headers=h).json()["data"]
    assert len(rows) == 3
    assert client.get("/api/v1/debt-payments/" + part["id"], headers=h).json()["data"] == part


def test_openings_do_not_create_cash_and_remaining_filters_are_current(client):
    _, _, h, b, _, _, a, customer, _, supplier = finance(client)
    receive = opening(client, h, b[0], customer)
    payable = opening(client, h, b[0], supplier, kind="PAYABLE", amount="60")
    assert cash_balance(client, h, a[0]) == 100
    assert len(client.get("/api/v1/debts?overdue=true", headers=h).json()["data"]) == 2
    post(client, f"/debts/{receive['id']}/payments", h, payment_body(a[0], 20))
    partial = client.get("/api/v1/debts?settlement_status=PARTIAL", headers=h).json()["data"]
    assert [r["id"] for r in partial] == [receive["id"]]
    payables = client.get("/api/v1/debts?type=PAYABLE", headers=h).json()["data"]
    assert [r["id"] for r in payables] == [payable["id"]]
    page = client.get("/api/v1/debts?limit=1", headers=h).json()
    assert len(page["data"]) == 1 and page["meta"]["next_cursor"]
    assert (
        len(
            client.get(
                "/api/v1/debts?limit=1&after=" + page["meta"]["next_cursor"], headers=h
            ).json()["data"]
        )
        == 1
    )


def test_insufficient_money_and_audit_failure_roll_back_everything(client, monkeypatch):
    _, cid, h, b, _, _, a, _, category, supplier = finance(client)
    before = counts(cid)
    post(client, "/expenses", h, expense_body(b[0], category, a[0], "101"), status=409)
    assert counts(cid) == before and cash_balance(client, h, a[0]) == 100
    from app.modules.expenses import service

    def reject(*args, **kwargs):
        raise AppError("AUDIT_UNAVAILABLE", "Test", 503)

    monkeypatch.setattr(service, "audit", reject)
    payload = expense_body(b[0], category, a[0], "50") | {
        "paid_amount": "20",
        "supplier_id": supplier,
    }
    post(client, "/expenses", h, payload, status=503)
    assert counts(cid) == before and cash_balance(client, h, a[0]) == 100


def test_concurrent_debt_retry_and_competing_payments(client, real_settings):
    _, _, h, b, _, _, a, customer, _, _ = finance(client)
    did = opening(client, h, b[0], customer)["id"]
    key = uuid4().hex

    def submit(amount, idem):
        with TestClient(create_app(real_settings)) as c:
            return c.post(
                f"/api/v1/debts/{did}/payments",
                headers={**h, "Idempotency-Key": idem},
                json=payment_body(a[0], amount),
            )

    with ThreadPoolExecutor(max_workers=4) as pool:
        rows = list(pool.map(lambda _: submit(10, key), range(4)))
    assert [r.status_code for r in rows] == [201] * 4
    assert len({r.json()["data"]["id"] for r in rows}) == 1
    assert cash_balance(client, h, a[0]) == 110
    with ThreadPoolExecutor(max_workers=3) as pool:
        rows = list(pool.map(lambda _: submit(70, uuid4().hex), range(3)))
    assert sorted(r.status_code for r in rows) == [201, 409, 409]
    assert debt(client, h, did)["remaining_amount"] == "20.00"
    assert cash_balance(client, h, a[0]) == 180


def test_concurrent_expenses_cannot_overdraw(client, real_settings):
    _, _, h, b, _, _, a, _, category, _ = finance(client)

    def submit(_):
        with TestClient(create_app(real_settings)) as c:
            return c.post(
                "/api/v1/expenses",
                headers={**h, "Idempotency-Key": uuid4().hex},
                json=expense_body(b[0], category, a[0], "70"),
            )

    with ThreadPoolExecutor(max_workers=3) as pool:
        rows = list(pool.map(submit, range(3)))
    assert sorted(r.status_code for r in rows) == [201, 409, 409]
    assert cash_balance(client, h, a[0]) == 30


def test_receivable_reversal_requires_available_cash(client):
    _, cid, h, b, _, _, a, customer, category, _ = finance(client)
    did = opening(client, h, b[0], customer)["id"]
    paid = post(client, f"/debts/{did}/payments", h, payment_body(a[0], 50)).json()["data"]
    post(client, "/expenses", h, expense_body(b[0], category, a[0], "150"))
    before = counts(cid)
    post(client, f"/debt-payments/{paid['id']}/reversals", h, {"reason": "No funds"}, status=409)
    assert counts(cid) == before and debt(client, h, did)["remaining_amount"] == "50.00"


@pytest.mark.parametrize(
    "role", ["OWNER", "DIRECTOR", "ACCOUNTANT", "MANAGER", "CASHIER", "VIEWER", "WAREHOUSE_MANAGER"]
)
def test_expense_supplier_and_opening_role_permissions(client, role):
    owner, cid, h, b, _, _, a, customer, category, _ = finance(client)
    uid, token = account(client)
    mid = add_member(client, owner, cid, uid, role)
    rh = headers(token, cid)
    if role in {"CASHIER", "WAREHOUSE_MANAGER"}:
        assert (
            client.patch(
                f"/api/v1/memberships/{mid}/scope",
                headers=h,
                json={"scope_mode": "ASSIGNED", "branch_ids": [b[0]]},
            ).status_code
            == 200
        )
    write = role in {"OWNER", "ACCOUNTANT"}
    post(client, "/expenses", rh, expense_body(b[0], category, a[0]), status=201 if write else 403)
    post(
        client,
        "/debts/openings",
        rh,
        {
            "branch_id": b[0],
            "party_id": customer,
            "type": "RECEIVABLE",
            "amount": "10",
            "reason": "Role",
        },
        status=201 if write else 403,
    )
    response = client.post("/api/v1/suppliers", headers=rh, json={"name": "Role supplier"})
    assert response.status_code == (201 if role in {"OWNER", "ACCOUNTANT", "MANAGER"} else 403)


def test_cashier_collects_only_own_sale_debt_to_assigned_account(client):
    owner, cid, h, b, w, p, a, customer, _, _ = finance(client)
    uid, token = account(client)
    mid = add_member(client, owner, cid, uid, "CASHIER")
    rh = headers(token, cid)
    client.patch(
        f"/api/v1/memberships/{mid}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [b[0]]},
    )
    assigned = create(
        client,
        "/financial-accounts",
        h,
        {"name": "Kassir", "type": "CASH", "branch_id": b[0], "cashier_membership_id": mid},
    )["id"]
    sale = post(
        client,
        "/sales",
        rh,
        sale_body(w[0], p[0], assigned) | {"payments": [], "customer_id": customer},
    ).json()["data"]
    did = sale["debt_id"]
    post(client, f"/debts/{did}/payments", rh, payment_body(a[0], 5), status=404)
    key = uuid4().hex
    paid = post(client, f"/debts/{did}/payments", rh, payment_body(assigned, 5), key=key).json()[
        "data"
    ]
    post(client, f"/debt-payments/{paid['id']}/reversals", rh, {"reason": "No"}, status=403)
    assert cash_balance(client, h, assigned) == 5
    client.patch(
        f"/api/v1/memberships/{mid}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [b[1]]},
    )
    post(client, f"/debts/{did}/payments", rh, payment_body(assigned, 5), key=key, status=404)
    assert client.get("/api/v1/debt-payments/" + paid["id"], headers=rh).status_code == 404


def test_cross_tenant_inputs_scope_and_new_table_rls(client):
    owner, cid, h, b, _, _, a, customer, category, supplier = finance(client)
    _, _, other, ob, _, _, oa, ocustomer, ocat, osupplier = finance(client)
    for changes in (
        {"branch_id": ob[0]},
        {"category_id": ocat},
        {"payment_account_id": oa[0]},
        {"supplier_id": osupplier},
        {"supplier_id": customer},
    ):
        post(client, "/expenses", h, expense_body(b[0], category, a[0]) | changes, status=404)
    did = opening(client, h, b[0], customer)["id"]
    paid = post(client, f"/debts/{did}/payments", h, payment_body(a[0], 10)).json()["data"]
    assert client.get("/api/v1/debts/" + did, headers=other).status_code == 404
    assert client.get("/api/v1/debt-payments/" + paid["id"], headers=other).status_code == 404
    post(client, f"/debts/{did}/payments", other, payment_body(oa[0], 1), status=404)
    post(client, f"/debts/{did}/payments", h, payment_body(a[1], 1), status=422)
    exp = post(client, "/expenses", h, expense_body(b[0], category, a[0])).json()["data"]
    assert client.get("/api/v1/expenses/" + exp["id"], headers=other).status_code == 404
    uid, token = account(client)
    mid = add_member(client, owner, cid, uid, "VIEWER")
    rh = headers(token, cid)
    client.patch(
        f"/api/v1/memberships/{mid}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [b[1]]},
    )
    assert client.get("/api/v1/expenses", headers=rh).json()["data"] == []
    assert client.get("/api/v1/debts", headers=rh).json()["data"] == []
    for table in ("expenses", "debt_payments", "expense_categories"):
        with psycopg.connect(
            os.environ["TEST_APP_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
        ) as db:
            assert db.execute(f"SELECT count(*) FROM {table}").fetchone()[0] == 0
            db.execute("SELECT set_config('app.company_id',%s,true)", (cid,))
            assert db.execute(f"SELECT count(*) FROM {table}").fetchone()[0] > 0
            if table != "expense_categories":
                with pytest.raises(psycopg.errors.InsufficientPrivilege):
                    db.execute(f"UPDATE {table} SET amount=0")


def test_category_defaults_archive_and_supplier_validation(client):
    _, _, h, b, _, _, a, _, category, supplier = finance(client)
    assert len(client.post("/api/v1/expense-categories/defaults", headers=h).json()["data"]) == 8
    assert client.post("/api/v1/expense-categories/defaults", headers=h).json()["data"] == []
    assert len(client.get("/api/v1/expense-categories", headers=h).json()["data"]) == 9
    assert (
        client.post("/api/v1/expense-categories", headers=h, json={"name": "Ijara"}).status_code
        == 409
    )
    assert (
        client.patch(
            "/api/v1/expense-categories/" + category,
            headers=h,
            json={"version": 1, "name": "Ijara", "is_active": False},
        ).status_code
        == 200
    )
    post(client, "/expenses", h, expense_body(b[0], category, a[0]), status=409)
    assert (
        client.patch(
            "/api/v1/expense-categories/" + category,
            headers=h,
            json={"version": 1, "name": "Ijara", "is_active": True},
        ).status_code
        == 409
    )
    assert (
        client.patch(
            "/api/v1/suppliers/" + supplier, headers=h, json={"version": 1, "is_active": False}
        ).status_code
        == 200
    )
    post(
        client,
        "/debts/openings",
        h,
        {
            "branch_id": b[0],
            "party_id": supplier,
            "type": "PAYABLE",
            "amount": "10",
            "reason": "Inactive",
        },
        status=409,
    )
    assert client.get("/api/v1/customers", headers=h).json()["data"][0]["id"] != supplier
