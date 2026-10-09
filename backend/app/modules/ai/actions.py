"""Prepare immutable proposals; only explicit confirmation enters posting services."""

import hashlib
import hmac
import json
from datetime import timedelta
from uuid import UUID
from zoneinfo import ZoneInfo

from sqlalchemy import select

from app.common.idempotency import canonical, request_hash
from app.core.errors import AppError
from app.core.permissions import PERMISSIONS, require_permission
from app.core.security import now
from app.modules.ai.models import AIAction, AIConversation
from app.modules.ai.schemas import DebtProposal, ExpenseProposal
from app.modules.cash.service import get_account
from app.modules.companies.models import Branch
from app.modules.companies.service import audit
from app.modules.debts import service as debts
from app.modules.expenses import service as expenses


def digest(value):
    return hashlib.sha256(
        json.dumps(canonical(value), sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()


def scope_hash(ctx):
    return digest(
        dict(
            company=str(ctx.company.id),
            user=str(ctx.user.id),
            role=ctx.membership.role,
            permissions=sorted(PERMISSIONS[ctx.membership.role]),
            branches=sorted(map(str, ctx.branch_ids)) if ctx.branch_ids is not None else "ALL",
        )
    )


def check_scope(ctx, row):
    if not hmac.compare_digest(row.scope_hash, scope_hash(ctx)):
        raise AppError("AI_SCOPE_CHANGED", "Vakolat o‘zgargan; yangi taklif yarating", 409)


async def conversation(ctx, conversation_id):
    row = await ctx.session.scalar(
        select(AIConversation).where(
            AIConversation.id == conversation_id,
            AIConversation.company_id == ctx.company.id,
            AIConversation.user_id == ctx.user.id,
        )
    )
    if not row:
        raise AppError("NOT_FOUND", "Suhbat topilmadi", 404)
    return row


async def preview(ctx, command):
    """Validation without creating or simulating any financial entry."""
    require_permission(ctx.membership.role, "ai.propose")
    p = command.payload
    permission = "debts.opening" if command.kind == "DEBT_OPENING" else "expenses.write"
    require_permission(ctx.membership.role, permission)
    await debts.validate_branch(ctx, p.branch_id)
    branch = await ctx.session.get(Branch, p.branch_id)
    versions = {"branch": {"id": str(branch.id), "name": branch.name}}
    details = {"kind": command.kind, "branch": branch.name, "currency": ctx.company.currency}
    if command.kind == "DEBT_OPENING":
        party = await debts.get_party(ctx, p.party_id, p.type, active=True)
        versions["party"] = {"id": str(party.id), "version": party.version}
        details.update(party=party.name, type=p.type, amount=p.amount, due_date=p.due_date)
    else:
        today = now().astimezone(ZoneInfo(ctx.company.timezone)).date()
        if p.date is not None and p.date != today:
            raise AppError("BACKDATING_DISABLED", "Xarajat joriy sana bilan yoziladi", 422)
        command = command.model_copy(update={"payload": p.model_copy(update={"date": today})})
        category = await expenses.get_category(ctx, p.category_id, active=True)
        versions["category"] = {"id": str(category.id), "version": category.version}
        details.update(
            category=category.name,
            amount=p.amount,
            paid_amount=p.paid_amount,
            debt_amount=p.amount - p.paid_amount,
            date=today,
            description=p.description,
        )
        if p.supplier_id:
            party = await debts.get_party(ctx, p.supplier_id, "PAYABLE", active=True)
            versions["party"] = {"id": str(party.id), "version": party.version}
            details["supplier"] = party.name
        if p.payment_account_id:
            account = await get_account(ctx, p.payment_account_id, active=True)
            if account.branch_id is not None and account.branch_id != p.branch_id:
                raise AppError("BRANCH_MISMATCH", "Hisob xarajat filialiga tegishli bo‘lsin", 422)
            if account.current_balance < p.paid_amount:
                raise AppError("INSUFFICIENT_FUNDS", "Hisobda yetarli mablag‘ yo‘q", 409)
            versions["account"] = {"id": str(account.id), "version": account.version}
            details["account"] = account.name
    return command, canonical(versions), canonical(details)


def action_data(row):
    return {
        key: getattr(row, key)
        for key in (
            "id",
            "conversation_id",
            "kind",
            "payload",
            "preview",
            "payload_hash",
            "status",
            "result",
            "expires_at",
            "created_at",
        )
    }


async def get_action(ctx, action_id):
    row = await ctx.session.scalar(
        select(AIAction).where(
            AIAction.id == action_id,
            AIAction.company_id == ctx.company.id,
            AIAction.user_id == ctx.user.id,
        )
    )
    if not row:
        raise AppError("NOT_FOUND", "Taklif topilmadi", 404)
    check_scope(ctx, row)
    return row


async def propose(request, ctx, payload):
    previous = await ctx.session.scalar(
        select(AIAction).where(
            AIAction.company_id == ctx.company.id,
            AIAction.user_id == ctx.user.id,
            AIAction.client_action_id == payload.client_action_id,
        )
    )
    fingerprint = request_hash(payload)
    if previous:
        check_scope(ctx, previous)
        if previous.request_hash != fingerprint:
            raise AppError("IDEMPOTENCY_CONFLICT", "Taklif kaliti avval ishlatilgan", 409)
        return previous, True
    if payload.conversation_id:
        await conversation(ctx, payload.conversation_id)
    command, versions, details = await preview(ctx, payload.command)
    body = canonical(command.model_dump())
    row = AIAction(
        company_id=ctx.company.id,
        user_id=ctx.user.id,
        conversation_id=payload.conversation_id,
        client_action_id=payload.client_action_id,
        kind=command.kind,
        payload=body["payload"],
        preview=details,
        resource_versions=versions,
        payload_hash=digest({"command": body, "versions": versions, "preview": details}),
        request_hash=fingerprint,
        scope_hash=scope_hash(ctx),
        expires_at=now() + timedelta(minutes=10),
    )
    ctx.session.add(row)
    await ctx.session.flush()
    audit(request, ctx, "ai.action.proposed", row.id, after={"kind": row.kind})
    return row, False


async def confirm(request, ctx, action_id, payload):
    row = await get_action(ctx, action_id)
    if not hmac.compare_digest(row.payload_hash, payload.payload_hash):
        raise AppError("AI_HASH_MISMATCH", "Taklif mazmuni mos kelmadi", 409)
    if row.status == "EXECUTED":
        return action_data(row), True
    if row.status != "PENDING" or row.expires_at <= now():
        raise AppError("AI_ACTION_CLOSED", "Taklif muddati tugagan yoki bekor qilingan", 409)
    schema = DebtProposal if row.kind == "DEBT_OPENING" else ExpenseProposal
    command = schema.model_validate({"kind": row.kind, "payload": row.payload})
    command, versions, details = await preview(ctx, command)
    current_hash = digest(
        {"command": command.model_dump(), "versions": versions, "preview": details}
    )
    if not hmac.compare_digest(current_hash, row.payload_hash):
        raise AppError("AI_ACTION_STALE", "Ma’lumot o‘zgargan; yangi taklif yarating", 409)
    post = debts.post_opening if row.kind == "DEBT_OPENING" else expenses.post_expense
    result, _ = await post(request, ctx, command.payload, "ai_action_" + row.id.hex)
    row.status, row.operation_id, row.result = (
        "EXECUTED",
        UUID(str(result["operation_id"])),
        canonical(result),
    )
    audit(
        request, ctx, "ai.action.confirmed", row.id, after={"operation_id": str(row.operation_id)}
    )
    await ctx.session.flush()
    return action_data(row), False


async def cancel(request, ctx, action_id):
    row = await get_action(ctx, action_id)
    if row.status == "EXECUTED":
        raise AppError("AI_ACTION_CLOSED", "Bajarilgan taklif bekor qilinmaydi", 409)
    if row.status != "CANCELLED":
        row.status = "CANCELLED"
        audit(request, ctx, "ai.action.cancelled", row.id)
    return action_data(row)
