import os
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from tests.integration.test_auth_tenants import account, add_member, headers
from tests.integration.test_expenses_debts import counts, expense_body, finance
from tests.integration.test_inventory import create
from tests.integration.test_reports import scenario
from tests.integration.test_sales_cash import cash_balance, post, sale_body
from tests.integration.test_sales_cash import client as client
from tests.integration.test_sales_cash import real_settings as real_settings

pytestmark = pytest.mark.integration


def chat(client, h, message, **kwargs):
    body = {"message": message, "client_message_id": str(uuid4()), **kwargs}
    response = client.post("/api/v1/ai/chat", headers=h, json=body)
    assert response.status_code == 200, response.text
    return response.json()["data"], body


def proposal(client, h, branch, party):
    body = dict(
        client_action_id=str(uuid4()),
        command=dict(
            kind="DEBT_OPENING",
            payload=dict(
                branch_id=branch,
                party_id=party,
                type="RECEIVABLE",
                amount="200",
                reason="Imported balance",
            ),
        ),
    )
    response = client.post("/api/v1/ai/actions", headers=h, json=body)
    assert response.status_code == 201, response.text
    return response.json()["data"], body


def confirm(client, h, draft):
    return client.post(
        f"/api/v1/ai/actions/{draft['id']}/confirm",
        headers=h,
        json=dict(confirmed=True, payload_hash=draft["payload_hash"]),
    )


def admin(sql, params):
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        db.execute(sql, params)


def test_chat_reports_are_exact_retries_private_and_history_available(client):
    owner, cid, h, b, _, _, _ = scenario(client)
    turn, body = chat(client, h, "Bugungi savdo qancha?")
    assert turn["answer"]["type"] == "ACTUAL"
    assert turn["answer"]["data"]["summary"]["revenue"] == "40.00"
    assert turn["provider"] == "rules"
    retry = client.post("/api/v1/ai/chat", headers=h, json=body).json()
    assert retry["meta"]["replayed"] and retry["data"] == turn
    conflict = client.post("/api/v1/ai/chat", headers=h, json={**body, "message": "different"})
    assert conflict.status_code == 409
    history = client.get(f"/api/v1/ai/conversations/{turn['conversation_id']}", headers=h)
    assert history.status_code == 200 and history.json()["data"] == [turn]
    listed = client.get("/api/v1/ai/conversations", headers=h).json()["data"]
    assert len(listed) == 1
    user, pair = account(client)
    add_member(client, owner, cid, user, "ACCOUNTANT")
    foreign_h = headers(pair, cid)
    assert (
        client.get(
            f"/api/v1/ai/conversations/{turn['conversation_id']}", headers=foreign_h
        ).status_code
        == 404
    )
    assert client.get("/api/v1/ai/conversations", headers=foreign_h).json()["data"] == []
    for message, expected in [
        ("Foyda", "profit-loss"),
        ("Xarajat", "expenses"),
        ("Pul oqimi", "cashflow"),
        ("Qarzlar", "debts"),
        ("Ombor", "inventory"),
    ]:
        result, _ = chat(
            client, h, message, conversation_id=turn["conversation_id"], branch_id=b[0]
        )
        assert result["answer"]["data"]["report"] == expected
    result, _ = chat(client, h, "Eng ko‘p sotilgan mahsulot")
    assert result["answer"]["data"]["rows"][0]["revenue"] == "40.00"
    result, _ = chat(client, h, "O‘tgan oy bilan solishtir")
    assert result["answer"]["data"]["rows"][1]["previous"] == "0.00"
    result, _ = chat(client, h, "Qaysi mahsulot tugaydi?")
    assert result["answer"]["type"] == "FORECAST"
    assert result["answer"]["data"]["status"] == "INSUFFICIENT_HISTORY"
    result, _ = chat(client, h, "SELECT secret FROM users")
    assert result["answer"]["type"] == "HELP"


def test_proposal_does_not_post_until_confirmed_and_parallel_confirm_posts_once(client):
    _, cid, h, b, _, _, _, customer, _, _ = finance(client)
    before = counts(cid)[:-1]
    draft, body = proposal(client, h, b[0], customer)
    assert draft["status"] == "PENDING" and draft["result"] is None
    assert counts(cid)[:-1] == before
    replay = client.post("/api/v1/ai/actions", headers=h, json=body).json()
    assert replay["meta"]["replayed"] and replay["data"] == draft
    body["command"]["payload"]["amount"] = "201"
    assert client.post("/api/v1/ai/actions", headers=h, json=body).status_code == 409
    assert (
        client.post(
            f"/api/v1/ai/actions/{draft['id']}/confirm",
            headers=h,
            json={"confirmed": True, "payload_hash": "a" * 64},
        ).status_code
        == 409
    )
    assert counts(cid)[:-1] == before
    with ThreadPoolExecutor(max_workers=2) as pool:
        responses = list(pool.map(lambda _: confirm(client, h, draft), range(2)))
    assert [r.status_code for r in responses] == [200, 200], [r.text for r in responses]
    assert sorted(r.json()["meta"]["replayed"] for r in responses) == [False, True]
    assert responses[0].json()["data"] == responses[1].json()["data"]
    after = counts(cid)
    assert after[1] == before[1] + 1 and after[4] == before[4] + 1
    assert client.post(f"/api/v1/ai/actions/{draft['id']}/cancel", headers=h).status_code == 409


