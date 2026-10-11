import os
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal as D
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from tests.integration.test_auth_tenants import (  # noqa: F401
    account,
    add_member,
    headers,
    real_settings,
)
from tests.integration.test_inventory import (
    balance,
    create,
    line,
)
from tests.integration.test_inventory import (
    post as stock_post,
)
from tests.integration.test_inventory import (
    setup as inventory_setup,
)

pytestmark = pytest.mark.integration


@pytest.fixture
def client(real_settings):  # noqa: F811 -- fixture imported for pytest discovery
    with TestClient(create_app(real_settings)) as client:
        yield client


def post(client, path, h, body, *, key=None, status=201):
    response = client.post(
        "/api/v1" + path, headers={**h, "Idempotency-Key": key or uuid4().hex}, json=body
    )
    assert response.status_code == status, response.text
    return response


def setup(client, product_count=1):
    owner, cid, h, branches, w, p = inventory_setup(client, product_count)
    accounts = [
        create(
            client,
            "/financial-accounts",
            h,
            {"name": f"Hisob {i}", "type": kind, "branch_id": branches[i]},
        )["id"]
        for i, kind in enumerate(("CASH", "BANK"))
    ]
    customer = create(
        client,
        "/customers",
        h,
        {"name": "Mijoz", "phone": "+998901234567", "notes": "Private note"},
    )["id"]
    stock_post(client, h, "receipts", w[0], [line(pid, 10, 10) for pid in p])
    return owner, cid, h, branches, w, p, accounts, customer


def sale_body(wid, pid, aid, quantity="1"):
    return {
        "warehouse_id": wid,
        "items": [{"product_id": pid, "quantity": quantity}],
        "payments": [{"account_id": aid, "amount": str(D(quantity) * 20)}],
    }


def cash_balance(client, h, aid):
    response = client.get("/api/v1/financial-accounts/" + aid, headers=h)
    assert response.status_code == 200, response.text
    return D(response.json()["data"]["current_balance"])


def counts(cid):
    tables = (
        "sales",
        "sale_items",
        "payments",
        "payment_allocations",
        "debts",
        "money_transactions",
        "account_transfers",
        "command_keys",
        "business_operations",
        "inventory_transactions",
        "audit_events",
    )
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        return [
            db.execute(f"SELECT count(*) FROM {table} WHERE company_id=%s", (cid,)).fetchone()[0]
            for table in tables
        ]


def test_sale_preview_product_version_and_successful_retry(client):
    _, cid, h, _, w, p, accounts, _ = setup(client)
    product = client.get("/api/v1/products/" + p[0], headers=h).json()["data"]
    payload = sale_body(w[0], p[0], accounts[0])
    payload["items"][0]["expected_product_version"] = product["version"]
    updated = client.patch(
        "/api/v1/products/" + p[0],
        headers=h,
        json={"version": product["version"], "sale_price": "25.00"},
    )
    assert updated.status_code == 200
    before = counts(cid)
    rejected = post(client, "/sales", h, payload, status=409)
    assert rejected.json()["error"]["code"] == "PRODUCT_VERSION_CONFLICT"
    assert counts(cid) == before
    payload["items"][0]["expected_product_version"] = updated.json()["data"]["version"]
    payload["payments"][0]["amount"] = "25.00"
    key = uuid4().hex
    sale = post(client, "/sales", h, payload, key=key).json()["data"]
    edited = client.patch(
        "/api/v1/products/" + p[0],
        headers=h,
        json={"version": updated.json()["data"]["version"], "sale_price": "30.00"},
    )
    assert edited.status_code == 200
    before = counts(cid)
    replay = post(client, "/sales", h, payload, key=key).json()
    assert replay["data"] == sale
    assert replay["meta"]["replayed"] is True
    assert counts(cid) == before


