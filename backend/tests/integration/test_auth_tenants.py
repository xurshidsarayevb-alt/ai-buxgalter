import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from uuid import uuid4

import jwt
import psycopg
import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app
from scripts.test_environment import validate_test_environment

pytestmark = pytest.mark.integration
KEY = "phase2-tests-32bytes-8Fv3Kj5Lq9Nm6sZx"
PASSWORD = "Correct-Horse!42-long"


@pytest.fixture(scope="module")
def real_settings():
    targets = validate_test_environment(os.environ)
    if targets is None:
        pytest.skip("Dedicated app/owner DB URLs and Redis are required")
    env = dict(
        os.environ,
        APP_ENV="test",
        DATABASE_URL=targets.owner_url,
        REDIS_URL=targets.redis_url,
        JWT_SIGNING_KEY=KEY,
    )
    result = subprocess.run(
        [sys.executable, "-m", "alembic", "upgrade", "head"],
        cwd=Path(__file__).resolve().parents[2],
        env=env,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, "Migration failed; inspect the isolated test services"
    return Settings(
        _env_file=None,
        app_env="test",
        database_url=targets.app_url,
        redis_url=targets.redis_url,
        jwt_signing_key=KEY,
        allowed_hosts=["testserver", "localhost"],
        auth_ip_limit=300,
        auth_identifier_limit=100,
    )


@pytest.fixture
def client(real_settings):
    with TestClient(create_app(real_settings)) as client:
        yield client


def account(client, phone=None):
    email = f"{uuid4().hex}@example.com"
    payload = {"name": "Test user", "password": PASSWORD}
    payload.update({"phone": phone} if phone else {"email": email})
    response = client.post("/api/v1/auth/register", json=payload)
    assert response.status_code == 201, response.text
    user = response.json()["data"]
    pair = client.post(
        "/api/v1/auth/login",
        json={
            "identifier": phone or email.upper(),
            "password": PASSWORD,
        },
    )
    assert pair.status_code == 200, pair.text
    return user, pair.json()["data"]


def headers(pair, company=None):
    result = {"Authorization": f"Bearer {pair['access_token']}"}
    if company:
        result["X-Company-ID"] = company
    return result


def company(client, pair, name="Test company"):
    response = client.post("/api/v1/companies", headers=headers(pair), json={"name": name})
    assert response.status_code == 201, response.text
    return response.json()["data"]["id"]


def add_member(client, pair, cid, user, role):
    result = client.post(
        "/api/v1/memberships",
        headers=headers(pair, cid),
        json={"user_id": user["id"], "role": role},
    )
    assert result.status_code == 201, result.text
    return result.json()["data"]["id"]


def test_register_login_normalization_no_password_leak(client):
    user, pair = account(client)
    me = client.get("/api/v1/auth/me", headers=headers(pair))
    assert me.status_code == 200
    assert me.json()["data"]["id"] == user["id"]
    assert "password" not in me.text and "token_hash" not in me.text
    assert me.json()["data"]["verified_at"] is None
    bad = client.post("/api/v1/auth/login", json={"identifier": user["email"], "password": "wrong"})
    assert bad.status_code == 401
    duplicate = client.post(
        "/api/v1/auth/register",
        json={
            "email": user["email"].upper(),
            "name": "Duplicate",
            "password": PASSWORD,
        },
    )
    assert duplicate.status_code == 409


def test_phone_login(client):
    suffix = str(int(uuid4().hex[:12], 16))[-9:].zfill(9)
    user, pair = account(client, "+998" + suffix)
    assert user["phone"].startswith("+998")
    assert client.get("/api/v1/auth/me", headers=headers(pair)).status_code == 200


def test_refresh_rotation_reuse_revokes_family(client):
    _, pair = account(client)
    rotated = client.post("/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]})
    assert rotated.status_code == 200, rotated.text
    new_pair = rotated.json()["data"]
    assert new_pair["refresh_token"] != pair["refresh_token"]
    assert client.get("/api/v1/auth/me", headers=headers(new_pair)).status_code == 200
    replay = client.post("/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]})
    assert replay.status_code == 401
    assert replay.json()["error"]["code"] == "REFRESH_REUSED"
    assert client.get("/api/v1/auth/me", headers=headers(new_pair)).status_code == 401
    assert (
        client.post(
            "/api/v1/auth/refresh", json={"refresh_token": new_pair["refresh_token"]}
        ).status_code
        == 401
    )


def test_concurrent_refresh_only_one_succeeds(client):
    _, pair = account(client)

    def refresh(_):
        return client.post("/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]})

    with ThreadPoolExecutor(max_workers=2) as pool:
        responses = list(pool.map(refresh, range(2)))
    assert sorted(r.status_code for r in responses) == [200, 401]
    winner = next(r.json()["data"] for r in responses if r.status_code == 200)
    assert client.get("/api/v1/auth/me", headers=headers(winner)).status_code == 401


def test_logout_revokes_access_and_refresh(client):
    _, pair = account(client)
    assert client.post("/api/v1/auth/logout", headers=headers(pair)).status_code == 200
    assert client.get("/api/v1/auth/me", headers=headers(pair)).status_code == 401
    assert (
        client.post(
            "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
        ).status_code
        == 401
    )


def test_token_type_signature_expiry_and_session_ownership(client):
    _, pair = account(client)
    _, other = account(client)
    refresh_as_access = {"Authorization": "Bearer " + pair["refresh_token"]}
    assert client.get("/api/v1/auth/me", headers=refresh_as_access).status_code == 401
    claims = jwt.decode(
        pair["access_token"], KEY, algorithms=["HS256"], audience="ai-buxgalter-clients"
    )
    expired = jwt.encode({**claims, "exp": 1}, KEY, algorithm="HS256")
    wrong_signature = jwt.encode(
        claims, "other-key-long-enough-1234567890abcdef", algorithm="HS256"
    )
    for token in [expired, wrong_signature]:
        assert (
            client.get("/api/v1/auth/me", headers={"Authorization": "Bearer " + token}).status_code
            == 401
        )
    assert (
        client.delete(
            "/api/v1/auth/sessions/" + other["session_id"], headers=headers(pair)
        ).status_code
        == 404
    )
    sessions = client.get("/api/v1/auth/sessions", headers=headers(pair)).json()["data"]
    assert all(row["id"] != other["session_id"] for row in sessions)
    assert (
        client.delete(
            "/api/v1/auth/sessions/" + pair["session_id"], headers=headers(pair)
        ).status_code
        == 200
    )
    assert client.get("/api/v1/auth/me", headers=headers(pair)).status_code == 401


def test_cross_tenant_headers_ids_and_payloads(client):
    _, a = account(client)
    _, b = account(client)
    ca, cb = company(client, a, "A"), company(client, b, "B")
    branch = client.post("/api/v1/branches", headers=headers(a, ca), json={"name": "Private A"})
    assert branch.status_code == 201, branch.text
    branch_id = branch.json()["data"]["id"]
    assert client.get("/api/v1/companies/" + ca, headers=headers(b)).status_code == 404
    assert client.get("/api/v1/branches", headers=headers(b, ca)).status_code == 404
    assert client.get("/api/v1/branches/" + branch_id, headers=headers(b, cb)).status_code == 404
    assert (
        client.post(
            "/api/v1/branches", headers=headers(b, cb), json={"name": "Bad", "company_id": ca}
        ).status_code
        == 422
    )
    listed = client.get("/api/v1/companies", headers=headers(b)).json()["data"]
    assert {row["id"] for row in listed} == {cb}


@pytest.mark.parametrize(
    "role,can_write",
    [
        ("DIRECTOR", False),
        ("ACCOUNTANT", False),
        ("MANAGER", True),
        ("CASHIER", False),
        ("WAREHOUSE_MANAGER", False),
        ("VIEWER", False),
    ],
)
def test_roles_and_owner_only_membership_changes(client, role, can_write):
    _, owner = account(client)
    user, member = account(client)
    cid = company(client, owner)
    add_member(client, owner, cid, user, role)
    assert client.get("/api/v1/companies/" + cid, headers=headers(member)).status_code == 200
    result = client.post("/api/v1/branches", headers=headers(member, cid), json={"name": "Branch"})
    assert result.status_code == (201 if can_write else 403)
    assert (
        client.post(
            "/api/v1/memberships",
            headers=headers(member, cid),
            json={"user_id": user["id"], "role": "OWNER"},
        ).status_code
        == 403
    )


def test_last_owner_and_immediate_membership_revocation(client):
    _, owner = account(client)
    user, viewer = account(client)
    cid = company(client, owner)
    own = client.get("/api/v1/memberships", headers=headers(owner, cid)).json()["data"][0]
    assert (
        client.patch(
            "/api/v1/memberships/" + own["id"], headers=headers(owner, cid), json={"role": "VIEWER"}
        ).status_code
        == 409
    )
    mid = add_member(client, owner, cid, user, "VIEWER")
    assert (
        client.patch(
            "/api/v1/memberships/" + mid,
            headers=headers(owner, cid),
            json={"role": "VIEWER", "status": "INACTIVE"},
        ).status_code
        == 200
    )
    assert client.get("/api/v1/branches", headers=headers(viewer, cid)).status_code == 404


def test_two_owners_cannot_concurrently_remove_last_owner(client):
    ua, a = account(client)
    ub, b = account(client)
    cid = company(client, a)
    mb = add_member(client, a, cid, ub, "OWNER")
    members = client.get("/api/v1/memberships", headers=headers(a, cid)).json()["data"]
    ma = next(row["id"] for row in members if row["user_id"] == ua["id"])

    def demote(args):
        pair, mid = args
        return client.patch(
            "/api/v1/memberships/" + mid, headers=headers(pair, cid), json={"role": "VIEWER"}
        )

    with ThreadPoolExecutor(max_workers=2) as pool:
        responses = list(pool.map(demote, [(a, ma), (b, mb)]))
    assert sorted(r.status_code for r in responses) == [200, 409]


def test_company_optimistic_version_audit_and_pagination(client):
    _, pair = account(client)
    cid = company(client, pair)
    response = client.patch(
        "/api/v1/companies/" + cid, headers=headers(pair), json={"name": "New", "version": 1}
    )
    assert response.status_code == 200
    assert response.json()["data"]["version"] == 2
    assert (
        client.patch(
            "/api/v1/companies/" + cid, headers=headers(pair), json={"name": "Stale", "version": 1}
        ).status_code
        == 409
    )
    for label in ["One", "Two"]:
        assert (
            client.post(
                "/api/v1/branches", headers=headers(pair, cid), json={"name": label}
            ).status_code
            == 201
        )
    first = client.get("/api/v1/branches?limit=1", headers=headers(pair, cid)).json()
    second = client.get(
        "/api/v1/branches",
        params={"limit": 1, "after": first["meta"]["next_cursor"]},
        headers=headers(pair, cid),
    ).json()
    assert first["data"][0]["id"] != second["data"][0]["id"]
    events = client.get("/api/v1/audit-events", headers=headers(pair, cid)).json()["data"]
    assert {e["action"] for e in events} >= {"company.created", "company.updated", "branch.created"}


def test_database_rls_no_context_and_cross_tenant_write(client, real_settings):
    ua, a = account(client)
    ub, b = account(client)
    ca, cb = company(client, a), company(client, b)
    for pair, cid in [(a, ca), (b, cb)]:
        assert (
            client.post(
                "/api/v1/branches", headers=headers(pair, cid), json={"name": cid}
            ).status_code
            == 201
        )
    dsn = real_settings.database_url.get_secret_value().replace(
        "postgresql+psycopg://", "postgresql://"
    )
    with psycopg.connect(dsn, autocommit=True) as conn:
        assert conn.execute("SELECT count(*) FROM branches").fetchone()[0] == 0
        with conn.transaction():
            conn.execute("SELECT set_config('app.user_id', %s, true)", (ub["id"],))
            conn.execute("SELECT set_config('app.company_id', %s, true)", (cb,))
            assert conn.execute("SELECT DISTINCT company_id::text FROM branches").fetchall() == [
                (cb,)
            ]
            assert (
                conn.execute(
                    "UPDATE branches SET name=%s WHERE company_id=%s RETURNING id", ("Blocked", ca)
                ).fetchall()
                == []
            )
            with pytest.raises(psycopg.errors.InsufficientPrivilege), conn.transaction():
                conn.execute(
                    "INSERT INTO branches (id,company_id,name) VALUES (%s,%s,%s)",
                    (uuid4(), ca, "Blocked"),
                )
            assert conn.execute("SELECT count(*) FROM branches").fetchone()[0] == 1
        assert conn.execute("SELECT count(*) FROM branches").fetchone()[0] == 0
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            conn.execute("UPDATE audit_events SET action=%s", ("tampered",))
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            conn.execute("CREATE TABLE unauthorized (id INTEGER)")


def test_refresh_tokens_and_passwords_hashed_at_rest(client):
    user, pair = account(client)
    dsn = os.environ["TEST_DATABASE_URL"].replace("postgresql+psycopg://", "postgresql://")
    with psycopg.connect(dsn) as conn:
        password_hash = conn.execute(
            "SELECT password_hash FROM users WHERE id=%s", (user["id"],)
        ).fetchone()[0]
        refresh_hash = conn.execute(
            "SELECT token_hash FROM refresh_tokens WHERE session_id=%s", (pair["session_id"],)
        ).fetchone()[0]
    assert password_hash.startswith("$argon2id$")
    assert PASSWORD not in password_hash
    assert len(refresh_hash) == 64 and pair["refresh_token"] not in refresh_hash


def test_auth_rate_limit(client, real_settings):
    settings = real_settings.model_copy(update={"auth_ip_limit": 1})
    with TestClient(create_app(settings)) as limited:
        response = limited.post(
            "/api/v1/auth/login", json={"identifier": "unknown@example.com", "password": "wrong"}
        )
        assert response.status_code == 429


def test_privileged_database_login_refused(real_settings):
    settings = real_settings.model_copy(
        update={
            "database_url": Settings(
                _env_file=None,
                database_url=os.environ["TEST_DATABASE_URL"],
                redis_url=real_settings.redis_url,
                jwt_signing_key=KEY,
            ).database_url
        }
    )
    with pytest.raises(RuntimeError, match="Unsafe application"):
        with TestClient(create_app(settings)):
            pass
