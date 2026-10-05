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
    company,
    headers,
    real_settings,
)

pytestmark = pytest.mark.integration


@pytest.fixture
def client(real_settings):  # noqa: F811 -- fixture imported for pytest discovery
    with TestClient(create_app(real_settings)) as client:
        yield client


def create(client, path, h, body, expected=201):
    response = client.post("/api/v1" + path, headers=h, json=body)
    assert response.status_code == expected, response.text
    return response.json()["data"]


def setup(client, product_count=1):
    _, owner = account(client)
    cid = company(client, owner)
    h = headers(owner, cid)
    branches = [create(client, "/branches", h, {"name": f"Filial {i}"})["id"] for i in range(2)]
    warehouses = [
        create(client, "/warehouses", h, {"branch_id": bid, "name": f"Ombor {i}"})["id"]
        for i, bid in enumerate(branches)
    ]
    products = [
        create(
            client,
            "/products",
            h,
            {
                "sku": f"P{i}",
                "name": f"Mahsulot {i}",
                "minimum_stock": "5",
                "purchase_price": "10",
                "sale_price": "20",
            },
        )["id"]
        for i in range(product_count)
    ]
    return owner, cid, h, branches, warehouses, products


def post(client, h, route, warehouse, items, *, key=None, status=201, **fields):
    response = client.post(
        "/api/v1/inventory/" + route,
        headers={**h, "Idempotency-Key": key or uuid4().hex},
        json={"warehouse_id": warehouse, "reason": "Test operatsiya", "items": items, **fields},
    )
    assert response.status_code == status, response.text
    return response


def line(pid, quantity, cost=None):
    item = {"product_id": pid, "quantity": str(quantity)}
    if cost is not None:
        item["unit_cost"] = str(cost)
    return item


def balance(client, h, wid, pid):
    response = client.get(
        "/api/v1/inventory/stocks",
        headers=h,
        params={"warehouse_id": wid, "include_inactive": True},
    )
    assert response.status_code == 200, response.text
    return next(item for item in response.json()["data"] if item["product_id"] == pid)


def counts(cid):
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        return [
            db.execute(f"SELECT count(*) FROM {table} WHERE company_id=%s", (cid,)).fetchone()[0]
            for table in (
                "business_operations",
                "stock_documents",
                "stock_document_items",
                "inventory_transactions",
                "idempotency_records",
                "audit_events",
            )
        ]


def test_weighted_average_transfer_writeoff_and_ledger_reconcile(client):
    _, cid, h, _, w, p = setup(client)
    post(client, h, "openings", w[0], [line(p[0], 10, 10)])
    post(client, h, "receipts", w[0], [line(p[0], 10, 20)])
    stock = balance(client, h, w[0], p[0])
    assert (
        D(stock["quantity"]) == 20
        and D(stock["inventory_value"]) == 300
        and D(stock["average_cost"]) == 15
    )
    transferred = post(
        client, h, "transfers", w[0], [line(p[0], 4)], destination_warehouse_id=w[1]
    ).json()["data"]
    assert D(transferred["total_value"]) == 60
    post(client, h, "write-offs", w[1], [line(p[0], 1)])
    assert D(balance(client, h, w[0], p[0])["inventory_value"]) == 240
    assert D(balance(client, h, w[1], p[0])["inventory_value"]) == 45
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        rows = db.execute(
            """SELECT s.quantity, s.inventory_value, sum(t.quantity_delta), sum(t.value_delta)
            FROM inventory_stocks s JOIN inventory_transactions t
            ON (s.company_id,s.warehouse_id,s.product_id)=(t.company_id,t.warehouse_id,t.product_id)
            WHERE s.company_id=%s GROUP BY s.id""",
            (cid,),
        ).fetchall()
        assert len(rows) == 2
        assert all(q == dq and v == dv for q, v, dq, dv in rows)


def test_idempotency_normalization_conflict_and_archive_replay(client):
    _, cid, h, _, w, p = setup(client)
    key = uuid4().hex
    first = post(client, h, "receipts", w[0], [line(p[0], "2.00", "3.00")], key=key).json()
    before = counts(cid)
    again = post(client, h, "receipts", w[0], [line(p[0], "2", "3")], key=key).json()
    assert first["data"] == again["data"] and again["meta"]["replayed"] is True
    assert counts(cid) == before
    post(client, h, "receipts", w[0], [line(p[0], 3, 3)], key=key, status=409)
    assert (
        client.patch(
            "/api/v1/products/" + p[0], headers=h, json={"version": 1, "is_active": False}
        ).status_code
        == 200
    )
    assert (
        post(client, h, "receipts", w[0], [line(p[0], 2, 3)], key=key).json()["data"]
        == first["data"]
    )
    post(client, h, "receipts", w[0], [line(p[0], 2, 3)], status=409)


