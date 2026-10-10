import hashlib
import os
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from app.modules.documents.ocr import extract
from app.modules.documents.storage import key
from tests.integration.test_auth_tenants import account, add_member, headers
from tests.integration.test_expenses_debts import counts, expense_body, finance
from tests.integration.test_sales_cash import cash_balance
from tests.integration.test_sales_cash import real_settings as real_settings
from tests.unit.test_ocr_pipeline import receipt_image

pytestmark = pytest.mark.integration


@pytest.fixture
def client(real_settings, tmp_path, monkeypatch):
    from app.modules.documents.ocr import TesseractProvider

    async def recognize(self, image):
        return extract(
            [
                {"text": "TEST STORE", "confidence": "0.950"},
                {"text": "TOTAL 30.00", "confidence": "0.900"},
            ]
        )

    monkeypatch.setattr(TesseractProvider, "recognize", recognize)
    settings = real_settings.model_copy(
        update={
            "file_storage_path": str(tmp_path),
            "ocr_requests_per_minute": 30,
            "ocr_languages": "eng",
        }
    )
    with TestClient(create_app(settings)) as c:
        yield c


def upload(client, h, branch, *, upload_id=None, image=None, status=201):
    response = client.post(
        "/api/v1/documents",
        headers={**h, "Content-Type": "image/png"},
        params={"branch_id": branch, "client_upload_id": upload_id or str(uuid4())},
        content=image or receipt_image(),
    )
    assert response.status_code == status, response.text
    return response


def test_upload_review_and_confirm_are_separate_and_idempotent(client):
    _, cid, h, b, _, _, a, _, category, _ = finance(client)
    before = counts(cid)[:-1]
    upload_id = str(uuid4())
    row = upload(client, h, b[0], upload_id=upload_id).json()["data"]
    assert row["status"] == "READY_FOR_REVIEW"
    assert row["extraction"]["fields"]["total_amount"]["value"] == "30.00"
    assert counts(cid)[:-1] == before
    repeated = upload(client, h, b[0], upload_id=upload_id).json()
    assert repeated["meta"]["replayed"] and repeated["data"] == row
    # A second client UUID for the identical source still maps to the same document.
    assert upload(client, h, b[0]).json()["data"]["id"] == row["id"]
    # Changing file metadata/trailing bytes cannot create a duplicate normalized image.
    upload(client, h, b[0], image=receipt_image() + b"trailing metadata", status=409)
    assert upload(client, h, b[1], status=409).json()["error"]["code"] == "IDEMPOTENCY_CONFLICT"
    content = client.get(f"/api/v1/documents/{row['id']}/file", headers=h)
    assert content.status_code == 200 and content.headers["content-type"] == "image/png"
    assert "no-store" in content.headers["cache-control"]
    assert "attachment" in content.headers["content-disposition"]
    assert len(client.get("/api/v1/documents", headers=h).json()["data"]) == 1
    review = {
        "version": 1,
        "client_action_id": str(uuid4()),
        "expense": expense_body(b[0], category, a[0], "28"),
    }
    response = client.post(f"/api/v1/documents/{row['id']}/review", headers=h, json=review)
    assert response.status_code == 200, response.text
    draft = response.json()["data"]["action"]
    assert draft["payload"]["amount"] == "28"  # Human correction, not blindly copying OCR.
    assert cash_balance(client, h, a[0]) == 100 and counts(cid)[:-1] == before
    assert client.post(f"/api/v1/documents/{row['id']}/review", headers=h, json=review).json()[
        "meta"
    ]["replayed"]
    confirmation = {"confirmed": True, "payload_hash": draft["payload_hash"]}
    path = f"/api/v1/ai/actions/{draft['id']}/confirm"
    assert client.post(path, headers=h, json=confirmation).status_code == 200
    assert client.post(path, headers=h, json=confirmation).json()["meta"]["replayed"]
    assert cash_balance(client, h, a[0]) == 72
    assert (
        client.get(f"/api/v1/documents/{row['id']}", headers=h).json()["data"]["status"]
        == "EXECUTED"
    )
    review.update(version=2, client_action_id=str(uuid4()))
    assert (
        client.post(f"/api/v1/documents/{row['id']}/review", headers=h, json=review).json()[
            "error"
        ]["code"]
        == "DOCUMENT_ALREADY_POSTED"
    )