def test_sale_split_payment_credit_cogs_and_stock_are_atomic(client):
    _, cid, h, _, w, p, a, customer = setup(client)
    stock_post(client, h, "receipts", w[0], [line(p[0], 10, 20)])
    post(
        client,
        f"/financial-accounts/{a[0]}/opening",
        h,
        {"amount": "100", "reason": "Boshlang‘ich"},
    )
    payload = {
        "warehouse_id": w[0],
        "customer_id": customer,
        "due_date": "2030-01-01",
        "items": [{"product_id": p[0], "quantity": "2", "discount_amount": "2"}],
        "discount_amount": "3",
        "payments": [{"account_id": a[0], "amount": "10"}, {"account_id": a[1], "amount": "15"}],
    }
    sale = post(client, "/sales", h, payload).json()["data"]
    assert {
        key: D(sale[key])
        for key in (
            "gross_amount",
            "total_amount",
            "paid_amount",
            "debt_amount",
            "cogs_amount",
            "gross_profit",
        )
    } == {
        "gross_amount": D(40),
        "total_amount": D(35),
        "paid_amount": D(25),
        "debt_amount": D(10),
        "cogs_amount": D(30),
        "gross_profit": D(5),
    }
    assert sale["payment_status"] == "PARTIAL"
    assert cash_balance(client, h, a[0]) == 110 and cash_balance(client, h, a[1]) == 15
    stock = balance(client, h, w[0], p[0])
    assert D(stock["quantity"]) == 18 and D(stock["inventory_value"]) == 270
    debt = client.get("/api/v1/debts/" + sale["debt_id"], headers=h).json()["data"]
    assert D(debt["original_amount"]) == D(debt["remaining_amount"]) == 10
    assert debt["settlement_status"] == "OPEN" and debt["is_overdue"] is False
    for payment in sale["payments"]:
        result = client.get("/api/v1/payments/" + payment["id"], headers=h)
        assert result.status_code == 200
        assert result.json()["data"]["allocation"]["sale_id"] == sale["id"]
    stock_post(client, h, "receipts", w[0], [line(p[0], 10, 100)])
    assert (
        D(client.get("/api/v1/sales/" + sale["id"], headers=h).json()["data"]["cogs_amount"]) == 30
    )
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        assert (
            db.execute(
                "SELECT sum(amount) FROM payment_allocations WHERE company_id=%s", (cid,)
            ).fetchone()[0]
            == 25
        )
        rows = db.execute(
            """SELECT a.current_balance,
                sum(CASE WHEN m.direction='IN' THEN m.amount ELSE -m.amount END)
            FROM financial_accounts a JOIN money_transactions m
                ON (a.company_id,a.id)=(m.company_id,m.account_id)
            WHERE a.company_id=%s GROUP BY a.id""",
            (cid,),
        ).fetchall()
        assert len(rows) == 2 and all(actual == ledger for actual, ledger in rows)


def test_sale_idempotency_conflicts_and_historical_snapshots(client):
    _, cid, h, _, w, p, a, _ = setup(client)
    key = uuid4().hex
    payload = sale_body(w[0], p[0], a[0])
    original = post(client, "/sales", h, payload, key=key).json()
    before = counts(cid)
    payload["payments"][0]["amount"] = "20.00"
    payload["items"][0]["quantity"] = "1.000000"
    replay = post(client, "/sales", h, payload, key=key).json()
    assert replay["data"] == original["data"] and replay["meta"]["replayed"]
    assert counts(cid) == before
    payload["items"][0]["price"] = "19"
    post(client, "/sales", h, payload, key=key, status=409)
    payload["items"][0].pop("price")
    patch = client.patch(
        "/api/v1/products/" + p[0],
        headers=h,
        json={"version": 1, "name": "New name", "sale_price": "99", "is_active": False},
    )
    assert patch.status_code == 200
    assert post(client, "/sales", h, payload, key=key).json()["data"] == original["data"]
    post(client, "/sales", h, payload, status=409)


