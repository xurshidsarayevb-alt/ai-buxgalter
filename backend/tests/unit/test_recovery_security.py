from types import SimpleNamespace
from unittest.mock import AsyncMock
from uuid import uuid4

import httpx
import pytest
from pydantic import ValidationError
from redis.exceptions import RedisError

from app.core.errors import AppError
from app.modules.auth import recovery
from app.modules.auth.schemas import PasswordReset
from tests.unit.test_config import config, production_values


def test_code_digest_is_keyed_and_bound_to_challenge(settings):
    a, b = uuid4(), uuid4()
    assert recovery.code_digest(settings, a, "12345678") != recovery.code_digest(
        settings, b, "12345678"
    )
    assert len(recovery.code_digest(settings, a, "12345678")) == 64


@pytest.mark.parametrize(
    "override",
    [
        {"auth_require_verification": False},
        {"auth_delivery_provider": "disabled"},
        {"auth_delivery_url": "http://notify.example/messages"},
        {"auth_delivery_url": "https://user:secret@notify.example/messages"},
        {"auth_delivery_url": "https://notify.example/messages?key=secret"},
        {"auth_delivery_key": "short"},
    ],
)
def test_public_deployments_cannot_bypass_verification_or_delivery(override):
    with pytest.raises(ValidationError):
        config(**(production_values() | override))


def test_password_reset_rejects_mismatch_short_password_and_extra_fields():
    payload = {
        "identifier": "user@example.com",
        "code": "12345678",
        "password": "a-good-password-123",
        "password_confirmation": "a-good-password-123",
    }
    for change in [
        {"password_confirmation": "different-long-password"},
        {"password": "short"},
        {"user_id": str(uuid4())},
        {"code": "1234"},
    ]:
        with pytest.raises(ValidationError):
            PasswordReset(**(payload | change))


async def test_delivery_has_no_redirects_or_proxy_inheritance_and_redacts_failures(
    settings, monkeypatch, caplog
):
    from pydantic import SecretStr

    settings = settings.model_copy(
        update={
            "auth_delivery_provider": "webhook",
            "auth_delivery_url": "https://notify.example/messages",
            "auth_delivery_key": SecretStr("a-private-delivery-secret-at-least-32"),
        }
    )
    requests = []

    def send(request):
        requests.append(request)
        return httpx.Response(307, headers={"location": "https://attacker.example"})

    original = httpx.AsyncClient

    def factory(**kwargs):
        assert kwargs["follow_redirects"] is False and kwargs["trust_env"] is False
        return original(**kwargs, transport=httpx.MockTransport(send))

    monkeypatch.setattr(recovery.httpx, "AsyncClient", factory)
    request = SimpleNamespace(app=SimpleNamespace(state=SimpleNamespace(settings=settings)))
    await recovery.delivery(request, "private@example.com", "RESET", "12345678")
    assert len(requests) == 1
    assert "12345678" not in caplog.text and "private@example.com" not in caplog.text


async def test_delivery_rate_limit_fails_closed_on_redis_loss(settings):
    request = SimpleNamespace(
        app=SimpleNamespace(
            state=SimpleNamespace(
                settings=settings,
                resources=SimpleNamespace(
                    redis=SimpleNamespace(eval=AsyncMock(side_effect=RedisError("secret")))
                ),
            )
        )
    )
    with pytest.raises(AppError) as error:
        await recovery.limit_delivery(request, "private@example.com")
    assert error.value.code == "AUTH_UNAVAILABLE"
