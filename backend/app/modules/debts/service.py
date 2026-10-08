from zoneinfo import ZoneInfo

from sqlalchemy import case, func, select

from app.common.idempotency import previous_operation, remember, request_hash
from app.common.money import ZERO, money
from app.core.errors import AppError
from app.core.permissions import require_permission
from app.core.security import now
from app.core.tenant import branch_filter, require_branch
from app.modules.accounting.models import BusinessOperation
from app.modules.cash.service import allowed_accounts, get_account, move_money
from app.modules.companies.models import Branch
from app.modules.companies.service import audit
from app.modules.customers.models import Party
from app.modules.debts.models import Debt, DebtPayment
from app.modules.sales.models import Sale


async def validate_branch(ctx, branch_id):
    require_branch(ctx, branch_id)
    if not await ctx.session.scalar(
        select(Branch.id).where(Branch.company_id == ctx.company.id, Branch.id == branch_id)
    ):
        raise AppError("NOT_FOUND", "Filial topilmadi", 404)


async def get_party(ctx, party_id, kind, *, active=False):
    flag = Party.is_customer if kind == "RECEIVABLE" else Party.is_supplier
    row = await ctx.session.scalar(
        select(Party).where(
            Party.company_id == ctx.company.id, Party.id == party_id, flag.is_(True)
        )
    )
    if not row:
        raise AppError("NOT_FOUND", "Kontragent topilmadi", 404)
    if active and not row.is_active:
        raise AppError("PARTY_INACTIVE", "Kontragent faol emas", 409)
    return row


def debt_filters(ctx):
    filters = [Debt.company_id == ctx.company.id, branch_filter(ctx, Debt.branch_id)]
    if ctx.membership.role == "CASHIER":
        filters.append(
            Debt.sale_id.in_(
                select(Sale.id).where(
                    Sale.company_id == ctx.company.id, Sale.cashier_id == ctx.user.id
                )
            )
        )
    return filters


def debt_query(ctx):
    return select(Debt).where(*debt_filters(ctx))


def settlement_effect():
    return case(
        (DebtPayment.reversal_of_id.is_(None), DebtPayment.amount), else_=-DebtPayment.amount
    )


def remaining_expression():
    paid = (
        select(func.coalesce(func.sum(settlement_effect()), 0))
        .where(DebtPayment.company_id == Debt.company_id, DebtPayment.debt_id == Debt.id)
        .correlate(Debt)
        .scalar_subquery()
    )
    return Debt.original_amount - paid


async def balances(ctx, rows):
    if not rows:
        return {}
    paid = dict(
        (
            await ctx.session.execute(
                select(DebtPayment.debt_id, func.sum(settlement_effect()))
                .where(
                    DebtPayment.company_id == ctx.company.id,
                    DebtPayment.debt_id.in_([row.id for row in rows]),
                )
                .group_by(DebtPayment.debt_id)
            )
        ).all()
    )
    return {row.id: money(row.original_amount - paid.get(row.id, ZERO)) for row in rows}


def debt_document(row):
    result = {
        key: getattr(row, key)
        for key in (
            "id",
            "operation_id",
            "branch_id",
            "party_id",
            "sale_id",
            "expense_id",
            "source_kind",
            "type",
            "due_date",
            "reason",
            "created_at",
        )
    }
    result["original_amount"] = str(money(row.original_amount))
    return result


def debt_data(row, ctx, remaining):
    result = debt_document(row)
    result["remaining_amount"] = str(money(remaining))
    result["settlement_status"] = (
        "PAID" if remaining == 0 else "OPEN" if remaining == row.original_amount else "PARTIAL"
    )
    today = now().astimezone(ZoneInfo(ctx.company.timezone)).date()
    result["is_overdue"] = bool(remaining > 0 and row.due_date and row.due_date < today)
    return result


async def get_debt(ctx, debt_id=None, operation_id=None):
    query = debt_query(ctx)
    query = (
        query.where(Debt.id == debt_id)
        if debt_id
        else query.where(Debt.operation_id == operation_id)
    )
    row = await ctx.session.scalar(query)
    if not row:
        raise AppError("NOT_FOUND", "Qarz topilmadi", 404)
    return row


async def post_opening(request, ctx, payload, key):
    fingerprint = request_hash(payload)
    previous = await previous_operation(ctx, "DEBT_OPENING", key, fingerprint)
    if previous:
        return debt_document(await get_debt(ctx, operation_id=previous)), True
    await validate_branch(ctx, payload.branch_id)
    await get_party(ctx, payload.party_id, payload.type, active=True)
    operation = BusinessOperation(
        company_id=ctx.company.id, actor_id=ctx.user.id, type="DEBT_OPENING"
    )
    ctx.session.add(operation)
    await ctx.session.flush()
    row = Debt(
        company_id=ctx.company.id,
        operation_id=operation.id,
        branch_id=payload.branch_id,
        party_id=payload.party_id,
        type=payload.type,
        original_amount=payload.amount,
        remaining_amount=payload.amount,
        due_date=payload.due_date,
        reason=payload.reason,
        source_kind="OPENING",
    )
    ctx.session.add(row)
    await ctx.session.flush()
    remember(ctx, "DEBT_OPENING", key, fingerprint, operation.id)
    audit(request, ctx, "debt.opening.posted", row.id, after=debt_audit(row, payload.amount))
    return debt_document(row), False


