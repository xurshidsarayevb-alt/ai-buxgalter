from sqlalchemy import select

from app.common.idempotency import previous_operation, remember, request_hash
from app.common.money import money
from app.core.errors import AppError
from app.core.tenant import branch_filter, require_branch
from app.modules.accounting.models import BusinessOperation
from app.modules.cash.models import AccountTransfer, FinancialAccount, MoneyTransaction
from app.modules.companies.models import Branch, Membership
from app.modules.companies.service import audit


def account_scope(ctx):
    filters = [
        FinancialAccount.company_id == ctx.company.id,
        branch_filter(ctx, FinancialAccount.branch_id),
    ]
    if ctx.membership.role == "CASHIER":
        filters.append(FinancialAccount.cashier_membership_id == ctx.membership.id)
    return filters


def allowed_accounts(ctx):
    return select(FinancialAccount.id).where(*account_scope(ctx))


async def get_account(ctx, account_id, *, active=False, lock=False):
    query = select(FinancialAccount).where(FinancialAccount.id == account_id, *account_scope(ctx))
    if lock:
        query = query.with_for_update()
    row = await ctx.session.scalar(query)
    if not row:
        raise AppError("NOT_FOUND", "Hisob topilmadi", 404)
    if active and not row.is_active:
        raise AppError("ACCOUNT_INACTIVE", "Moliyaviy hisob faol emas", 409)
    return row


async def lock_accounts(ctx, ids, *, active=True):
    result = {}
    for account_id in sorted(set(ids), key=str):
        result[account_id] = await get_account(ctx, account_id, active=active, lock=True)
    return result


def account_data(row):
    data = {
        key: getattr(row, key)
        for key in (
            "id",
            "name",
            "type",
            "currency",
            "branch_id",
            "cashier_membership_id",
            "is_active",
            "version",
            "created_at",
        )
    }
    data.update(
        opening_balance=str(money(row.opening_balance)),
        current_balance=str(money(row.current_balance)),
    )
    return data


def transaction_data(row):
    data = {
        key: getattr(row, key)
        for key in ("id", "operation_id", "account_id", "direction", "kind", "created_at")
    }
    data["amount"] = str(money(row.amount))
    return data


def transfer_data(row):
    data = {
        key: getattr(row, key)
        for key in (
            "id",
            "operation_id",
            "from_account_id",
            "to_account_id",
            "reason",
            "created_at",
        )
    }
    data["amount"] = str(money(row.amount))
    return data


async def validate_account_owner(ctx, branch_id, membership_id):
    if branch_id:
        if not await ctx.session.scalar(
            select(Branch.id).where(Branch.company_id == ctx.company.id, Branch.id == branch_id)
        ):
            raise AppError("NOT_FOUND", "Filial topilmadi", 404)
        require_branch(ctx, branch_id)
    elif ctx.branch_ids is not None:
        raise AppError("FORBIDDEN", "Umumiy hisob uchun barcha filial vakolati kerak", 403)
    if membership_id:
        if branch_id is None:
            raise AppError(
                "CASHIER_BRANCH_REQUIRED", "Kassir hisobi filialga tegishli bo‘lsin", 422
            )
        member = await ctx.session.scalar(
            select(Membership).where(
                Membership.company_id == ctx.company.id,
                Membership.id == membership_id,
                Membership.status == "ACTIVE",
                Membership.role == "CASHIER",
            )
        )
        if not member:
            raise AppError("NOT_FOUND", "Faol kassir a’zoligi topilmadi", 404)


def move_money(ctx, account, operation_id, direction, amount, kind):
    change = amount if direction == "IN" else -amount
    balance = money(account.current_balance + change)
    if balance < 0:
        raise AppError("INSUFFICIENT_FUNDS", "Hisobda mablag‘ yetarli emas", 409)
    account.current_balance = balance
    account.version += 1
    row = MoneyTransaction(
        company_id=ctx.company.id,
        operation_id=operation_id,
        account_id=account.id,
        direction=direction,
        amount=amount,
        kind=kind,
    )
    ctx.session.add(row)
    return row


async def post_opening(request, ctx, account_id, payload, key):
    fingerprint = request_hash(payload, account_id)
    operation_id = await previous_operation(ctx, "ACCOUNT_OPENING", key, fingerprint)
    if operation_id:
        await get_account(ctx, account_id)
        row = await ctx.session.scalar(
            select(MoneyTransaction).where(
                MoneyTransaction.company_id == ctx.company.id,
                MoneyTransaction.operation_id == operation_id,
            )
        )
        return transaction_data(row), True
    account = await get_account(ctx, account_id, active=True, lock=True)
    if await ctx.session.scalar(
        select(MoneyTransaction.id)
        .where(
            MoneyTransaction.company_id == ctx.company.id, MoneyTransaction.account_id == account.id
        )
        .limit(1)
    ):
        raise AppError("OPENING_EXISTS", "Hisobda harakat allaqachon mavjud", 409)
    operation = BusinessOperation(
        company_id=ctx.company.id, actor_id=ctx.user.id, type="ACCOUNT_OPENING"
    )
    ctx.session.add(operation)
    await ctx.session.flush()
    row = move_money(ctx, account, operation.id, "IN", payload.amount, "OPENING")
    account.opening_balance = payload.amount
    remember(ctx, "ACCOUNT_OPENING", key, fingerprint, operation.id)
    audit(
        request,
        ctx,
        "cash.opening.posted",
        account.id,
        after={
            "operation_id": str(operation.id),
            "amount": str(payload.amount),
            "reason": payload.reason,
        },
    )
    await ctx.session.flush()
    return transaction_data(row), False


async def post_transfer(request, ctx, payload, key):
    fingerprint = request_hash(payload)
    operation_id = await previous_operation(ctx, "ACCOUNT_TRANSFER", key, fingerprint)
    if operation_id:
        row = await ctx.session.scalar(
            select(AccountTransfer).where(
                AccountTransfer.company_id == ctx.company.id,
                AccountTransfer.operation_id == operation_id,
            )
        )
        await get_account(ctx, row.from_account_id)
        await get_account(ctx, row.to_account_id)
        return transfer_data(row), True
    accounts = await lock_accounts(ctx, [payload.from_account_id, payload.to_account_id])
    source, destination = accounts[payload.from_account_id], accounts[payload.to_account_id]
    if source.currency != destination.currency:
        raise AppError("CURRENCY_MISMATCH", "Hisob valyutalari mos emas", 422)
    operation = BusinessOperation(
        company_id=ctx.company.id, actor_id=ctx.user.id, type="ACCOUNT_TRANSFER"
    )
    ctx.session.add(operation)
    await ctx.session.flush()
    move_money(ctx, source, operation.id, "OUT", payload.amount, "TRANSFER")
    move_money(ctx, destination, operation.id, "IN", payload.amount, "TRANSFER")
    row = AccountTransfer(
        company_id=ctx.company.id, operation_id=operation.id, **payload.model_dump()
    )
    ctx.session.add(row)
    await ctx.session.flush()
    remember(ctx, "ACCOUNT_TRANSFER", key, fingerprint, operation.id)
    audit(
        request,
        ctx,
        "cash.transfer.posted",
        row.id,
        after={"operation_id": str(operation.id), "amount": str(payload.amount)},
    )
    return transfer_data(row), False