def test_sale_failure_rolls_back_all_postings_and_key_can_retry(client, monkeypatch):
    from app.core.errors import AppError
    from app.modules.sales import service

    _, cid, h, _, w, p, a, customer = setup(client, 2)
    before = counts(cid)
    key = uuid4().hex
    payload = {
        "warehouse_id": w[0],
        "customer_id": customer,
        "items": [{"product_id": p[0], "quantity": "2"}, {"product_id": p[1], "quantity": "20"}],
        "payments": [{"account_id": a[0], "amount": "20"}],
    }
    post(client, "/sales", h, payload, key=key, status=409)
    assert counts(cid) == before and D(balance(client, h, w[0], p[0])["quantity"]) == 10
    payload["items"][1]["quantity"] = "2"
    original_audit = service.audit

    def fail(*args, **kwargs):
        raise AppError("AUDIT_UNAVAILABLE", "Injected test failure", 503)

    monkeypatch.setattr(service, "audit", fail)
    post(client, "/sales", h, payload, key=key, status=503)
    assert counts(cid) == before and cash_balance(client, h, a[0]) == 0
    assert D(balance(client, h, w[0], p[0])["quantity"]) == 10
    monkeypatch.setattr(service, "audit", original_audit)
    assert not post(client, "/sales", h, payload, key=key).json()["meta"]["replayed"]
    assert cash_balance(client, h, a[0]) == 20


def test_concurrent_sale_retry_and_insufficient_stock(client):
    _, cid, h, _, w, p, a, _ = setup(client)
    key = uuid4().hex
    payload = sale_body(w[0], p[0], a[0])
    with ThreadPoolExecutor(max_workers=4) as executor:
        responses = list(
            executor.map(lambda _: post(client, "/sales", h, payload, key=key), range(4))
        )
    assert len({response.json()["data"]["id"] for response in responses}) == 1
    assert sum(not response.json()["meta"]["replayed"] for response in responses) == 1

    def buy(_):
        return client.post(
            "/api/v1/sales",
            headers={**h, "Idempotency-Key": uuid4().hex},
            json=sale_body(w[0], p[0], a[0], "7"),
        )

    with ThreadPoolExecutor(max_workers=2) as executor:
        responses = list(executor.map(buy, range(2)))
    assert sorted(response.status_code for response in responses) == [201, 409]
    assert D(balance(client, h, w[0], p[0])["quantity"]) == 2
    assert cash_balance(client, h, a[0]) == 160
    assert counts(cid)[:5] == [2, 2, 2, 2, 0]


def test_credit_without_customer_overpayment_and_zero_price(client):
    _, cid, h, _, w, p, a, customer = setup(client)
    before = counts(cid)
    payload = sale_body(w[0], p[0], a[0])
    payload["payments"] = []
    post(client, "/sales", h, payload, status=422)
    payload["payments"] = [{"account_id": a[0], "amount": "21"}]
    post(client, "/sales", h, payload, status=422)
    payload["payments"][0]["amount"] = "20"
    payload["due_date"] = "2030-01-01"
    post(client, "/sales", h, payload, status=422)
    assert counts(cid) == before
    payload["payments"] = []
    payload["customer_id"] = customer
    payload["due_date"] = "2020-01-01"
    credit = post(client, "/sales", h, payload).json()["data"]
    assert credit["payment_status"] == "UNPAID"
    assert (
        client.get("/api/v1/debts", headers=h, params={"overdue": True}).json()["data"][0]["id"]
        == credit["debt_id"]
    )
    free = {"warehouse_id": w[0], "items": [{"product_id": p[0], "quantity": "1", "price": "0"}]}
    gift = post(client, "/sales", h, free).json()["data"]
    assert gift["payment_status"] == "PAID" and gift["debt_id"] is None and gift["payments"] == []
    assert D(gift["cogs_amount"]) == 10 and D(gift["gross_profit"]) == -10


