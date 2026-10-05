import hashlib
import json
from decimal import Decimal
from uuid import UUID

from sqlalchemy import select

from app.core.errors import AppError
from app.modules.accounting.models import CommandKey


def canonical(value):
    if isinstance(value, Decimal):
        if value == 0:
            return "0"
        text = format(value, "f")
        return text.rstrip("0").rstrip(".") if "." in text else text
    if isinstance(value, UUID):
        return str(value)
    if isinstance(value, dict):
        return {key: canonical(item) for key, item in value.items()}
    if isinstance(value, list):
        return [canonical(item) for item in value]
    # date ISO format; other JSON primitives pass unchanged.
    if hasattr(value, "isoformat"):
        return value.isoformat()
    return value


def request_hash(payload, target=None):
    content = canonical(payload.model_dump())
    if "items" in content:
        content["items"].sort(key=lambda item: item["product_id"])
    if "payments" in content:
        content["payments"].sort(key=lambda payment: payment["account_id"])
    if target is not None:
        content["_target"] = str(target)
    return hashlib.sha256(
        json.dumps(content, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()


async def previous_operation(ctx, route, key, fingerprint):
    # Caller holds the company write lock, including for replay authorization.
    row = await ctx.session.scalar(
        select(CommandKey).where(
            CommandKey.company_id == ctx.company.id,
            CommandKey.actor_id == ctx.user.id,
            CommandKey.route == route,
            CommandKey.key == key,
        )
    )
    if row and row.request_hash != fingerprint:
        raise AppError("IDEMPOTENCY_CONFLICT", "Bu kalit boshqa so‘rov uchun ishlatilgan", 409)
    return row.operation_id if row else None


def remember(ctx, route, key, fingerprint, operation_id):
    ctx.session.add(
        CommandKey(
            company_id=ctx.company.id,
            actor_id=ctx.user.id,
            route=route,
            key=key,
            request_hash=fingerprint,
            operation_id=operation_id,
        )
    )