def test_expense_preview_stale_cash_and_confirmation(client):
    _, _, h, b, _, _, a, _, category, _ = finance(client)
    body = {
        "client_action_id": str(uuid4()),
        "command": {"kind": "EXPENSE", "payload": expense_body(b[0], category, a[0])},
    }
    response = client.post("/api/v1/ai/actions", headers=h, json=body)
    assert response.status_code == 201, response.text
    draft = response.json()["data"]
    assert cash_balance(client, h, a[0]) == 100
    post(client, "/expenses", h, expense_body(b[0], category, a[0], "1"))
    failed = confirm(client, h, draft)
    assert failed.status_code == 409 and failed.json()["error"]["code"] == "AI_ACTION_STALE"
    body["client_action_id"] = str(uuid4())
    draft = client.post("/api/v1/ai/actions", headers=h, json=body).json()["data"]
    done = confirm(client, h, draft)
    assert done.status_code == 200, done.text
    assert cash_balance(client, h, a[0]) == 69
    assert confirm(client, h, draft).json()["meta"]["replayed"]
    assert cash_balance(client, h, a[0]) == 69


def test_expired_cancelled_and_changed_party_proposals_are_rejected(client):
    _, _, h, b, _, _, _, customer, _, _ = finance(client)
    draft, _ = proposal(client, h, b[0], customer)
    admin(
        "UPDATE ai_action_proposals SET expires_at=now()-interval '1 second' WHERE id=%s",
        (draft["id"],),
    )
    assert confirm(client, h, draft).status_code == 409
    draft, _ = proposal(client, h, b[0], customer)
    for _ in range(2):
        assert (
            client.post(f"/api/v1/ai/actions/{draft['id']}/cancel", headers=h).json()["data"][
                "status"
            ]
            == "CANCELLED"
        )
    assert confirm(client, h, draft).status_code == 409
    draft, _ = proposal(client, h, b[0], customer)
    admin("UPDATE parties SET version=version+1 WHERE id=%s", (customer,))
    assert confirm(client, h, draft).json()["error"]["code"] == "AI_ACTION_STALE"


def test_changed_scope_redacts_private_history_and_blocks_old_proposals(client):
    owner, cid, h, b, _, _, _, customer, _, _ = finance(client)
    user, pair = account(client)
    mid = add_member(client, owner, cid, user, "ACCOUNTANT")
    mh = headers(pair, cid)
    turn, body = chat(client, mh, "Foyda")
    draft, _ = proposal(client, mh, b[0], customer)
    assert client.get(f"/api/v1/ai/actions/{draft['id']}", headers=h).status_code == 404
    assert confirm(client, h, draft).status_code == 404
    changed = client.patch(
        f"/api/v1/memberships/{mid}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [b[1]]},
    )
    assert changed.status_code == 200, changed.text
    history = client.get(f"/api/v1/ai/conversations/{turn['conversation_id']}", headers=mh).json()[
        "data"
    ]
    assert history[0]["answer"]["type"] == "REDACTED" and history[0]["question"] is None
    retry = client.post("/api/v1/ai/chat", headers=mh, json=body)
    assert retry.json()["data"]["answer"]["type"] == "REDACTED"
    assert confirm(client, mh, draft).json()["error"]["code"] == "AI_SCOPE_CHANGED"


def test_roles_and_cross_tenant_ids_fail_closed(client):
    owner, cid, h, b, _, _, _, customer, _, _ = finance(client)
    draft, _ = proposal(client, h, b[0], customer)
    _, _, other_h, other_b, *_ = finance(client)
    assert confirm(client, other_h, draft).status_code == 404
    assert (
        client.post(
            "/api/v1/ai/chat",
            headers=h,
            json={"message": "Savdo", "client_message_id": str(uuid4()), "branch_id": other_b[0]},
        ).status_code
        == 404
    )
    for role in ("VIEWER", "MANAGER", "CASHIER", "WAREHOUSE_MANAGER"):
        user, pair = account(client)
        add_member(client, owner, cid, user, role)
        mh = headers(pair, cid)
        result = client.post(
            "/api/v1/ai/chat",
            headers=mh,
            json={"message": "Foyda", "client_message_id": str(uuid4())},
        )
        assert result.status_code == 403
        assert confirm(client, mh, draft).status_code == 403
        if role in ("VIEWER", "MANAGER"):
            turn, _ = chat(client, mh, "Savdo")
            assert "cogs" not in str(turn) and "gross_profit" not in str(turn)


