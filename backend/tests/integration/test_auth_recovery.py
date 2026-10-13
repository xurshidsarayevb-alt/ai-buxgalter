import os
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient

from app.core.security import private_bucket
from app.main import create_app
from tests.integration.test_auth_tenants import PASSWORD, headers, real_settings  # noqa: F401

pytestmark = pytest.mark.integration
NEW_PASSWORD = "A-new-safe-password-2026!"


@pytest.fixture
def recovery_client(request):
    base_settings = request.getfixturevalue("real_settings")
    settings = base_settings.model_copy(
        update={
            "auth_require_verification": True,
            "auth_delivery_provider": "webhook",
            "auth_delivery_url": "https://notify.example.test/messages",
        }
    )
    messages = []

    async def sender(payload):
        messages.append(payload)

    app = create_app(settings)
    app.state.auth_test_sender = sender
    with TestClient(app) as client:
        yield client, messages, settings


def registered(client, **extra):
    identifier = uuid4().hex + "@example.com"
    response = client.post(
        "/api/v1/auth/register",
        json={
            "name": "Recovery test",
            "email": identifier,
            "password": PASSWORD,
            **extra,
        },
    )
    assert response.status_code == 201, response.text
    return identifier, response.json()["data"]


def reset_delivery_limit(client, settings, identifier):
    # Delete only this test identity's minute key, never production state or a whole DB.
    key = "auth-delivery:" + private_bucket(settings, identifier) + ":minute"
    client.portal.call(client.app.state.resources.redis.delete, key)


def request_code(client, messages, identifier, purpose="VERIFY"):
    response = client.post(
        "/api/v1/auth/challenges", json={"identifier": identifier, "purpose": purpose}
    )
    assert response.status_code == 202, response.text
    assert response.json()["data"] == {"accepted": True}
    code = messages[-1]["code"]
    assert code not in response.text
    return code


def verify(client, messages, identifier):
    code = request_code(client, messages, identifier)
    response = client.post("/api/v1/auth/verify", json={"identifier": identifier, "code": code})
    assert response.status_code == 200, response.text
    return code


def login(client, identifier, password=PASSWORD):
    return client.post("/api/v1/auth/login", json={"identifier": identifier, "password": password})


def owner_connection():
    return psycopg.connect(
        os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    )


def test_verification_required_single_use_and_separate_verified_channels(recovery_client):
    client, messages, settings = recovery_client
    phone = "+998" + str(int(uuid4().hex[:12], 16))[-9:].zfill(9)
    identifier, user = registered(client, phone=phone)
    assert login(client, identifier).json()["error"]["code"] == "VERIFICATION_REQUIRED"
    code = verify(client, messages, identifier.upper())
    assert (
        client.post(
            "/api/v1/auth/verify", json={"identifier": identifier, "code": code}
        ).status_code
        == 400
    )
    pair = login(client, identifier).json()["data"]
    me = client.get("/api/v1/auth/me", headers=headers(pair)).json()["data"]
    assert me["verified_at"] and me["email_verified_at"] and me["phone_verified_at"] is None
    # Knowing an unverified secondary phone cannot recover the verified email account.
    before = len(messages)
    response = client.post(
        "/api/v1/auth/challenges", json={"identifier": phone, "purpose": "RESET"}
    )
    assert response.status_code == 202 and len(messages) == before
    # A verification code cannot be used to change a password.
    response = client.post(
        "/api/v1/auth/reset-password",
        json={
            "identifier": identifier,
            "code": code,
            "password": NEW_PASSWORD,
            "password_confirmation": NEW_PASSWORD,
        },
    )
    assert response.status_code == 400
    assert login(client, identifier).status_code == 200
    with owner_connection() as conn:
        row = conn.execute(
            "SELECT code_hash,identifier_hash FROM auth_challenges WHERE user_id=%s", (user["id"],)
        ).fetchone()
        assert len(row[0]) == 64 and code not in row[0] and identifier not in row[1]


def test_wrong_attempts_commit_and_lock_code_without_locking_account(recovery_client):
    client, messages, _ = recovery_client
    identifier, user = registered(client)
    code = request_code(client, messages, identifier)
    wrong = "00000000" if code != "00000000" else "11111111"
    for _ in range(5):
        assert (
            client.post(
                "/api/v1/auth/verify", json={"identifier": identifier, "code": wrong}
            ).status_code
            == 400
        )
    assert (
        client.post(
            "/api/v1/auth/verify", json={"identifier": identifier, "code": code}
        ).status_code
        == 400
    )
    with owner_connection() as conn:
        assert (
            conn.execute(
                "SELECT attempts FROM auth_challenges WHERE user_id=%s", (user["id"],)
            ).fetchone()[0]
            == 5
        )
        assert conn.execute("SELECT is_active FROM users WHERE id=%s", (user["id"],)).fetchone()[0]


