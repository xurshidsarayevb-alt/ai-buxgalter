import os
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from io import BytesIO
from uuid import uuid4
from zoneinfo import ZoneInfo

import psycopg
import pytest
from openpyxl import load_workbook

from tests.integration.test_auth_tenants import account, add_member, headers
from tests.integration.test_expenses_debts import expense_body, finance, opening, payment_body
from tests.integration.test_inventory import line
from tests.integration.test_inventory import post as stock_post
from tests.integration.test_sales_cash import client as client
from tests.integration.test_sales_cash import post, sale_body
from tests.integration.test_sales_cash import real_settings as real_settings

pytestmark = pytest.mark.integration


def get(client, h, name, **params):
    response = client.get("/api/v1/reports/" + name, headers=h, params=params)
    assert response.status_code == 200, response.text
    return response.json()["data"]


def scenario(client):
    owner, cid, h, b, w, p, a, customer, category, supplier = finance(client)
    sale = post(
        client,
        "/sales",
        h,
        sale_body(w[0], p[0], a[0], "2")
        | {
            "payments": [{"account_id": a[0], "amount": "10"}],
            "customer_id": customer,
            "due_date": "2000-01-01",
        },
    ).json()["data"]
    expense = post(
        client,
        "/expenses",
        h,
        expense_body(b[0], category, a[0], "18") | {"paid_amount": "8", "supplier_id": supplier},
    ).json()["data"]
    post(client, f"/debts/{sale['debt_id']}/payments", h, payment_body(a[0], 12))
    payment = post(
        client, f"/debts/{expense['debt_id']}/payments", h, payment_body(a[0], 4)
    ).json()["data"]
    post(client, f"/debt-payments/{payment['id']}/reversals", h, {"reason": "Xato hisob"})
    post(
        client,
        "/account-transfers",
        h,
        {
            "from_account_id": a[0],
            "to_account_id": a[1],
            "amount": "20",
            "reason": "Bankka topshirildi",
        },
    )
    stock_post(client, h, "write-offs", w[0], [line(p[0], 1)])
    opening(client, h, b[0], customer, amount="7")
    opening(client, h, b[0], supplier, kind="PAYABLE", amount="11")
    return owner, cid, h, b, w, p, a


def test_reports_reconcile_accrual_cash_debt_and_stock_without_double_counting(client):
    _, _, h, _, _, _, _ = scenario(client)
    profit = get(client, h, "profit-loss")["summary"]
    assert profit == dict(
        revenue="40.00",
        cogs="20.00",
        gross_profit="20.00",
        expenses="18.00",
        inventory_adjustment_result="-10.00",
        operating_result="-8.00",
    )
    cash = get(client, h, "cashflow")["summary"]
    assert cash == dict(
        opening="0.00",
        opening_entries="100.00",
        inflow="26.00",
        outflow="12.00",
        transfer_in="20.00",
        transfer_out="20.00",
        closing="114.00",
        net_operating_cash="14.00",
    )
    debts = get(client, h, "debts")
    assert debts["summary"]["receivable"] == "25.00"
    assert debts["summary"]["payable"] == "21.00"
    assert debts["summary"]["overdue_receivable"] == "25.00"
    assert debts["summary"]["overdue_payable"] == "11.00"
    inventory = get(client, h, "inventory")
    assert inventory["summary"]["inventory_value"] == "70.00"
    assert Decimal(inventory["rows"][0]["quantity"]) == 7
    products = get(client, h, "product-profitability")["rows"]
    assert products[0]["gross_profit"] == "20.00" and products[0]["margin_percent"] == "50.00"
    assert get(client, h, "expenses")["summary"]["expenses"] == "18.00"
    sales = get(client, h, "sales")
    assert sum(Decimal(r["revenue"]) for r in sales["rows"]) == Decimal("40")
    assert sales["summary"]["credit_at_sale"] == "30.00"
    month = get(client, h, "sales", group_by="month")
    assert len(month["rows"]) == 1 and month["rows"][0]["revenue"] == "40.00"
    dash = client.get("/api/v1/dashboard", headers=h)
    assert dash.status_code == 200, dash.text
    assert dash.json()["data"]["profit_loss"] == profit


