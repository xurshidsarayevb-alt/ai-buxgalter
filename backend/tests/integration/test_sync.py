import os
from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from app.modules.sync.schemas import payload_digest
from tests.integration.test_auth_tenants import (
    PASSWORD,
    account,
    add_member,
    headers,
    real_settings,  # noqa: F401
)
from tests.integration.test_inventory import balance
from tests.integration.test_sales_cash import counts, post, sale_body, setup  # noqa: F401

pytestmark = pytest.mark.integration


@pytest.fixture
def client(real_settings):  # noqa: F811
    with TestClient(create_app(real_settings)) as client:
        yield client


def device(client, h):
    response = client.post(
        "/api/v1/devices",
        headers=h,
        json={"id": str(uuid4()), "name": "Test phone", "platform": "test"},
    )
    assert response.status_code == 201, response.text
    return response.json()["data"]["id"]


def command(client, h, device_id, payload, kind="SALE", **overrides):
    actor = client.get("/api/v1/auth/me", headers=h).json()["data"]["id"]
    return {
        "client_operation_id": str(uuid4()),
        "company_id": h["X-Company-ID"],
        "actor_id": actor,
        "device_id": device_id,
        "schema_version": 1,
        "kind": kind,
        "payload": payload,
        "payload_hash": payload_digest(payload),
        "client_created_at": "2026-01-01T00:00:00Z",
        "depends_on": [],
        **overrides,
    }


def push(client, h, device_id, commands, status=200):
    response = client.post(
        "/api/v1/sync/push", headers=h, json={"device_id": device_id, "commands": commands}
    )
    assert response.status_code == status, response.text
    return response.json()["data"]["results"] if status == 200 else response.json()


def sale(w, p, a, quantity="1"):
    payload = sale_body(w[0], p[0], a[0], quantity)
    payload["items"][0]["expected_product_version"] = 1
    return payload


def pull(client, h, device_id, cursor=None, status=200):
    params = {"device_id": device_id, "limit": 1}
    if cursor:
        params["cursor"] = cursor
    response = client.get("/api/v1/sync/pull", headers=h, params=params)
    assert response.status_code == status, response.text
    return response.json()["data"] if status == 200 else response.json()["error"]


def snapshot(client, h, device_id, cursor=None):
    data, seen = {}, []
    for _ in range(100):
        page = pull(client, h, device_id, cursor)
        seen.append(page["sequence"])
        data.setdefault(page["resource"], []).extend(page["records"])
        if page["complete"]:
            assert len(set(seen)) == 1
            return data, page["checkpoint"]
        cursor = page["next_cursor"]
    pytest.fail("Snapshot failed to terminate")


def counter(cid):
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        return db.execute(
            "SELECT last_sequence FROM sync_counters WHERE company_id=%s", (cid,)
        ).fetchone()[0]


def test_commit_timeout_replay_partial_batch_and_changed_payload(client):
    _, cid, h, _, w, p, a, _ = setup(client)
    d = device(client, h)
    good = command(client, h, d, sale(w, p, a))
    bad = command(client, h, d, sale(w, p, a, "100"))
    first = push(client, h, d, [good, bad])
    assert [r["status"] for r in first] == ["APPLIED", "CONFLICT"]
    before, seq = counts(cid), counter(cid)
    replay = push(client, h, d, [good, bad])
    assert all(r["replayed"] for r in replay)
    assert replay[0]["receipt"] == first[0]["receipt"]
    assert set(replay[0]["receipt"]) == {"id", "operation_id", "kind"}
    assert counts(cid) == before and counter(cid) == seq
    changed = deepcopy(good)
    changed["payload"]["items"][0]["quantity"] = "2"
    changed["payload_hash"] = payload_digest(changed["payload"])
    assert push(client, h, d, [changed])[0]["error_code"] == "IDEMPOTENCY_CONFLICT"
    assert balance(client, h, w[0], p[0])["quantity"] == "9.000000"


def test_two_devices_compete_for_last_stock_exactly_once(client):
    _, _, h, _, w, p, a, _ = setup(client)
    d1, d2 = device(client, h), device(client, h)
    commands = [(d, command(client, h, d, sale(w, p, a, "10"))) for d in (d1, d2)]
    with ThreadPoolExecutor(2) as pool:
        results = list(pool.map(lambda item: push(client, h, item[0], [item[1]])[0], commands))
    assert sorted(r["status"] for r in results) == ["APPLIED", "CONFLICT"]
    assert balance(client, h, w[0], p[0])["quantity"] == "0.000000"


def test_snapshot_fence_scope_and_no_duplicate_rows(client):
    _, _, h, _, w, p, a, _ = setup(client, product_count=3)
    d = device(client, h)
    first = pull(client, h, d)
    push(client, h, d, [command(client, h, d, sale(w, p, a))])
    assert pull(client, h, d, first["next_cursor"], 409)["code"] == "RESYNC_REQUIRED"
    data, checkpoint = snapshot(client, h, d)
    assert len(data["products"]) == 3
    for records in data.values():
        assert len({r["id"] for r in records}) == len(records)
    assert pull(client, h, d, checkpoint)["mode"] == "UNCHANGED"
    post(client, "/sales", h, sale(w, p, a))
    assert pull(client, h, d, checkpoint)["reset"] is True
    tampered = checkpoint[:-12] + "AAAAAAAAAAAA"
    assert pull(client, h, d, tampered, 409)["code"] == "RESYNC_REQUIRED"