def test_expired_and_replaced_codes_unknown_accounts_and_delivery_throttle(recovery_client):
    client, messages, settings = recovery_client
    identifier, user = registered(client)
    old = request_code(client, messages, identifier)
    with owner_connection() as conn:
        conn.execute(
            "UPDATE auth_challenges SET expires_at=now()-interval '1 second' WHERE user_id=%s",
            (user["id"],),
        )
    assert (
        client.post("/api/v1/auth/verify", json={"identifier": identifier, "code": old}).status_code
        == 400
    )
    assert (
        client.post(
            "/api/v1/auth/challenges", json={"identifier": identifier, "purpose": "VERIFY"}
        ).status_code
        == 429
    )
    reset_delivery_limit(client, settings, identifier)
    fresh = request_code(client, messages, identifier)
    with owner_connection() as conn:
        assert (
            conn.execute(
                "SELECT count(*) FROM auth_challenges WHERE user_id=%s AND used_at IS NULL",
                (user["id"],),
            ).fetchone()[0]
            == 1
        )
    assert (
        client.post(
            "/api/v1/auth/verify", json={"identifier": identifier, "code": fresh}
        ).status_code
        == 200
    )
    before = len(messages)
    unknown = uuid4().hex + "@example.com"
    response = client.post(
        "/api/v1/auth/challenges", json={"identifier": unknown, "purpose": "RESET"}
    )
    assert response.status_code == 202 and response.json()["data"] == {"accepted": True}
    assert len(messages) == before


def test_reset_is_atomic_revokes_all_sessions_and_requires_new_login(recovery_client):
    client, messages, settings = recovery_client
    identifier, user = registered(client)
    verify(client, messages, identifier)
    pairs = [login(client, identifier).json()["data"] for _ in range(2)]
    reset_delivery_limit(client, settings, identifier)
    code = request_code(client, messages, identifier, "RESET")
    payload = {
        "identifier": identifier,
        "code": code,
        "password": NEW_PASSWORD,
        "password_confirmation": NEW_PASSWORD,
    }
    with ThreadPoolExecutor(max_workers=2) as pool:
        responses = list(
            pool.map(lambda _: client.post("/api/v1/auth/reset-password", json=payload), range(2))
        )
    assert sorted(r.status_code for r in responses) == [200, 400]
    assert next(r for r in responses if r.status_code == 200).json()["data"] == {
        "password_changed": True
    }
    assert messages[-1]["purpose"] == "PASSWORD_CHANGED" and messages[-1]["code"] is None
    for pair in pairs:
        assert client.get("/api/v1/auth/me", headers=headers(pair)).status_code == 401
        assert (
            client.post(
                "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
            ).status_code
            == 401
        )
    assert login(client, identifier).status_code == 401
    assert login(client, identifier, NEW_PASSWORD).status_code == 200
    with owner_connection() as conn:
        assert (
            conn.execute(
                "SELECT count(*) FROM auth_challenges WHERE user_id=%s AND used_at IS NULL",
                (user["id"],),
            ).fetchone()[0]
            == 0
        )
        actions = {
            r[0]
            for r in conn.execute("SELECT action FROM auth_events WHERE user_id=%s", (user["id"],))
        }
        assert {"auth.identity.verified", "auth.password.reset"} <= actions
    app_dsn = settings.database_url.get_secret_value().replace(
        "postgresql+psycopg://", "postgresql://"
    )
    with psycopg.connect(app_dsn, autocommit=True) as conn:
        assert conn.execute("SELECT count(*) FROM auth_events").fetchone()[0] == 0
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            conn.execute("UPDATE auth_events SET action='tampered'")


def test_phone_verification_protects_unverified_secondary_email(recovery_client):
    client, messages, settings = recovery_client
    phone = "+998" + str(int(uuid4().hex[:12], 16))[-9:].zfill(9)
    identifier, _ = registered(client, phone=phone)
    verify(client, messages, phone)
    assert messages[-1]["channel"] == "sms"
    pair = login(client, phone).json()["data"]
    me = client.get("/api/v1/auth/me", headers=headers(pair)).json()["data"]
    assert me["phone_verified_at"] and me["email_verified_at"] is None
    before = len(messages)
    response = client.post(
        "/api/v1/auth/challenges", json={"identifier": identifier, "purpose": "RESET"}
    )
    assert response.status_code == 202 and len(messages) == before