def test_natural_debt_command_requires_unambiguous_party_branch_and_confirmation(client):
    _, cid, h, b, _, _, _, _, _, _ = finance(client)
    create(client, "/customers", h, {"name": "Ali"})
    turn, _ = chat(client, h, "Ali akaga 2 million qarz yoz")
    assert turn["answer"]["type"] == "CLARIFICATION"
    before = counts(cid)[:-1]
    turn, body = chat(client, h, "Ali akaga 2 million qarz yoz", branch_id=b[0])
    assert turn["answer"]["type"] == "ACTION_PROPOSAL"
    draft = turn["answer"]["action"]
    assert draft["payload"]["amount"] == "2000000"
    assert counts(cid)[:-1] == before
    retry = client.post("/api/v1/ai/chat", headers=h, json=body).json()
    assert retry["meta"]["replayed"]
    assert retry["data"]["answer"]["action"]["id"] == draft["id"]
    assert confirm(client, h, draft).status_code == 200
    turn, _ = chat(client, h, "Unknown 2 qarz yoz", branch_id=b[0])
    assert turn["answer"]["type"] == "CLARIFICATION"


def test_confirmation_audit_failure_rolls_back_financial_and_action_state(
    client, real_settings, monkeypatch
):
    _, cid, h, b, _, _, _, customer, _, _ = finance(client)
    draft, _ = proposal(client, h, b[0], customer)
    before = counts(cid)
    from app.modules.ai import actions

    def fail(*args, **kwargs):
        raise RuntimeError("synthetic audit failure")

    monkeypatch.setattr(actions, "audit", fail)
    with TestClient(create_app(real_settings), raise_server_exceptions=False) as isolated:
        assert confirm(isolated, h, draft).status_code == 500
    assert counts(cid) == before
    assert (
        client.get(f"/api/v1/ai/actions/{draft['id']}", headers=h).json()["data"]["status"]
        == "PENDING"
    )


def test_private_rls_and_immutable_payload_database_grants(client):
    owner, cid, h, b, _, _, _, customer, _, _ = finance(client)
    draft, _ = proposal(client, h, b[0], customer)
    uid = client.get("/api/v1/auth/me", headers=headers(owner)).json()["data"]["id"]
    chat(client, h, "Savdo")
    with psycopg.connect(
        os.environ["TEST_APP_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://"),
        autocommit=True,
    ) as db:
        for user in (str(uuid4()), uid):
            db.execute(
                "SELECT set_config('app.company_id', %s, false), "
                "set_config('app.user_id', %s, false)",
                (cid, user),
            )
            for table in ("ai_conversations", "ai_messages", "ai_action_proposals"):
                count = db.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
                assert count == (1 if user == uid else 0)
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            db.execute("UPDATE ai_action_proposals SET payload='{}' WHERE id=%s", (draft["id"],))
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            db.execute("DELETE FROM ai_messages")


def test_ai_rate_limit_is_per_user_company_and_replay_does_not_consume_quota(client, real_settings):
    _, _, h, *_ = finance(client)
    settings = real_settings.model_copy(update={"ai_requests_per_minute": 1})
    with TestClient(create_app(settings)) as limited:
        _, body = chat(limited, h, "Savdo")
        assert limited.post("/api/v1/ai/chat", headers=h, json=body).status_code == 200
        body["client_message_id"] = str(uuid4())
        assert limited.post("/api/v1/ai/chat", headers=h, json=body).status_code == 429


def test_forecast_uses_complete_days_consistent_units_and_current_scoped_stock(client):
    _, _, h, b, w, p, a, *_ = finance(client)
    for day in range(1, 15):
        sale = post(client, "/sales", h, sale_body(w[0], p[0], a[0], "0.625")).json()["data"]
        admin(
            "UPDATE sales SET created_at=now()-(%s * interval '1 day') WHERE id=%s",
            (day, sale["id"]),
        )
    turn, _ = chat(client, h, "Ombor prognoz", branch_id=b[0])
    result = turn["answer"]["data"]
    assert result["status"] == "ESTIMATE" and result["eligible_products"] == 1
    assert result["rows"][0]["average_daily"] == "0.312500"
    assert result["rows"][0]["days_remaining"] == "4.0"
    assert result["rows"][0]["active_sale_days"] == 14
    turn, _ = chat(client, h, "Ombor prognoz", branch_id=b[1])
    assert turn["answer"]["data"]["status"] == "INSUFFICIENT_HISTORY"
    admin("UPDATE sale_items SET unit='kg' WHERE sale_id=%s", (sale["id"],))
    turn, _ = chat(client, h, "Ombor prognoz", branch_id=b[0])
    assert turn["answer"]["data"]["status"] == "INSUFFICIENT_HISTORY"