def test_account_opening_transfer_replay_and_concurrent_balance(client):
    _, cid, h, _, _, _, a, _ = setup(client)
    key = uuid4().hex
    first = post(
        client,
        f"/financial-accounts/{a[0]}/opening",
        h,
        {"amount": "100", "reason": "Initial"},
        key=key,
    ).json()["data"]
    assert (
        post(
            client,
            f"/financial-accounts/{a[0]}/opening",
            h,
            {"amount": "100.00", "reason": "Initial"},
            key=key,
        ).json()["data"]
        == first
    )
    post(
        client,
        f"/financial-accounts/{a[0]}/opening",
        h,
        {"amount": "1", "reason": "Again"},
        status=409,
    )
    transfer = {"from_account_id": a[0], "to_account_id": a[1], "amount": "10", "reason": "Bankka"}
    key = uuid4().hex
    tx = post(client, "/account-transfers", h, transfer, key=key).json()["data"]
    assert post(client, "/account-transfers", h, transfer, key=key).json()["data"] == tx
    assert cash_balance(client, h, a[0]) == 90 and cash_balance(client, h, a[1]) == 10

    def move(_):
        return client.post(
            "/api/v1/account-transfers",
            headers={**h, "Idempotency-Key": uuid4().hex},
            json={**transfer, "amount": "80"},
        )

    with ThreadPoolExecutor(max_workers=2) as executor:
        responses = list(executor.map(move, range(2)))
    assert sorted(r.status_code for r in responses) == [201, 409]
    assert cash_balance(client, h, a[0]) + cash_balance(client, h, a[1]) == 100
    assert client.get("/api/v1/account-transfers/" + tx["id"], headers=h).status_code == 200
    rows = client.get("/api/v1/money-transactions", headers=h).json()["data"]
    assert (
        sum(
            D(row["amount"]) if row["direction"] == "IN" else -D(row["amount"])
            for row in rows
            if row["kind"] == "TRANSFER"
        )
        == 0
    )
    assert counts(cid)[6] == 2


def test_transfer_destination_overflow_rolls_back_source(client):
    _, cid, h, _, _, _, a, _ = setup(client)
    post(client, f"/financial-accounts/{a[0]}/opening", h, {"amount": "10", "reason": "Initial"})
    post(
        client,
        f"/financial-accounts/{a[1]}/opening",
        h,
        {"amount": "9999999999999999.99", "reason": "Max"},
    )
    before = counts(cid)
    post(
        client,
        "/account-transfers",
        h,
        {"from_account_id": a[0], "to_account_id": a[1], "amount": "1", "reason": "Overflow"},
        status=422,
    )
    assert cash_balance(client, h, a[0]) == 10 and counts(cid) == before