@pytest.mark.parametrize(
    "role", ["DIRECTOR", "ACCOUNTANT", "MANAGER", "VIEWER", "CASHIER", "WAREHOUSE_MANAGER"]
)
def test_report_roles_scope_and_exports_never_expose_hidden_cost(client, role):
    owner, cid, h, b, _, _, _ = scenario(client)
    user, tokens = account(client)
    mid = add_member(client, owner, cid, user, role)
    rh = headers(tokens, cid)
    denied = role in {"CASHIER", "WAREHOUSE_MANAGER"}
    response = client.get("/api/v1/dashboard", headers=rh)
    assert response.status_code == (403 if denied else 200), response.text
    if denied:
        for name in ("profit-loss", "debts", "inventory"):
            assert client.get(f"/api/v1/reports/{name}/export/xlsx", headers=rh).status_code == 403
        return
    if role in {"MANAGER", "VIEWER"}:
        assert (
            "cogs" not in response.text
            and "profit_loss" not in response.text
            and "inventory_value" not in response.text
        )
        for name in ("profit-loss", "product-profitability"):
            assert client.get(f"/api/v1/reports/{name}", headers=rh).status_code == 403
            assert client.get(f"/api/v1/reports/{name}/export/pdf", headers=rh).status_code == 403
        data = get(client, rh, "product-sales")
        assert "cogs" not in str(data) and "gross_profit" not in str(data)
        export = client.get("/api/v1/reports/inventory/export/xlsx", headers=rh)
        assert export.status_code == 200, export.text
        book = load_workbook(BytesIO(export.content))
        assert "Ombor qiymati" not in str(list(book["Tafsilotlar"].values))
    update = client.patch(
        f"/api/v1/memberships/{mid}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [b[1]]},
    )
    assert update.status_code == 200, update.text
    assert get(client, rh, "sales")["summary"]["revenue"] == "0.00"
    assert get(client, rh, "debts")["summary"]["receivable"] == "0.00"
    assert get(client, rh, "cashflow")["summary"]["closing"] == "20.00"
    assert get(client, rh, "inventory")["rows"] == []
    assert (
        client.get("/api/v1/reports/sales", headers=rh, params={"branch_id": b[0]}).status_code
        == 404
    )
    assert (
        client.patch(
            f"/api/v1/memberships/{mid}/scope",
            headers=h,
            json={"scope_mode": "ASSIGNED", "branch_ids": []},
        ).status_code
        == 200
    )
    assert get(client, rh, "cashflow")["summary"]["closing"] == "0.00"


def test_historical_balance_uses_payments_and_reversals_only_before_cutoff(client):
    _, cid, h, b, w, p, a, customer, _, _ = finance(client)
    sale = post(
        client, "/sales", h, sale_body(w[0], p[0], a[0]) | {"payments": [], "customer_id": customer}
    ).json()["data"]
    payment = post(client, f"/debts/{sale['debt_id']}/payments", h, payment_body(a[0], 5)).json()[
        "data"
    ]
    post(client, f"/debt-payments/{payment['id']}/reversals", h, {"reason": "Bugun qaytarildi"})
    today = datetime.now(ZoneInfo("Asia/Tashkent")).date()
    old = datetime.combine(
        today - timedelta(days=2), datetime.min.time(), ZoneInfo("Asia/Tashkent")
    ).astimezone(UTC)
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        for table in ("sales", "debts", "inventory_transactions", "financial_accounts"):
            db.execute(f"UPDATE {table} SET created_at=%s WHERE company_id=%s", (old, cid))
        db.execute("UPDATE debt_payments SET created_at=%s WHERE id=%s", (old, payment["id"]))
        db.execute(
            "UPDATE money_transactions SET created_at=%s WHERE company_id=%s "
            "AND kind<>'DEBT_PAYMENT_REVERSAL'",
            (old, cid),
        )
    params = dict(date_from=str(today - timedelta(days=3)), date_to=str(today - timedelta(days=1)))
    assert get(client, h, "debts", **params)["summary"]["receivable"] == "15.00"
    assert get(client, h, "debts")["summary"]["receivable"] == "20.00"
    assert get(client, h, "cashflow", **params)["summary"]["closing"] == "105.00"
    assert get(client, h, "cashflow")["summary"]["closing"] == "100.00"
    assert get(client, h, "sales", **params)["summary"]["revenue"] == "20.00"
    assert get(client, h, "inventory", **params)["summary"]["inventory_value"] == "90.00"
    assert (
        get(client, h, "cashflow", date_from=str(today), date_to=str(today))["summary"]["opening"]
        == "105.00"
    )


def test_pagination_totals_exports_filters_and_cross_tenant(client):
    _, _, h, b, _, _, _ = scenario(client)
    first = get(client, h, "debts", limit=1)
    second = get(client, h, "debts", limit=1, after=first["next_cursor"])
    assert (
        first["summary"] == second["summary"] and first["rows"][0]["id"] != second["rows"][0]["id"]
    )
    for name in (
        "sales",
        "expenses",
        "profit-loss",
        "cashflow",
        "debts",
        "inventory",
        "product-sales",
        "product-profitability",
    ):
        report = get(client, h, name, branch_id=b[0])
        assert report["branch_id"] == b[0]
    for fmt in ("xlsx", "pdf"):
        response = client.get("/api/v1/reports/debts/export/" + fmt, headers=h)
        assert response.status_code == 200, response.text
        assert response.headers["cache-control"] == "no-store"
        assert response.content.startswith(b"PK" if fmt == "xlsx" else b"%PDF-")
    for params in (
        {"date_from": "2030-01-01"},
        {"limit": 101},
        {"group_by": "evil"},
        {"unknown": "x"},
    ):
        assert client.get("/api/v1/reports/sales", headers=h, params=params).status_code == 422
    assert (
        client.get(
            "/api/v1/reports/debts/export/xlsx", headers=h, params={"after": str(uuid4())}
        ).status_code
        == 422
    )
    _, _, other, _, _, _, _, _, _, _ = finance(client)
    assert get(client, other, "sales")["summary"]["revenue"] == "0.00"
    assert (
        client.get("/api/v1/reports/debts", headers=other, params={"branch_id": b[0]}).status_code
        == 404
    )
    assert client.get("/api/v1/reports/sales").status_code == 401