def debt_audit(row, amount):
    return {"type": row.type, "amount": str(amount), "party_id": str(row.party_id)}


def payment_query(ctx):
    return select(DebtPayment).where(
        DebtPayment.company_id == ctx.company.id,
        DebtPayment.debt_id.in_(select(Debt.id).where(*debt_filters(ctx))),
        DebtPayment.account_id.in_(allowed_accounts(ctx)),
    )


async def get_payment(ctx, payment_id=None, operation_id=None):
    query = payment_query(ctx)
    query = (
        query.where(DebtPayment.id == payment_id)
        if payment_id
        else query.where(DebtPayment.operation_id == operation_id)
    )
    row = await ctx.session.scalar(query)
    if not row:
        raise AppError("NOT_FOUND", "Qarz to‘lovi topilmadi", 404)
    return row


def payment_data(row):
    result = {
        key: getattr(row, key)
        for key in (
            "id",
            "operation_id",
            "debt_id",
            "account_id",
            "reversal_of_id",
            "direction",
            "reason",
            "created_at",
        )
    }
    result.update(amount=str(money(row.amount)), remaining_after=str(money(row.remaining_after)))
    return result


async def post_payment(request, ctx, debt_id, payload, key):
    debt = await get_debt(ctx, debt_id)
    if debt.type == "PAYABLE":
        require_permission(ctx.membership.role, "debts.pay")
    fingerprint = request_hash(payload, debt_id)
    previous = await previous_operation(ctx, "DEBT_PAYMENT", key, fingerprint)
    if previous:
        return payment_data(await get_payment(ctx, operation_id=previous)), True
    remaining = (await balances(ctx, [debt]))[debt.id]
    if payload.amount > remaining:
        raise AppError("DEBT_OVERPAYMENT", "To‘lov qolgan qarzdan katta", 409)
    account = await get_account(ctx, payload.account_id, active=True, lock=True)
    if account.branch_id is not None and account.branch_id != debt.branch_id:
        raise AppError("BRANCH_MISMATCH", "Hisob qarz filialiga tegishli bo‘lsin", 422)
    direction = "IN" if debt.type == "RECEIVABLE" else "OUT"
    operation = BusinessOperation(
        company_id=ctx.company.id, actor_id=ctx.user.id, type="DEBT_PAYMENT"
    )
    ctx.session.add(operation)
    await ctx.session.flush()
    move_money(ctx, account, operation.id, direction, payload.amount, "DEBT_PAYMENT")
    row = DebtPayment(
        company_id=ctx.company.id,
        operation_id=operation.id,
        debt_id=debt.id,
        account_id=account.id,
        amount=payload.amount,
        direction=direction,
        remaining_after=money(remaining - payload.amount),
        reason=payload.reason,
    )
    ctx.session.add(row)
    await ctx.session.flush()
    remember(ctx, "DEBT_PAYMENT", key, fingerprint, operation.id)
    audit(
        request,
        ctx,
        "debt.payment.posted",
        row.id,
        after={"debt_id": str(debt.id), "amount": str(row.amount)},
    )
    return payment_data(row), False


async def reverse_payment(request, ctx, payment_id, payload, key):
    original = await get_payment(ctx, payment_id)
    fingerprint = request_hash(payload, payment_id)
    previous = await previous_operation(ctx, "DEBT_PAYMENT_REVERSE", key, fingerprint)
    if previous:
        return payment_data(await get_payment(ctx, operation_id=previous)), True
    if original.reversal_of_id is not None or await ctx.session.scalar(
        select(DebtPayment.id).where(
            DebtPayment.company_id == ctx.company.id, DebtPayment.reversal_of_id == payment_id
        )
    ):
        raise AppError("ALREADY_REVERSED", "Faqat asl, qaytarilmagan to‘lov bekor qilinadi", 409)
    debt = await get_debt(ctx, original.debt_id)
    remaining = (await balances(ctx, [debt]))[debt.id]
    account = await get_account(ctx, original.account_id, active=True, lock=True)
    direction = "OUT" if original.direction == "IN" else "IN"
    operation = BusinessOperation(
        company_id=ctx.company.id, actor_id=ctx.user.id, type="DEBT_PAYMENT_REVERSE"
    )
    ctx.session.add(operation)
    await ctx.session.flush()
    move_money(ctx, account, operation.id, direction, original.amount, "DEBT_PAYMENT_REVERSAL")
    row = DebtPayment(
        company_id=ctx.company.id,
        operation_id=operation.id,
        debt_id=debt.id,
        account_id=account.id,
        amount=original.amount,
        direction=direction,
        remaining_after=money(remaining + original.amount),
        reason=payload.reason,
        reversal_of_id=original.id,
    )
    ctx.session.add(row)
    await ctx.session.flush()
    remember(ctx, "DEBT_PAYMENT_REVERSE", key, fingerprint, operation.id)
    audit(
        request,
        ctx,
        "debt.payment.reversed",
        row.id,
        after={"original_id": str(original.id), "reason": payload.reason},
    )
    return payment_data(row), False
