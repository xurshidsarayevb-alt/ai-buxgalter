from types import SimpleNamespace
from unittest.mock import AsyncMock
from uuid import uuid4

import jwt
import pytest
from pydantic import ValidationError
from redis.exceptions import ConnectionError as RedisConnectionError

from app.core.errors import AppError
from app.core.rate_limit import limit_auth
from app.core.security import access_token, decode_token
from app.modules.auth.schemas import RegisterInput, normalize_email, normalize_phone


@pytest.mark.parametrize(
    "payload",
    [
        {"name": "User", "password": "long-secret-123"},
        {"name": " ", "email": "a@example.com", "password": "long-secret-123"},
        {"name": "User", "phone": "+10000000000", "password": "long-secret-123"},
        {"name": "User", "email": "a@example.com", "password": "short"},
        {
            "name": "User",
            "email": "a@example.com",
            "password": "long-secret-123",
            "is_active": True,
        },
    ],
)
def test_registration_rejects_missing_identity_and_unsafe_payloads(payload):
    with pytest.raises(ValidationError):
        RegisterInput(**payload)


def test_identity_normalization_preserves_password_spaces():
    assert normalize_phone("+998 (90) 123-45-67") == "+998901234567"
    assert normalize_email(" USER@EXAMPLE.COM ") == "user@example.com"
    data = RegisterInput(name="User", email="a@example.com", password="  long-password  ")
    assert data.password.get_secret_value() == "  long-password  "


def test_jwt_requires_issuer_audience_and_signed_algorithm(settings):
    token = access_token(settings, uuid4(), uuid4())
    claims = jwt.decode(
        token,
        settings.jwt_signing_key.get_secret_value(),
        algorithms=["HS256"],
        audience=settings.jwt_audience,
    )
    for updates in [{"aud": "wrong"}, {"iss": "wrong"}, {"sub": "bad-uuid"}]:
        bad = jwt.encode(
            claims | updates, settings.jwt_signing_key.get_secret_value(), algorithm="HS256"
        )
        with pytest.raises(AppError):
            decode_token(settings, bad, "access")
    unsigned = jwt.encode(claims, key="", algorithm="none")
    with pytest.raises(AppError):
        decode_token(settings, unsigned, "access")


async def test_rate_limit_fails_closed_without_redis(settings):
    request = SimpleNamespace(
        client=SimpleNamespace(host="127.0.0.1"),
        app=SimpleNamespace(
            state=SimpleNamespace(
                settings=settings,
                resources=SimpleNamespace(
                    redis=SimpleNamespace(
                        eval=AsyncMock(side_effect=RedisConnectionError("private"))
                    )
                ),
            )
        ),
    )
    with pytest.raises(AppError) as error:
        await limit_auth(request, "person@example.com")
    assert error.value.status_code == 503
    assert "private" not in error.value.message
