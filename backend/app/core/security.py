import hashlib
import hmac
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError

from app.core.config import Settings
from app.core.errors import AppError

password_hasher = PasswordHasher()
DUMMY_HASH = password_hasher.hash("dummy-password-never-a-real-user")


def now() -> datetime:
    return datetime.now(UTC)


def verify_password(encoded: str, password: str) -> bool:
    try:
        return password_hasher.verify(encoded, password)
    except (VerificationError, InvalidHashError):
        return False


def token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def encode_token(
    settings: Settings,
    user_id: UUID,
    session_id: UUID,
    token_id: UUID,
    kind: str,
    expires: datetime,
) -> str:
    return jwt.encode(
        {
            "sub": str(user_id),
            "sid": str(session_id),
            "jti": str(token_id),
            "type": kind,
            "iss": settings.jwt_issuer,
            "aud": settings.jwt_audience,
            "iat": now(),
            "nbf": now(),
            "exp": expires,
        },
        settings.jwt_signing_key.get_secret_value(),
        algorithm="HS256",
    )


def decode_token(settings: Settings, token: str, kind: str) -> dict:
    try:
        claims = jwt.decode(
            token,
            settings.jwt_signing_key.get_secret_value(),
            algorithms=["HS256"],
            issuer=settings.jwt_issuer,
            audience=settings.jwt_audience,
            options={"require": ["sub", "sid", "jti", "type", "iat", "nbf", "exp", "iss", "aud"]},
        )
        if claims["type"] != kind:
            raise ValueError
        for field in ["sub", "sid", "jti"]:
            claims[field] = UUID(claims[field])
        return claims
    except (jwt.InvalidTokenError, ValueError, TypeError, KeyError):
        raise AppError(
            "INVALID_TOKEN", "Kirish tokeni yaroqsiz yoki muddati tugagan", 401
        ) from None


def access_token(settings: Settings, user_id: UUID, session_id: UUID) -> str:
    return encode_token(
        settings,
        user_id,
        session_id,
        uuid4(),
        "access",
        now() + timedelta(minutes=settings.access_token_minutes),
    )


def private_bucket(settings: Settings, value: str) -> str:
    return hmac.new(
        settings.jwt_signing_key.get_secret_value().encode(), value.encode(), hashlib.sha256
    ).hexdigest()