def test_partial_posting_rolls_back_every_record_and_key_can_retry(client):
    _, cid, h, _, w, p = setup(client, 2)
    post(client, h, "receipts", w[0], [line(p[0], 5, 10), line(p[1], 1, 20)])
    before = counts(cid)
    key = uuid4().hex
    post(client, h, "write-offs", w[0], [line(p[0], 2), line(p[1], 2)], key=key, status=409)
    assert counts(cid) == before
    assert D(balance(client, h, w[0], p[0])["quantity"]) == 5
    assert balance(client, h, w[0], p[0])["version"] == 1
    post(client, h, "receipts", w[0], [line(p[1], 1, 20)])
    post(client, h, "write-offs", w[0], [line(p[0], 2), line(p[1], 2)], key=key)
    assert D(balance(client, h, w[0], p[1])["inventory_value"]) == 0


def test_parallel_withdrawals_never_oversell_and_duplicate_key_posts_once(client):
    _, cid, h, _, w, p = setup(client)
    body = [line(p[0], 10, 10)]
    key = uuid4().hex
    with ThreadPoolExecutor(max_workers=4) as executor:
        responses = list(
            executor.map(lambda _: post(client, h, "receipts", w[0], body, key=key), range(4))
        )
    assert len({r.json()["data"]["id"] for r in responses}) == 1
    assert sum(not r.json()["meta"]["replayed"] for r in responses) == 1

    def withdraw(_):
        return client.post(
            "/api/v1/inventory/write-offs",
            headers={**h, "Idempotency-Key": uuid4().hex},
            json={"warehouse_id": w[0], "reason": "Parallel", "items": [line(p[0], 7)]},
        )

    with ThreadPoolExecutor(max_workers=2) as executor:
        responses = list(executor.map(withdraw, range(2)))
    assert sorted(r.status_code for r in responses) == [201, 409]
    assert D(balance(client, h, w[0], p[0])["quantity"]) == 3
    assert counts(cid)[:5] == [2, 2, 2, 2, 2]


def test_opening_once_adjustment_version_and_depletion_rounding(client):
    _, _, h, _, w, p = setup(client)
    post(client, h, "openings", w[0], [line(p[0], 3, "33.33333333")])
    post(client, h, "openings", w[0], [line(p[0], 1, 1)], status=409)
    post(
        client,
        h,
        "adjustments",
        w[0],
        [{"product_id": p[0], "counted_quantity": "4", "expected_version": 0, "unit_cost": "5"}],
        status=409,
    )
    post(
        client,
        h,
        "adjustments",
        w[0],
        [{"product_id": p[0], "counted_quantity": "4", "expected_version": 1}],
        status=422,
    )
    post(
        client,
        h,
        "adjustments",
        w[0],
        [{"product_id": p[0], "counted_quantity": "4", "expected_version": 1, "unit_cost": "5"}],
    )
    assert D(balance(client, h, w[0], p[0])["inventory_value"]) == 105
    post(
        client,
        h,
        "adjustments",
        w[0],
        [{"product_id": p[0], "counted_quantity": "3", "expected_version": 2, "unit_cost": "5"}],
        status=422,
    )
    post(
        client,
        h,
        "adjustments",
        w[0],
        [{"product_id": p[0], "counted_quantity": "3", "expected_version": 2}],
    )
    values = []
    for _ in range(3):
        values.append(
            D(post(client, h, "write-offs", w[0], [line(p[0], 1)]).json()["data"]["total_value"])
        )
    assert sum(values) == D("78.75")
    stock = balance(client, h, w[0], p[0])
    assert D(stock["quantity"]) == D(stock["inventory_value"]) == D(stock["average_cost"]) == 0
    post(client, h, "openings", w[0], [line(p[0], 1, 1)], status=409)