def test_cashier_own_account_branch_price_and_private_fields(client):
    owner, cid, h, branches, w, p, a, customer = setup(client)
    user, token = account(client)
    mid = add_member(client, owner, cid, user, "CASHIER")
    rh = headers(token, cid)
    assert client.get("/api/v1/financial-accounts", headers=rh).json()["data"] == []
    assert client.get("/api/v1/customers", headers=rh).status_code == 403
    client.patch(
        f"/api/v1/memberships/{mid}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [branches[0]]},
    )
    assigned = create(
        client,
        "/financial-accounts",
        h,
        {
            "name": "Kassir kassasi",
            "type": "CASH",
            "branch_id": branches[0],
            "cashier_membership_id": mid,
        },
    )["id"]
    assert [
        row["id"] for row in client.get("/api/v1/financial-accounts", headers=rh).json()["data"]
    ] == [assigned]
    assert client.get("/api/v1/financial-accounts/" + a[0], headers=rh).status_code == 404
    post(client, "/sales", rh, sale_body(w[0], p[0], a[0]), status=404)
    for field, value in [("price", "19"), ("discount_amount", "1")]:
        payload = sale_body(w[0], p[0], assigned)
        payload["items"][0][field] = value
        post(client, "/sales", rh, payload, status=403)
    post(client, "/sales", rh, sale_body(w[1], p[0], assigned), status=404)
    key = uuid4().hex
    payload = sale_body(w[0], p[0], assigned)
    sale = post(client, "/sales", rh, payload, key=key).json()["data"]
    assert "cogs_amount" not in sale and "unit_cost_snapshot" not in sale["items"][0]
    assert "notes" not in client.get("/api/v1/customers/" + customer, headers=rh).json()["data"]
    assert (
        client.patch(
            "/api/v1/customers/" + customer, headers=rh, json={"version": 1, "notes": "Hidden"}
        ).status_code
        == 403
    )
    owner_sale = post(client, "/sales", h, sale_body(w[0], p[0], a[0])).json()["data"]
    assert client.get("/api/v1/sales/" + owner_sale["id"], headers=rh).status_code == 404
    post(
        client,
        "/account-transfers",
        rh,
        {"from_account_id": assigned, "to_account_id": a[0], "amount": "1", "reason": "No"},
        status=403,
    )
    current = client.get("/api/v1/financial-accounts/" + assigned, headers=h).json()["data"]
    assert (
        client.patch(
            "/api/v1/financial-accounts/" + assigned,
            headers=h,
            json={"version": current["version"], "cashier_membership_id": None},
        ).status_code
        == 200
    )
    post(client, "/sales", rh, payload, key=key, status=404)


@pytest.mark.parametrize(
    "role,sell,cost,transfer",
    [
        ("OWNER", True, True, True),
        ("DIRECTOR", False, True, False),
        ("ACCOUNTANT", True, True, True),
        ("MANAGER", True, False, False),
        ("VIEWER", False, False, False),
        ("WAREHOUSE_MANAGER", False, False, False),
    ],
)
def test_sales_finance_role_permissions(client, role, sell, cost, transfer):
    owner, cid, h, branches, w, p, a, _ = setup(client)
    user, token = account(client)
    mid = add_member(client, owner, cid, user, role)
    rh = headers(token, cid)
    if role == "WAREHOUSE_MANAGER":
        client.patch(
            f"/api/v1/memberships/{mid}/scope",
            headers=h,
            json={"scope_mode": "ASSIGNED", "branch_ids": [branches[0]]},
        )
    customer = client.post("/api/v1/customers", headers=rh, json={"name": "Role customer"})
    assert customer.status_code == (201 if sell else 403), customer.text
    response = post(client, "/sales", rh, sale_body(w[0], p[0], a[0]), status=201 if sell else 403)
    if sell:
        assert ("cogs_amount" in response.json()["data"]) == cost
    post(
        client,
        "/account-transfers",
        rh,
        {"from_account_id": a[0], "to_account_id": a[1], "amount": "1", "reason": "Role"},
        status=201 if transfer else 403,
    )


def test_foreign_tenant_references_and_scoped_financial_reads(client):
    owner, cid, h, branches, w, p, a, customer = setup(client)
    _, _, other, _, ow, op, oa, ocustomer = setup(client)
    payload = sale_body(w[0], p[0], a[0])
    for change in (
        {"warehouse_id": ow[0]},
        {"customer_id": ocustomer},
        {"items": [{"product_id": op[0], "quantity": "1"}]},
        {"payments": [{"account_id": oa[0], "amount": "20"}]},
    ):
        post(client, "/sales", h, {**payload, **change}, status=404)
    post(
        client,
        "/account-transfers",
        h,
        {"from_account_id": a[0], "to_account_id": oa[0], "amount": "1", "reason": "Foreign"},
        status=404,
    )
    sale = post(client, "/sales", h, {**payload, "payments": [], "customer_id": customer}).json()[
        "data"
    ]
    assert client.get("/api/v1/debts/" + sale["debt_id"], headers=other).status_code == 404
    assert client.get("/api/v1/sales/" + sale["id"], headers=other).status_code == 404
    user, token = account(client)
    mid = add_member(client, owner, cid, user, "VIEWER")
    rh = headers(token, cid)
    client.patch(
        f"/api/v1/memberships/{mid}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [branches[1]]},
    )
    assert client.get("/api/v1/sales", headers=rh).json()["data"] == []
    assert client.get("/api/v1/debts", headers=rh).json()["data"] == []
    assert client.get("/api/v1/financial-accounts/" + a[0], headers=rh).status_code == 404


