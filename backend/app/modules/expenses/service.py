from zoneinfo import ZoneInfo

from sqlalchemy import or_, select

from app.common.idempotency import previous_operation, remember, request_hash
from app.common.money import money
from app.core.errors import AppError
from app.core.security import now
from app.core.tenant import branch_filter
from app.modules.accounting.models import BusinessOperation
from app.modules.cash.service import allowed_accounts, get_account, move_money
from app.modules.companies.service import audit
from app.modules.debts.models import Debt
from app.modules.debts.service import get_party, validate_branch
from app.modules.expenses.models import Expense, ExpenseCategory


def category_data(row):
    return {key: getattr(row, key) for key in ("id", "name", "is_active", "version", "created_at")}


async def get_category(ctx, category_id, *, active=False):
    row = await ctx.session.scalar(
        select(ExpenseCategory).where(
            ExpenseCategory.company_id == ctx.company.id, ExpenseCategory.id == category_id
        )
    )
    if not row:
        raise AppError("NOT_FOUND", "Xarajat kategoriyasi topilmadi", 404)
    if active and not row.is_active:
        raise AppError("CATEGORY_INACTIVE", "Xarajat kategoriyasi faol emas", 409)
    return row


def expense_query(ctx):
    return select(Expense).where(
        Expense.company_id == ctx.company.id,
        branch_filter(ctx, Expense.branch_id),
        or_(
            Expense.payment_account_id.is_(None),
            Expense.payment_account_id.in_(allowed_accounts(ctx)),
        ),
    )


async def get_expense(ctx, expense_id=None, operation_id=None):
    query = expense_query(ctx)
    query = (
        query.where(Expense.id == expense_id)
        if expense_id
        else query.where(Expense.operation_id == operation_id)
    )
    row = await ctx.session.scalar(query)
    if not row:
        raise AppError("NOT_FOUND", "Xarajat topilmadi", 404)
    return row


def expense_header(row):
    result = {
        key: getattr(row, key)
        for key in (
            "id",
            "operation_id",
            "branch_id",
            "category_id",
            "payment_account_id",
            "supplier_id",
            "description",
            "date",
            "created_at",
        )
    }
    result.update(
        {key: str(money(getattr(row, key))) for key in ("amount", "paid_amount", "debt_amount")}
    )
    result["status"] = "POSTED"
    return result


async def expense_data(ctx, row):
    result = expense_header(row)
    result["debt_id"] = await ctx.session.scalar(
        select(Debt.id).where(Debt.company_id == ctx.company.id, Debt.expense_id == row.id)
    )
    return result


async def post_expense(request, ctx, payload, key):
    fingerprint = request_hash(payload)
    previous = await previous_operation(ctx, "EXPENSE_CREATE", key, fingerprint)
    if previous:
        return await expense_data(ctx, await get_expense(ctx, operation_id=previous)), True
    today = now().astimezone(ZoneInfo(ctx.company.timezone)).date()
    if payload.date is not None and payload.date != today:
        raise AppError("BACKDATING_DISABLED", "Xarajat joriy sana bilan yoziladi", 422)
    await validate_branch(ctx, payload.branch_id)
    await get_category(ctx, payload.category_id, active=True)
    if payload.supplier_id:
        await get_party(ctx, payload.supplier_id, "PAYABLE", active=True)
    account = None
    if payload.payment_account_id:
        account = await get_account(ctx, payload.payment_account_id, active=True, lock=True)
        if account.branch_id is not None and account.branch_id != payload.branch_id:
            raise AppError("BRANCH_MISMATCH", "Hisob xarajat filialiga tegishli bo‘lsin", 422)
    operation = BusinessOperation(company_id=ctx.company.id, actor_id=ctx.user.id, type="EXPENSE")
    ctx.session.add(operation)
    await ctx.session.flush()
    if account:
        move_money(ctx, account, operation.id, "OUT", payload.paid_amount, "EXPENSE")
    debt_amount = money(payload.amount - payload.paid_amount)
    row = Expense(
        company_id=ctx.company.id,
        operation_id=operation.id,
        branch_id=payload.branch_id,
        category_id=payload.category_id,
        supplier_id=payload.supplier_id,
        payment_account_id=payload.payment_account_id,
        amount=payload.amount,
        paid_amount=payload.paid_amount,
        debt_amount=debt_amount,
        description=payload.description,
        date=today,
    )
    ctx.session.add(row)
    await ctx.session.flush()
    if debt_amount:
        ctx.session.add(
            Debt(
                company_id=ctx.company.id,
                operation_id=operation.id,
                branch_id=payload.branch_id,
                party_id=payload.supplier_id,
                expense_id=row.id,
                type="PAYABLE",
                source_kind="EXPENSE",
                original_amount=debt_amount,
                remaining_amount=debt_amount,
                due_date=payload.due_date,
            )
        )
    remember(ctx, "EXPENSE_CREATE", key, fingerprint, operation.id)
    audit(
        request,
        ctx,
        "expense.posted",
        row.id,
        after={"amount": str(row.amount), "paid_amount": str(row.paid_amount)},
    )
    await ctx.session.flush()
    return await expense_data(ctx, row), False