def test_branch_scope_cost_redaction_and_permissions(client):
    owner, cid, h, branches, w, p = setup(client)
    worker, token = account(client)
    member = add_member(client, owner, cid, worker, "WAREHOUSE_MANAGER")
    wh = headers(token, cid)
    assert client.get("/api/v1/warehouses", headers=wh).json()["data"] == []
    scoped = client.patch(
        f"/api/v1/memberships/{member}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [branches[0]]},
    )
    assert scoped.status_code == 200
    assert len(client.get("/api/v1/branches", headers=wh).json()["data"]) == 1
    assert client.get("/api/v1/branches/" + branches[1], headers=wh).status_code == 404
    assert client.get("/api/v1/warehouses/" + w[1], headers=wh).status_code == 404
    receipt = post(client, h, "receipts", w[0], [line(p[0], 10, 10)]).json()["data"]
    assert "purchase_price" not in client.get("/api/v1/products/" + p[0], headers=wh).json()["data"]
    assert "average_cost" not in balance(client, wh, w[0], p[0])
    doc = client.get("/api/v1/inventory/documents/" + receipt["id"], headers=wh).json()["data"]
    assert "total_value" not in doc and "unit_cost" not in doc["items"][0]
    post(client, wh, "receipts", w[0], [line(p[0], 1, 1)], status=403)
    post(client, wh, "transfers", w[0], [line(p[0], 1)], destination_warehouse_id=w[1], status=404)
    outgoing = post(client, wh, "write-offs", w[0], [line(p[0], 1)]).json()["data"]
    assert "total_value" not in outgoing
    ledger = client.get("/api/v1/inventory/transactions", headers=wh).json()["data"]
    assert all("value_delta" not in item for item in ledger)
    transfer = post(
        client, h, "transfers", w[0], [line(p[0], 1)], destination_warehouse_id=w[1]
    ).json()["data"]
    assert (
        client.get("/api/v1/inventory/documents/" + transfer["id"], headers=wh).status_code == 404
    )
    assert transfer["id"] not in [
        d["id"] for d in client.get("/api/v1/inventory/documents", headers=wh).json()["data"]
    ]
    # Scope is re-read on retry, so prior key does not grant access after revocation.
    key = uuid4().hex
    post(client, wh, "write-offs", w[0], [line(p[0], 1)], key=key)
    client.patch(
        f"/api/v1/memberships/{member}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": []},
    )
    post(client, wh, "write-offs", w[0], [line(p[0], 1)], key=key, status=404)


def test_cross_company_ids_and_scopes_are_rejected(client):
    owner, cid, h, branches, w, p = setup(client)
    _, _, other, otherbranches, otherw, otherp = setup(client)
    assert client.get("/api/v1/products/" + p[0], headers=other).status_code == 404
    post(client, h, "receipts", w[0], [line(otherp[0], 1, 1)], status=404)
    post(client, h, "receipts", otherw[0], [line(p[0], 1, 1)], status=404)
    post(
        client,
        h,
        "transfers",
        w[0],
        [line(p[0], 1)],
        destination_warehouse_id=otherw[0],
        status=404,
    )
    r = client.post(
        "/api/v1/warehouses", headers=h, json={"name": "Foreign", "branch_id": otherbranches[0]}
    )
    assert r.status_code == 404
    user, _ = account(client)
    member = add_member(client, owner, cid, user, "VIEWER")
    assert (
        client.patch(
            f"/api/v1/memberships/{member}/scope",
            headers=h,
            json={"scope_mode": "ASSIGNED", "branch_ids": [otherbranches[0]]},
        ).status_code
        == 404
    )
    owner_member = next(
        m
        for m in client.get("/api/v1/memberships", headers=h).json()["data"]
        if m["role"] == "OWNER"
    )
    assert (
        client.patch(
            "/api/v1/memberships/" + owner_member["id"] + "/scope",
            headers=h,
            json={"scope_mode": "ASSIGNED", "branch_ids": branches},
        ).status_code
        == 409
    )


