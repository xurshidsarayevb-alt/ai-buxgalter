"""Live Uvicorn + PostgreSQL/Redis smoke flow, restricted to isolated test services."""

import io
import os
import secrets
import socket
import subprocess
import sys
import time
import tomllib
from contextlib import contextmanager
from pathlib import Path
from uuid import uuid4

import httpx
from PIL import Image, ImageDraw, ImageFont

from scripts.test_environment import TestEnvironment, validate_test_environment

BACKEND = Path(__file__).resolve().parents[1]


class SmokeError(RuntimeError):
    pass


def require(condition, message):
    if not condition:
        raise SmokeError(message)


@contextmanager
def live_server(targets: TestEnvironment):
    require(os.name == "posix", "Live smoke runs in the Linux test container")
    # Keep the allocated port open until the child inherits it, avoiding a port-selection race.
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(128)
        port = listener.getsockname()[1]
        child_env = {
            key: value
            for key, value in os.environ.items()
            if key in {"PATH", "LANG", "LC_ALL", "LD_LIBRARY_PATH", "VIRTUAL_ENV"}
        }
        child_env.update(
            APP_ENV="test",
            DATABASE_URL=targets.app_url,
            REDIS_URL=targets.redis_url,
            JWT_SIGNING_KEY=secrets.token_urlsafe(48),
            ALLOWED_HOSTS='["127.0.0.1"]',
            CORS_ORIGINS="[]",
            DOCS_ENABLED="true",
            LOG_LEVEL="ERROR",
        )
        process = subprocess.Popen(
            [
                sys.executable,
                "-m",
                "uvicorn",
                "app.main:create_app",
                "--factory",
                "--fd",
                str(listener.fileno()),
                "--no-access-log",
                "--log-level",
                "error",
            ],
            cwd=BACKEND,
            env=child_env,
            pass_fds=(listener.fileno(),),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            with httpx.Client(
                base_url=f"http://127.0.0.1:{port}", timeout=2, trust_env=False
            ) as client:
                deadline = time.monotonic() + 20
                while time.monotonic() < deadline:
                    require(process.poll() is None, "Uvicorn exited before readiness")
                    try:
                        if client.get("/api/v1/health/ready").status_code == 200:
                            break
                    except httpx.TransportError:
                        pass
                    time.sleep(0.1)
                else:
                    raise SmokeError("Uvicorn did not become ready within 20 seconds")
                client.timeout = httpx.Timeout(10)
                yield client
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)


