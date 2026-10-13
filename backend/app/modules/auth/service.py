import hmac
from datetime import timedelta
from uuid import uuid4

from fastapi import Request
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from starlette.concurrency import run_in_threadpool

from app.core.errors import AppError
from app.core.security import (
    DUMMY_HASH,
    access_token,
    decode_token,
    encode_token,
    now,
    password_hasher,
    token_hash,
    verify_password,
)
from app.db.session import transaction_session
from app.modules.auth.models import AuthSession, RefreshToken, User
from app.modules.auth.schemas import LoginInput, RegisterInput


def user_data(user: User) -> dict:
    return {
        "id": user.id,
        "name": user.name,
        "email": user.email,
        "phone": user.phone,
        "is_active": user.is_active,
        "verified_at": user.verified_at,
        "email_verified_at": user.email_verified_at,
        "phone_verified_at": user.phone_verified_at,
    }


async def hash_password(request: Request, password: str) -> str:
    async with request.app.state.password_slots:
        return await run_in_threadpool(password_hasher.hash, password)


async def register(request: Request, payload: RegisterInput) -> dict:
    hashed = await hash_password(request, payload.password.get_secret_value())
    try:
        async with transaction_session(request.app.state.resources.sessions) as session:
            user = User(
                name=payload.name, email=payload.email, phone=payload.phone, password_hash=hashed
            )
            session.add(user)
            await session.flush()
            result = user_data(user)
        return result
    except IntegrityError:
        raise AppError("ACCOUNT_EXISTS", "Bu hisobni ro‘yxatdan o‘tkazib bo‘lmadi", 409) from None


async def issue_pair(request: Request, db, user_id, session: AuthSession) -> dict:
    settings = request.app.state.settings
    token_id = uuid4()
    refresh = encode_token(settings, user_id, session.id, token_id, "refresh", session.expires_at)
    db.add(
        RefreshToken(
            id=token_id,
            session_id=session.id,
            token_hash=token_hash(refresh),
            expires_at=session.expires_at,
        )
    )
    return {
        "access_token": access_token(settings, user_id, session.id),
        "refresh_token": refresh,
        "token_type": "bearer",
        "expires_in": settings.access_token_minutes * 60,
        "session_id": session.id,
    }


async def login(request: Request, payload: LoginInput) -> dict:
    async with transaction_session(request.app.state.resources.sessions) as db:
        field = User.email if "@" in payload.identifier else User.phone
        user = await db.scalar(select(User).where(field == payload.identifier).with_for_update())
        async with request.app.state.password_slots:
            valid = await run_in_threadpool(
                verify_password,
                user.password_hash if user else DUMMY_HASH,
                payload.password.get_secret_value(),
            )
        if not user or not user.is_active or not valid:
            raise AppError("INVALID_CREDENTIALS", "Login yoki parol noto‘g‘ri", 401)
        if request.app.state.settings.auth_require_verification and not user.verified_at:
            raise AppError("VERIFICATION_REQUIRED", "Email yoki telefonni tasdiqlang", 403)
        if password_hasher.check_needs_rehash(user.password_hash):
            user.password_hash = await hash_password(request, payload.password.get_secret_value())
        session = AuthSession(
            user_id=user.id,
            expires_at=now() + timedelta(days=request.app.state.settings.refresh_token_days),
            user_agent=request.headers.get("user-agent", "")[:256],
        )
        db.add(session)
        await db.flush()
        result = await issue_pair(request, db, user.id, session)
    return result


async def refresh(request: Request, token: str) -> dict:
    claims = decode_token(request.app.state.settings, token, "refresh")
    reused = False
    result = None
    async with transaction_session(request.app.state.resources.sessions) as db:
        # User first: password reset cannot race a new session or deadlock refresh.
        user = await db.scalar(select(User).where(User.id == claims["sub"]).with_for_update())
        session = await db.scalar(
            select(AuthSession).where(AuthSession.id == claims["sid"]).with_for_update()
        )
        if (
            not session
            or not user
            or not user.is_active
            or (request.app.state.settings.auth_require_verification and not user.verified_at)
            or session.user_id != user.id
            or session.revoked_at
            or session.expires_at <= now()
        ):
            raise AppError("INVALID_SESSION", "Sessiya tugagan, qayta kiring", 401)
        record = await db.get(RefreshToken, claims["jti"])
        if (
            not record
            or record.session_id != session.id
            or record.expires_at <= now()
            or not hmac.compare_digest(record.token_hash, token_hash(token))
        ):
            raise AppError("INVALID_TOKEN", "Refresh token yaroqsiz", 401)
        if record.used_at is not None:
            session.revoked_at = now()
            reused = True
        else:
            record.used_at = now()
            result = await issue_pair(request, db, user.id, session)
    # Raise only after commit, otherwise the family revocation would roll back.
    if reused:
        raise AppError("REFRESH_REUSED", "Token qayta ishlatilgan; sessiya bekor qilindi", 401)
    return result