def test_catalog_uniqueness_validation_pagination_low_stock_and_archiving(client):
    _, _, h, _, w, p = setup(client, 3)
    duplicate = client.post("/api/v1/products", headers=h, json={"sku": "P0", "name": "duplicate"})
    assert duplicate.status_code == 409
    for bad in [{"sale_price": 1.25}, {"minimum_stock": "-1"}, {"name": "  "}, {"unit": "tonna"}]:
        assert (
            client.post(
                "/api/v1/products", headers=h, json={"sku": uuid4().hex, "name": "Invalid", **bad}
            ).status_code
            == 422
        )
    first = client.get("/api/v1/products", headers=h, params={"limit": 2}).json()
    second = client.get(
        "/api/v1/products", headers=h, params={"limit": 2, "after": first["meta"]["next_cursor"]}
    ).json()
    assert len({r["id"] for r in first["data"] + second["data"]}) == 3
    assert len(client.get("/api/v1/products", headers=h, params={"q": "P0"}).json()["data"]) == 1
    low = client.get(
        "/api/v1/inventory/stocks", headers=h, params={"warehouse_id": w[0], "low_stock": True}
    ).json()["data"]
    assert len(low) == 3 and all(D(row["quantity"]) == 0 for row in low)
    post(client, h, "receipts", w[0], [line(p[0], 5, 1)])
    low = client.get(
        "/api/v1/inventory/stocks", headers=h, params={"warehouse_id": w[0], "low_stock": True}
    ).json()["data"]
    assert len(low) == 2
    assert (
        client.patch("/api/v1/warehouses/" + w[0], headers=h, json={"is_active": False}).status_code
        == 409
    )
    assert (
        client.patch("/api/v1/warehouses/" + w[1], headers=h, json={"is_active": False}).status_code
        == 200
    )
    post(client, h, "receipts", w[1], [line(p[0], 1, 1)], status=409)
    assert (
        client.patch(
            "/api/v1/products/" + p[0], headers=h, json={"version": 1, "name": "New"}
        ).status_code
        == 200
    )
    assert (
        client.patch(
            "/api/v1/products/" + p[0], headers=h, json={"version": 1, "name": "Old"}
        ).status_code
        == 409
    )
    post(client, h, "receipts", w[0], [line(p[0], 1, 1), line(p[0], 1, 2)], status=422)
    post(client, h, "transfers", w[0], [line(p[0], 1)], destination_warehouse_id=w[0], status=422)


def test_database_rls_composite_keys_and_posting_immutability(client):
    _, cid, h, _, w, p = setup(client)
    doc = post(client, h, "receipts", w[0], [line(p[0], 1, 10)]).json()["data"]
    _, othercid, _, _, otherw, _ = setup(client)
    appdsn = os.environ["TEST_APP_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    tables = (
        "products",
        "warehouses",
        "inventory_stocks",
        "business_operations",
        "stock_documents",
        "stock_document_items",
        "inventory_transactions",
        "idempotency_records",
        "membership_scopes",
        "product_categories",
    )
    with psycopg.connect(appdsn) as db:
        assert all(
            db.execute(f"SELECT count(*) FROM {table}").fetchone()[0] == 0 for table in tables
        )
        db.execute("SELECT set_config('app.company_id',%s,true)", (cid,))
        assert db.execute("SELECT count(*) FROM stock_documents").fetchone()[0] == 1
        for table in (
            "business_operations",
            "stock_documents",
            "stock_document_items",
            "inventory_transactions",
            "idempotency_records",
        ):
            with pytest.raises(psycopg.errors.InsufficientPrivilege), db.transaction():
                db.execute(f"DELETE FROM {table} WHERE company_id=%s", (cid,))
            with pytest.raises(psycopg.errors.InsufficientPrivilege), db.transaction():
                db.execute(f"UPDATE {table} SET company_id=company_id WHERE company_id=%s", (cid,))
        with pytest.raises(psycopg.errors.ForeignKeyViolation), db.transaction():
            db.execute(
                "INSERT INTO inventory_stocks (id,company_id,warehouse_id,product_id) "
                "VALUES (%s,%s,%s,%s)",
                (uuid4(), cid, otherw[0], p[0]),
            )
        with pytest.raises(psycopg.errors.InsufficientPrivilege), db.transaction():
            db.execute(
                "INSERT INTO product_categories (id,company_id,name) VALUES (%s,%s,%s)",
                (uuid4(), othercid, "Foreign"),
            )
        with pytest.raises(psycopg.errors.CheckViolation), db.transaction():
            db.execute("UPDATE inventory_stocks SET quantity=-1 WHERE company_id=%s", (cid,))
    assert client.get("/api/v1/inventory/documents/" + doc["id"], headers=h).status_code == 200


