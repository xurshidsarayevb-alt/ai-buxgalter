"""Single-use, bounded-attempt verification and recovery; no codes in API responses."""

import hashlib
import hmac
import logging
import secrets
from datetime import timedelta
from uuid import uuid4

import httpx
from fastapi import BackgroundTasks, Request
from redis.exceptions import RedisError
from sqlalchemy import select, update

from app.core.errors import AppError
from app.core.rate_limit import SCRIPT
from app.core.security import now, private_bucket
from app.core.tenant import set_context
from app.db.session import transaction_session
from app.modules.auth.models import AuthChallenge, AuthEvent, AuthSession, User
from app.modules.auth.schemas import ChallengeConfirm, ChallengeRequest, PasswordReset
from app.modules.auth.service import hash_password

logger = logging.getLogger("app.auth")


def code_digest(settings, challenge_id, code):
    value = f"auth-challenge-v1:{challenge_id}:{code}".encode()
    return hmac.new(
        settings.jwt_signing_key.get_secret_value().encode(), value, hashlib.sha256
    ).hexdigest()


async def delivery(request, identifier, purpose, code=None):
    """Run after the response; failures are generic and users can request a new code.

    A process restart can lose an unsent notification. No raw code is persisted;
    delivery uses the idempotent one-time-code request/resend flow instead.
    """
    settings = request.app.state.settings
    payload = {
        "recipient": identifier,
        "channel": "email" if "@" in identifier else "sms",
        "purpose": purpose,
        "code": code,
        "expires_in": 600 if code else None,
    }
    try:
        override = getattr(request.app.state, "auth_test_sender", None)
        if override is not None and settings.app_env == "test":
            await override(payload)
            return
        async with httpx.AsyncClient(timeout=5, follow_redirects=False, trust_env=False) as client:
            response = await client.post(
                settings.auth_delivery_url,
                json=payload,
                headers={
                    "Authorization": "Bearer " + settings.auth_delivery_key.get_secret_value(),
                    "Content-Type": "application/json",
                },
            )
            if not 200 <= response.status_code < 300:
                raise RuntimeError("Delivery rejected")
    except Exception:
        # No provider body, identifier, token or exception message enters logs.
        logger.error("", extra={"event": "auth_delivery_failed"})


async def limit_delivery(request, identifier):
    redis = request.app.state.resources.redis
    settings = request.app.state.settings
    key = "auth-delivery:" + private_bucket(settings, identifier)
    try:
        # The same limits and response apply to absent, disabled and real users.
        count = await redis.eval(SCRIPT, 1, key + ":hour", 3600)
        recent = await redis.set(key + ":minute", "1", nx=True, ex=60)
    except RedisError:
        raise AppError("AUTH_UNAVAILABLE", "Kirish xizmati vaqtincha mavjud emas", 503) from None
    if count > 5 or not recent:
        raise AppError("RATE_LIMITED", "Birozdan keyin qayta urinib ko‘ring", 429)


def event(request, db, user, action):
    db.add(AuthEvent(user_id=user.id, action=action, request_id=request.state.request_id))


async def request_challenge(request: Request, payload: ChallengeRequest, tasks: BackgroundTasks):
    settings = request.app.state.settings
    if settings.auth_delivery_provider == "disabled":
        raise AppError("DELIVERY_UNAVAILABLE", "Tasdiqlash xizmati sozlanmagan", 503)
    await limit_delivery(request, payload.identifier)
    code = f"{secrets.randbelow(100000000):08d}"
    identifier_hash = private_bucket(settings, payload.identifier)
    async with transaction_session(request.app.state.resources.sessions) as db:
        field = User.email if "@" in payload.identifier else User.phone
        user = await db.scalar(select(User).where(field == payload.identifier).with_for_update())
        verified = user and (
            user.email_verified_at if "@" in payload.identifier else user.phone_verified_at
        )
        if user and user.is_active and (payload.purpose == "VERIFY" or verified):
            await set_context(db, "app.user_id", user.id)
            await db.execute(
                update(AuthChallenge)
                .where(
                    AuthChallenge.user_id == user.id,
                    AuthChallenge.purpose == payload.purpose,
                    AuthChallenge.identifier_hash == identifier_hash,
                    AuthChallenge.used_at.is_(None),
                )
                .values(used_at=now())
            )
            challenge_id = uuid4()
            db.add(
                AuthChallenge(
                    id=challenge_id,
                    user_id=user.id,
                    purpose=payload.purpose,
                    identifier_hash=identifier_hash,
                    code_hash=code_digest(settings, challenge_id, code),
                    attempts=0,
                    expires_at=now() + timedelta(minutes=10),
                )
            )
            event(request, db, user, "auth.challenge.requested")
            tasks.add_task(delivery, request, payload.identifier, payload.purpose, code)
    return {"accepted": True}


async def confirm(
    request: Request, payload: ChallengeConfirm, purpose: str, tasks: BackgroundTasks
):
    settings = request.app.state.settings
    valid = False
    async with transaction_session(request.app.state.resources.sessions) as db:
        field = User.email if "@" in payload.identifier else User.phone
        # Lock user first, consistently with login/refresh/reset, then challenge/session rows.
        user = await db.scalar(select(User).where(field == payload.identifier).with_for_update())
        challenge = None
        if user and user.is_active:
            await set_context(db, "app.user_id", user.id)
            challenge = await db.scalar(
                select(AuthChallenge)
                .where(
                    AuthChallenge.user_id == user.id,
                    AuthChallenge.purpose == purpose,
                    AuthChallenge.identifier_hash == private_bucket(settings, payload.identifier),
                    AuthChallenge.used_at.is_(None),
                )
                .order_by(AuthChallenge.created_at.desc(), AuthChallenge.id.desc())
                .limit(1)
                .with_for_update()
            )
        if challenge and challenge.expires_at > now() and challenge.attempts < 5:
            valid = hmac.compare_digest(
                challenge.code_hash, code_digest(settings, challenge.id, payload.code)
            )
            challenge.attempts += 1
            if valid:
                challenge.used_at = now()
                if purpose == "VERIFY":
                    if "@" in payload.identifier:
                        user.email_verified_at = now()
                    else:
                        user.phone_verified_at = now()
                    user.verified_at = user.verified_at or now()
                    event(request, db, user, "auth.identity.verified")
                else:
                    if not isinstance(payload, PasswordReset):
                        raise ValueError("Reset password payload required")
                    user.password_hash = await hash_password(
                        request, payload.password.get_secret_value()
                    )
                    await db.execute(
                        update(AuthSession)
                        .where(AuthSession.user_id == user.id, AuthSession.revoked_at.is_(None))
                        .values(revoked_at=now())
                    )
                    await db.execute(
                        update(AuthChallenge)
                        .where(AuthChallenge.user_id == user.id, AuthChallenge.used_at.is_(None))
                        .values(used_at=now())
                    )
                    event(request, db, user, "auth.password.reset")
                    for identifier, verified in [
                        (user.email, user.email_verified_at),
                        (user.phone, user.phone_verified_at),
                    ]:
                        if identifier and verified:
                            tasks.add_task(delivery, request, identifier, "PASSWORD_CHANGED")
            else:
                event(request, db, user, "auth.challenge.failed")
    # Failed attempt counters MUST commit before returning an error.
    if not valid:
        raise AppError("INVALID_CODE", "Kod yaroqsiz yoki muddati tugagan", 400)
    return {"verified": True} if purpose == "VERIFY" else {"password_changed": True}