def run_smoke():
    targets = validate_test_environment(os.environ, required=True)
    require(targets is not None, "Isolated test services are required")
    version = tomllib.loads((BACKEND / "pyproject.toml").read_text())["project"]["version"]
    requests = 0
    with live_server(targets) as client:

        def call(method, path, *, body=None, headers=None, status=200, content=None):
            nonlocal requests
            response = client.request(
                method, "/api/v1" + path, json=body, headers=headers, content=content
            )
            requests += 1
            require(
                response.status_code == status,
                f"{method} {path}: HTTP {response.status_code}, expected {status}",
            )
            envelope = response.json()
            require(
                response.headers.get("x-request-id") == envelope["meta"]["request_id"],
                "Request ID mismatch",
            )
            return envelope

        require(call("GET", "/health/live")["data"]["status"] == "alive", "Liveness failed")
        schema = client.get("/openapi.json")
        require(
            schema.status_code == 200 and schema.json()["info"]["version"] == version,
            "OpenAPI version mismatch",
        )
        email, password = f"smoke-{uuid4().hex}@example.com", secrets.token_urlsafe(32)
        call(
            "POST",
            "/auth/register",
            body={"name": "Smoke owner", "email": email, "password": password},
            status=201,
        )
        token = call("POST", "/auth/login", body={"identifier": email, "password": password})[
            "data"
        ]["access_token"]
        headers = {"Authorization": "Bearer " + token}

        def create(path, body, *, key=None):
            h = {**headers, "Idempotency-Key": key or uuid4().hex}
            return call("POST", path, body=body, headers=h, status=201)

        company = create("/companies", {"name": "HTTP smoke"})["data"]
        headers["X-Company-ID"] = company["id"]
        branch = create("/branches", {"name": "Smoke filial"})["data"]["id"]
        warehouse = create("/warehouses", {"name": "Smoke ombor", "branch_id": branch})["data"][
            "id"
        ]
        product = create(
            "/products",
            {"name": "Smoke product", "sku": "SMOKE", "sale_price": "20", "purchase_price": "10"},
        )["data"]["id"]
        customer = create("/customers", {"name": "Smoke customer"})["data"]["id"]
        accounts = [
            create("/financial-accounts", {"name": kind, "type": kind, "branch_id": branch})[
                "data"
            ]["id"]
            for kind in ("CASH", "BANK")
        ]
        create(
            "/inventory/receipts",
            {
                "warehouse_id": warehouse,
                "reason": "Smoke receipt",
                "items": [{"product_id": product, "quantity": "10", "unit_cost": "10"}],
            },
        )
        body = {
            "warehouse_id": warehouse,
            "customer_id": customer,
            "items": [{"product_id": product, "quantity": "2", "discount_amount": "2"}],
            "discount_amount": "3",
            "payments": [
                {"account_id": accounts[0], "amount": "10"},
                {"account_id": accounts[1], "amount": "15"},
            ],
        }
        key = uuid4().hex
        sale = create("/sales", body, key=key)["data"]
        expected = {
            "total_amount": "35.00",
            "paid_amount": "25.00",
            "debt_amount": "10.00",
            "cogs_amount": "20.00",
            "payment_status": "PARTIAL",
        }
        require(
            all(sale[field] == value for field, value in expected.items()),
            "Sale accounting totals mismatch",
        )
        replay = create("/sales", body, key=key)
        require(
            replay["meta"]["replayed"] and replay["data"] == sale,
            "Sale retry did not preserve the original result",
        )
        debt = call("GET", "/debts/" + sale["debt_id"], headers=headers)["data"]
        require(debt["remaining_amount"] == "10.00", "Debt balance mismatch")

        def balances():
            cash = [
                call("GET", "/financial-accounts/" + aid, headers=headers)["data"][
                    "current_balance"
                ]
                for aid in accounts
            ]
            rows = call("GET", "/inventory/stocks?warehouse_id=" + warehouse, headers=headers)[
                "data"
            ]
            stock = next(row for row in rows if row["product_id"] == product)
            return cash, stock["quantity"], stock["inventory_value"]

        require(
            balances() == (["10.00", "15.00"], "8.000000", "80.00"),
            "Initial ledger projections mismatch",
        )
        transfer_key = uuid4().hex
        transfer_body = {
            "from_account_id": accounts[0],
            "to_account_id": accounts[1],
            "amount": "5",
            "reason": "Smoke transfer",
        }
        transfer = create("/account-transfers", transfer_body, key=transfer_key)["data"]
        retry = create("/account-transfers", transfer_body, key=transfer_key)
        require(retry["meta"]["replayed"] and retry["data"] == transfer, "Transfer retry mismatch")
        expected_balances = (["5.00", "20.00"], "8.000000", "80.00")
        require(balances() == expected_balances, "Transfer duplicated or changed stock")
        invalid = {**body, "items": [{"product_id": product, "quantity": "999"}]}
        failed = call(
            "POST",
            "/sales",
            body=invalid,
            headers={**headers, "Idempotency-Key": uuid4().hex},
            status=409,
        )
        require(failed["error"]["code"] == "INSUFFICIENT_STOCK", "Unexpected stock failure")
        require(balances() == expected_balances, "Failed sale changed balances")
        debt_payment_key = uuid4().hex
        debt_payment_body = {"account_id": accounts[0], "amount": "6", "reason": "Smoke debt"}
        payment_path = "/debts/" + sale["debt_id"] + "/payments"
        payment = create(payment_path, debt_payment_body, key=debt_payment_key)["data"]
        retry = create(payment_path, debt_payment_body, key=debt_payment_key)
        require(retry["meta"]["replayed"] and retry["data"] == payment, "Debt retry mismatch")
        current_debt = call("GET", "/debts/" + sale["debt_id"], headers=headers)["data"]
        require(current_debt["remaining_amount"] == "4.00", "Partial debt payment mismatch")
        category = create("/expense-categories", {"name": "Smoke expense"})["data"]["id"]
        supplier = create("/suppliers", {"name": "Smoke supplier"})["data"]["id"]
        expense = create(
            "/expenses",
            {
                "branch_id": branch,
                "category_id": category,
                "amount": "8",
                "paid_amount": "3",
                "payment_account_id": accounts[0],
                "supplier_id": supplier,
                "description": "Smoke",
            },
        )["data"]
        payable_payment = create(
            "/debts/" + expense["debt_id"] + "/payments",
            {
                "account_id": accounts[1],
                "amount": "2",
                "reason": "Smoke payable",
            },
        )["data"]
        create(
            "/debt-payments/" + payable_payment["id"] + "/reversals", {"reason": "Smoke correction"}
        )
        payable = call("GET", "/debts/" + expense["debt_id"], headers=headers)["data"]
        require(payable["remaining_amount"] == "5.00", "Payable reversal mismatch")
        require(
            balances() == (["8.00", "20.00"], "8.000000", "80.00"), "Expense/debt ledger mismatch"
        )
        dashboard = call("GET", "/dashboard", headers=headers)["data"]
        require(dashboard["sales"]["revenue"] == "35.00", "Report revenue mismatch")
        require(dashboard["profit_loss"]["operating_result"] == "7.00", "Report profit mismatch")
        require(dashboard["cashflow"]["closing"] == "28.00", "Report cash mismatch")
        require(dashboard["debts"]["receivable"] == "4.00", "Report receivable mismatch")
        require(dashboard["debts"]["payable"] == "5.00", "Report payable mismatch")
        require(dashboard["inventory"]["inventory_value"] == "80.00", "Report stock mismatch")
        turn = call(
            "POST",
            "/ai/chat",
            headers=headers,
            body={
                "message": "Bugungi savdo qancha?",
                "client_message_id": str(uuid4()),
            },
        )["data"]
        require(turn["answer"]["data"]["summary"]["revenue"] == "35.00", "AI report mismatch")
        proposal = create(
            "/ai/actions",
            {
                "client_action_id": str(uuid4()),
                "command": {
                    "kind": "DEBT_OPENING",
                    "payload": {
                        "branch_id": branch,
                        "party_id": customer,
                        "type": "RECEIVABLE",
                        "amount": "12",
                        "reason": "Smoke AI confirmation",
                    },
                },
            },
        )["data"]
        require(
            proposal["status"] == "PENDING" and proposal["result"] is None,
            "AI proposed a posting prematurely",
        )
        action_path = "/ai/actions/" + proposal["id"] + "/confirm"
        confirmation = {"confirmed": True, "payload_hash": proposal["payload_hash"]}
        executed = call("POST", action_path, headers=headers, body=confirmation)
        retry = call("POST", action_path, headers=headers, body=confirmation)
        require(
            executed["data"] == retry["data"] and retry["meta"]["replayed"], "AI confirm duplicated"
        )
        picture = Image.new("RGB", (1200, 450), "white")
        draw = ImageDraw.Draw(picture)
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 64)
        draw.text((50, 40), "SMOKE STORE", font=font, fill="black")
        draw.text((50, 160), "TOTAL 2.00", font=font, fill="black")
        buffer = io.BytesIO()
        picture.save(buffer, format="PNG")
        document = call(
            "POST",
            "/documents?branch_id=" + branch + "&client_upload_id=" + str(uuid4()),
            headers={**headers, "Content-Type": "image/png"},
            content=buffer.getvalue(),
            status=201,
        )["data"]
        require(
            document["extraction"]["fields"]["total_amount"]["value"] == "2.00",
            "Live OCR total mismatch",
        )
        reviewed = call(
            "POST",
            "/documents/" + document["id"] + "/review",
            headers=headers,
            body={
                "version": document["version"],
                "client_action_id": str(uuid4()),
                "expense": {
                    "branch_id": branch,
                    "category_id": category,
                    "amount": "2",
                    "paid_amount": "2",
                    "payment_account_id": accounts[0],
                    "description": "Reviewed OCR smoke",
                },
            },
        )["data"]["action"]
        require(balances()[0][0] == "8.00", "OCR review posted without confirmation")
        call(
            "POST",
            "/ai/actions/" + reviewed["id"] + "/confirm",
            headers=headers,
            body={"confirmed": True, "payload_hash": reviewed["payload_hash"]},
        )
        require(balances()[0][0] == "6.00", "OCR confirmation cash mismatch")
        final_document = call("GET", "/documents/" + document["id"], headers=headers)["data"]
        require(final_document["status"] == "EXECUTED", "OCR posting link mismatch")
    return {
        "status": "passed",
        "version": version,
        "api_requests": requests,
        "checks": [
            "live readiness",
            "OpenAPI",
            "register/login",
            "receipt",
            "split sale",
            "debt",
            "sale retry",
            "transfer retry",
            "stock failure rollback",
            "partial debt payment and retry",
            "expense and payable",
            "debt payment reversal",
            "dashboard accrual/cash/debt/inventory reconciliation",
            "AI report, explicit confirmation and retry",
            "real Tesseract image upload, review and confirmed expense",
        ],
    }


if __name__ == "__main__":
    import json

    print(json.dumps(run_smoke(), indent=2))