@pytest.mark.parametrize(
    "role,can_post,can_cost,can_catalog",
    [
        ("DIRECTOR", False, True, False),
        ("ACCOUNTANT", True, True, False),
        ("MANAGER", False, False, True),
        ("CASHIER", False, False, False),
        ("VIEWER", False, False, False),
    ],
)
def test_inventory_role_matrix(client, role, can_post, can_cost, can_catalog):
    owner, cid, h, _, w, p = setup(client)
    user, pair = account(client)
    mid = add_member(client, owner, cid, user, role)
    assert (
        client.patch(
            f"/api/v1/memberships/{mid}/scope", headers=h, json={"scope_mode": "ALL"}
        ).status_code
        == 200
    )
    rh = headers(pair, cid)
    post(client, rh, "receipts", w[0], [line(p[0], 1, 10)], status=201 if can_post else 403)
    product = client.get("/api/v1/products/" + p[0], headers=rh).json()["data"]
    assert ("purchase_price" in product) == can_cost
    result = client.post(
        "/api/v1/products", headers=rh, json={"sku": "ROLE-TEST", "name": "Role test"}
    )
    assert result.status_code == (201 if can_catalog else 403)
    if role == "MANAGER":
        assert (
            client.post(
                "/api/v1/products",
                headers=rh,
                json={"sku": "NO-COST", "name": "Hidden", "purchase_price": "1"},
            ).status_code
            == 403
        )
        assert (
            client.patch(
                f"/api/v1/memberships/{mid}/scope", headers=h, json={"scope_mode": "ASSIGNED"}
            ).status_code
            == 200
        )
        assert (
            client.post(
                "/api/v1/products", headers=rh, json={"sku": "SCOPED", "name": "Scoped"}
            ).status_code
            == 403
        )
        assert (
            client.post("/api/v1/branches", headers=rh, json={"name": "Scoped"}).status_code == 403
        )
    if role in {"DIRECTOR", "ACCOUNTANT"}:
        client.patch(f"/api/v1/memberships/{mid}/scope", headers=h, json={"scope_mode": "ASSIGNED"})
        assert client.get("/api/v1/audit-events", headers=rh).status_code == 403


def test_audit_failure_rolls_back_completed_posting_and_retry(client, monkeypatch):
    from app.core.errors import AppError
    from app.modules.inventory import service

    _, cid, h, _, w, p = setup(client)
    before = counts(cid)
    key = uuid4().hex
    original = service.audit

    def fail_audit(*args, **kwargs):
        raise AppError("AUDIT_UNAVAILABLE", "Test audit unavailable", 503)

    monkeypatch.setattr(service, "audit", fail_audit)
    post(client, h, "receipts", w[0], [line(p[0], 2, 10)], key=key, status=503)
    assert counts(cid) == before
    assert balance(client, h, w[0], p[0])["version"] == 0
    monkeypatch.setattr(service, "audit", original)
    response = post(client, h, "receipts", w[0], [line(p[0], 2, 10)], key=key)
    assert response.json()["meta"]["replayed"] is False
    assert D(balance(client, h, w[0], p[0])["inventory_value"]) == 20


def test_categories_barcode_foreign_parent_and_product_immutable_unit(client):
    _, _, h, _, _, p = setup(client)
    root = create(client, "/product-categories", h, {"name": "Oziq-ovqat"})
    child = create(client, "/product-categories", h, {"name": "Mevalar", "parent_id": root["id"]})
    assert len(client.get("/api/v1/product-categories", headers=h).json()["data"]) == 2
    assert (
        client.post("/api/v1/product-categories", headers=h, json={"name": "Mevalar"}).status_code
        == 409
    )
    assert (
        client.post(
            "/api/v1/product-categories",
            headers=h,
            json={"name": "Other", "parent_id": str(uuid4())},
        ).status_code
        == 404
    )
    patch = client.patch(
        "/api/v1/products/" + p[0],
        headers=h,
        json={"version": 1, "category_id": child["id"], "barcode": "BAR1"},
    )
    assert patch.status_code == 200
    assert (
        len(
            client.get("/api/v1/products", headers=h, params={"category_id": child["id"]}).json()[
                "data"
            ]
        )
        == 1
    )
    assert (
        client.post(
            "/api/v1/products",
            headers=h,
            json={"sku": "DUPBAR", "name": "Duplicate", "barcode": "BAR1"},
        ).status_code
        == 409
    )
    assert (
        client.patch(
            "/api/v1/products/" + p[0], headers=h, json={"version": 2, "unit": "kg"}
        ).status_code
        == 422
    )
    assert (
        client.patch(
            "/api/v1/products/" + p[0],
            headers=h,
            json={"version": 2, "category_id": None, "barcode": None},
        ).status_code
        == 200
    )