def test_permissions_tenant_binding_hash_schema_and_dependency(client):
    owner, cid, h, _, w, p, a, _ = setup(client)
    d = device(client, h)
    pending = command(client, h, d, sale(w, p, a))
    blocked = command(client, h, d, sale(w, p, a), depends_on=[pending["client_operation_id"]])
    assert push(client, h, d, [blocked])[0]["status"] == "BLOCKED"
    assert [r["status"] for r in push(client, h, d, [pending, blocked])] == ["APPLIED", "APPLIED"]
    before = counts(cid)
    broken = command(client, h, d, sale(w, p, a), payload_hash="0" * 64)
    assert push(client, h, d, [broken])[0]["error_code"] == "SYNC_HASH_MISMATCH"
    assert counts(cid) == before
    wrong_tenant = command(client, h, d, sale(w, p, a), company_id=str(uuid4()))
    assert push(client, h, d, [wrong_tenant])[0]["error_code"] == "SYNC_IDENTITY_MISMATCH"
    future = command(client, h, d, {}, schema_version=2)
    assert push(client, h, d, [future])[0]["error_code"] == "SYNC_SCHEMA_UNSUPPORTED"
    user, pair = account(client)
    add_member(client, owner, cid, user, "VIEWER")
    vh = headers(pair, cid)
    vd = device(client, vh)
    rejected = push(client, vh, vd, [command(client, vh, vd, sale(w, p, a))])[0]
    assert rejected["status"] == "REJECTED" and rejected["error_code"] == "FORBIDDEN"
    collision = command(
        client, vh, vd, sale(w, p, a), client_operation_id=pending["client_operation_id"]
    )
    assert push(client, vh, vd, [collision])[0]["error_code"] == "IDEMPOTENCY_CONFLICT"
    assert push(client, vh, d, [pending], 409)["error"]["code"] == "DEVICE_UNKNOWN"
    assert d not in [r["id"] for r in client.get("/api/v1/devices", headers=vh).json()["data"]]


def test_role_change_purges_cache_and_private_fields(client):
    owner, cid, h, _, w, p, a, _ = setup(client)
    user, pair = account(client)
    member = add_member(client, owner, cid, user, "ACCOUNTANT")
    ah = headers(pair, cid)
    d = device(client, ah)
    _, checkpoint = snapshot(client, ah, d)
    response = client.patch(
        "/api/v1/memberships/" + member, headers=h, json={"role": "VIEWER", "status": "ACTIVE"}
    )
    assert response.status_code == 200, response.text
    assert pull(client, ah, d, checkpoint, 409)["code"] == "SYNC_SCOPE_CHANGED"
    data, _ = snapshot(client, ah, d)
    assert "purchase_price" not in data["products"][0]
    assert "inventory_value" not in data["stocks"][0]
    assert "notes" not in data["customers"][0]


def test_device_revocation_new_login_recovers_original_outbox(client):
    _, _, h, _, w, p, a, _ = setup(client)
    user = client.get("/api/v1/auth/me", headers=h).json()["data"]
    d = device(client, h)
    queued = command(client, h, d, sale(w, p, a))
    result = client.post("/api/v1/devices/" + d + "/revoke", headers=h)
    assert result.status_code == 200, result.text
    push(client, h, d, [queued], 401)
    pair = client.post(
        "/api/v1/auth/login", json={"identifier": user["email"], "password": PASSWORD}
    ).json()["data"]
    fresh = headers(pair, h["X-Company-ID"])
    d2 = device(client, fresh)
    assert push(client, fresh, d2, [queued])[0]["status"] == "APPLIED"
    assert push(client, fresh, d2, [queued])[0]["replayed"] is True


def test_counter_rollback_and_direct_write_grants(client):
    _, cid, h, _, w, p, a, _ = setup(client)
    device(client, h)
    before = counter(cid)
    post(client, "/sales", h, sale(w, p, a, "100"), status=409)
    assert counter(cid) == before
    with psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    ) as db:
        grants = db.execute(
            "SELECT has_table_privilege('ai_buxgalter_app','sync_counters','UPDATE'), "
            "has_table_privilege('ai_buxgalter_app','sync_results','DELETE'), "
            "has_table_privilege('ai_buxgalter_app','sync_results','UPDATE')"
        ).fetchone()
        assert grants == (False, False, False)
        assert (
            db.execute(
                "SELECT count(*) FROM pg_class WHERE relname IN "
                "('sync_devices','sync_results','sync_counters') "
                "AND relrowsecurity AND relforcerowsecurity"
            ).fetchone()[0]
            == 3
        )