def test_account_customer_archives_versions_and_sale_list_pagination(client):
    _, _, h, _, w, p, a, customer = setup(client)
    assert (
        client.patch(
            "/api/v1/customers/" + customer, headers=h, json={"version": 1, "name": "Updated"}
        ).status_code
        == 200
    )
    assert (
        client.patch(
            "/api/v1/customers/" + customer, headers=h, json={"version": 1, "name": "Stale"}
        ).status_code
        == 409
    )
    assert (
        client.patch(
            "/api/v1/customers/" + customer, headers=h, json={"version": 2, "is_active": False}
        ).status_code
        == 200
    )
    payload = sale_body(w[0], p[0], a[0])
    payload["customer_id"] = customer
    post(client, "/sales", h, payload, status=409)
    payload.pop("customer_id")
    assert (
        client.patch(
            "/api/v1/financial-accounts/" + a[1], headers=h, json={"version": 0, "is_active": False}
        ).status_code
        == 200
    )
    post(client, "/sales", h, sale_body(w[0], p[0], a[1]), status=409)
    for _ in range(3):
        post(client, "/sales", h, payload)
    current = client.get("/api/v1/financial-accounts/" + a[0], headers=h).json()["data"]
    assert (
        client.patch(
            "/api/v1/financial-accounts/" + a[0],
            headers=h,
            json={"version": current["version"], "is_active": False},
        ).status_code
        == 409
    )
    first = client.get("/api/v1/sales", headers=h, params={"limit": 2}).json()
    second = client.get(
        "/api/v1/sales", headers=h, params={"limit": 2, "after": first["meta"]["next_cursor"]}
    ).json()
    assert len({row["id"] for row in first["data"] + second["data"]}) == 3


def test_financial_rls_constraints_and_immutable_tables(client):
    _, cid, h, _, w, p, a, customer = setup(client)
    sale = post(
        client,
        "/sales",
        h,
        {
            **sale_body(w[0], p[0], a[0]),
            "customer_id": customer,
            "payments": [{"account_id": a[0], "amount": "10"}],
        },
    ).json()["data"]
    tables = (
        "parties",
        "financial_accounts",
        "sales",
        "sale_items",
        "payments",
        "payment_allocations",
        "debts",
        "money_transactions",
        "account_transfers",
        "command_keys",
    )
    with psycopg.connect(
        os.environ["TEST_APP_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        assert all(
            db.execute(f"SELECT count(*) FROM {table}").fetchone()[0] == 0 for table in tables
        )
        db.execute("SELECT set_config('app.company_id',%s,true)", (cid,))
        assert db.execute("SELECT count(*) FROM sales").fetchone()[0] == 1
        for table in tables[2:]:
            with pytest.raises(psycopg.errors.InsufficientPrivilege), db.transaction():
                db.execute(f"UPDATE {table} SET company_id=company_id WHERE company_id=%s", (cid,))
            with pytest.raises(psycopg.errors.InsufficientPrivilege), db.transaction():
                db.execute(f"DELETE FROM {table} WHERE company_id=%s", (cid,))
        with pytest.raises(psycopg.errors.CheckViolation), db.transaction():
            db.execute("UPDATE financial_accounts SET current_balance=-1 WHERE id=%s", (a[0],))
    assert client.get("/api/v1/sales/" + sale["id"], headers=h).status_code == 200
