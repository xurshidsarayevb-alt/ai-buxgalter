from datetime import date
from uuid import UUID

from fastapi import APIRouter, Request
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.common.api import CompanyHeader, IdempotencyKey, Limit, page, paginated
from app.common.responses import success
from app.core.errors import AppError
from app.core.tenant import require_all_scope, tenant_transaction
from app.modules.auth.router import Claims
from app.modules.companies.service import audit
from app.modules.customers.service import require_customer_scope
from app.modules.expenses import service
from app.modules.expenses.models import Expense, ExpenseCategory
from app.modules.expenses.schemas import CategoryCreate, CategoryUpdate, ExpenseCreate

router = APIRouter(tags=["expenses"])
DEFAULT_CATEGORIES = (
    "Ijara",
    "Transport",
    "Oylik",
    "Kommunal",
    "Reklama",
    "Soliq",
    "Tovar",
    "Xizmat",
    "Boshqa",
)


@router.get("/expense-categories")
async def categories(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "expenses.read") as ctx:
        require_customer_scope(ctx)
        rows = await page(
            ctx.session,
            select(ExpenseCategory).where(ExpenseCategory.company_id == company_id),
            ExpenseCategory,
            limit,
            after,
        )
        result = paginated(request, rows, limit, service.category_data)
    return result


@router.post("/expense-categories", status_code=201)
async def create_category(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: CategoryCreate
):
    async with tenant_transaction(request, claims, company_id, "expenses.write", write=True) as ctx:
        require_all_scope(ctx)
        row = ExpenseCategory(company_id=company_id, name=payload.name)
        ctx.session.add(row)
        try:
            await ctx.session.flush()
        except IntegrityError:
            raise AppError("CATEGORY_EXISTS", "Kategoriya allaqachon bor", 409) from None
        audit(request, ctx, "expense.category.created", row.id, after={"name": row.name})
        result = service.category_data(row)
    return success(result, request.state.request_id)


@router.post("/expense-categories/defaults")
async def defaults(request: Request, claims: Claims, company_id: CompanyHeader):
    async with tenant_transaction(request, claims, company_id, "expenses.write", write=True) as ctx:
        require_all_scope(ctx)
        existing = set(
            await ctx.session.scalars(
                select(ExpenseCategory.name).where(ExpenseCategory.company_id == company_id)
            )
        )
        created = []
        for name in DEFAULT_CATEGORIES:
            if name not in existing:
                row = ExpenseCategory(company_id=company_id, name=name)
                ctx.session.add(row)
                await ctx.session.flush()
                audit(request, ctx, "expense.category.created", row.id, after={"name": row.name})
                created.append(service.category_data(row))
    return success(created, request.state.request_id)


@router.patch("/expense-categories/{category_id}")
async def update_category(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    category_id: UUID,
    payload: CategoryUpdate,
):
    async with tenant_transaction(request, claims, company_id, "expenses.write", write=True) as ctx:
        require_all_scope(ctx)
        row = await service.get_category(ctx, category_id)
        if row.version != payload.version:
            raise AppError("VERSION_CONFLICT", "Kategoriya ma’lumotlari yangilangan", 409)
        before = {"name": row.name, "is_active": row.is_active}
        row.name, row.is_active = payload.name, payload.is_active
        row.version += 1
        try:
            await ctx.session.flush()
        except IntegrityError:
            raise AppError("CATEGORY_EXISTS", "Kategoriya allaqachon bor", 409) from None
        audit(
            request,
            ctx,
            "expense.category.updated",
            row.id,
            before,
            {"name": row.name, "is_active": row.is_active},
        )
        result = service.category_data(row)
    return success(result, request.state.request_id)


@router.get("/expenses")
async def expenses(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    branch_id: UUID | None = None,
    category_id: UUID | None = None,
    date_from: date | None = None,
    date_to: date | None = None,
):
    async with tenant_transaction(request, claims, company_id, "expenses.read") as ctx:
        query = service.expense_query(ctx)
        if branch_id:
            query = query.where(Expense.branch_id == branch_id)
        if category_id:
            query = query.where(Expense.category_id == category_id)
        if date_from:
            query = query.where(Expense.date >= date_from)
        if date_to:
            query = query.where(Expense.date <= date_to)
        rows = await page(ctx.session, query, Expense, limit, after)
        result = paginated(request, rows, limit, service.expense_header)
    return result


@router.get("/expenses/{expense_id}")
async def expense(request: Request, claims: Claims, company_id: CompanyHeader, expense_id: UUID):
    async with tenant_transaction(request, claims, company_id, "expenses.read") as ctx:
        result = await service.expense_data(ctx, await service.get_expense(ctx, expense_id))
    return success(result, request.state.request_id)


@router.post("/expenses", status_code=201)
async def post_expense(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: ExpenseCreate,
    key: IdempotencyKey,
):
    async with tenant_transaction(request, claims, company_id, "expenses.write", write=True) as ctx:
        data, replayed = await service.post_expense(request, ctx, payload, key)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
    return result