def test_review_replacement_cancels_old_proposal_and_checks_versions(client):
    _, _, h, b, _, _, a, _, category, _ = finance(client)
    row = upload(client, h, b[0]).json()["data"]
    body = {
        "version": 1,
        "client_action_id": str(uuid4()),
        "expense": expense_body(b[0], category, a[0]),
    }
    url = f"/api/v1/documents/{row['id']}/review"
    first = client.post(url, headers=h, json=body).json()["data"]["action"]
    body["client_action_id"] = str(uuid4())
    assert client.post(url, headers=h, json=body).status_code == 409
    body["version"] = 2
    body["expense"]["amount"] = body["expense"]["paid_amount"] = "25"
    second = client.post(url, headers=h, json=body)
    assert second.status_code == 200, second.text
    assert (
        client.get(f"/api/v1/ai/actions/{first['id']}", headers=h).json()["data"]["status"]
        == "CANCELLED"
    )
    assert cash_balance(client, h, a[0]) == 100


def test_documents_are_private_across_users_tenants_and_branch_changes(client):
    owner, cid, h, b, *_ = finance(client)
    row = upload(client, h, b[0]).json()["data"]
    user, pair = account(client)
    mid = add_member(client, owner, cid, user, "ACCOUNTANT")
    mh = headers(pair, cid)
    for suffix in ("", "/file"):
        assert client.get(f"/api/v1/documents/{row['id']}" + suffix, headers=mh).status_code == 404
    assert client.get("/api/v1/documents", headers=mh).json()["data"] == []
    # Duplicate source is rejected without exposing another user's document.
    assert upload(client, mh, b[0], status=409).json()["error"]["code"] == "DOCUMENT_DUPLICATE"
    _, _, other_h, *_ = finance(client)
    assert client.get(f"/api/v1/documents/{row['id']}/file", headers=other_h).status_code == 404
    # Owner cannot be branch-scoped, so validate reassignment on the accountant's own file.
    image = receipt_image("SECOND STORE")
    mine = upload(client, mh, b[0], image=image).json()["data"]
    changed = client.patch(
        f"/api/v1/memberships/{mid}/scope",
        headers=h,
        json={"scope_mode": "ASSIGNED", "branch_ids": [b[1]]},
    )
    assert changed.status_code == 200
    assert client.get(f"/api/v1/documents/{mine['id']}/file", headers=mh).status_code == 404


def test_untrusted_content_limits_and_role_checks(client):
    owner, cid, h, b, *_ = finance(client)
    for content in (b"<script>post()</script>", b"%PDF-1.7 malicious", b"not-an-image"):
        upload(client, h, b[0], image=content, status=422)
    upload(client, h, b[0], image=b"x" * (10 * 1024 * 1024 + 1), status=413)
    response = client.post(
        "/api/v1/documents",
        headers={**h, "Content-Type": "image/svg+xml"},
        params={"branch_id": b[0], "client_upload_id": str(uuid4())},
        content=b"<svg/>",
    )
    assert response.status_code == 415
    user, pair = account(client)
    add_member(client, owner, cid, user, "MANAGER")
    assert (
        upload(client, headers(pair, cid), b[0], status=403).json()["error"]["code"] == "FORBIDDEN"
    )


def test_file_integrity_and_failed_audit_cleanup(client, monkeypatch, tmp_path):
    _, cid, h, b, *_ = finance(client)
    from app.modules.documents import service

    before = counts(cid)
    original = service.audit

    def fail(*args, **kwargs):
        raise RuntimeError("synthetic failure")

    monkeypatch.setattr(service, "audit", fail)
    upload(client, h, b[0], status=500)
    assert not list(tmp_path.rglob("*.png")) and counts(cid) == before
    monkeypatch.setattr(service, "audit", original)
    row = upload(client, h, b[0]).json()["data"]
    file = tmp_path / key(cid, row["id"])
    file.write_bytes(b"corrupted")
    assert client.get(f"/api/v1/documents/{row['id']}/file", headers=h).status_code == 502


def test_document_rls_and_immutable_extraction_grants(client):
    owner, cid, h, b, *_ = finance(client)
    row = upload(client, h, b[0]).json()["data"]
    uid = client.get("/api/v1/auth/me", headers=headers(owner)).json()["data"]["id"]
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
            assert db.execute("SELECT count(*) FROM documents").fetchone()[0] == (
                1 if user == uid else 0
            )
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            db.execute(
                "UPDATE documents SET source_hash=%s WHERE id=%s",
                (hashlib.sha256(b"changed").hexdigest(), row["id"]),
            )
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            db.execute("DELETE FROM documents")
