from uuid import UUID
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Request
from sqlalchemy import select

from app.common.api import CompanyHeader, Limit, page, paginated
from app.common.responses import success
from app.core.errors import AppError
from app.core.security import now
from app.core.tenant import tenant_transaction
from app.modules.auth.router import Claims
from app.modules.debts.models import Debt
from app.modules.sales.models import Sale
from app.modules.sales.service import visible_sale_filters

router = APIRouter(tags=["debts"])


def debt_query(ctx):
    return (
        select(Debt)
        .join(Sale, (Sale.company_id == Debt.company_id) & (Sale.id == Debt.sale_id))
        .where(Debt.company_id == ctx.company.id, *visible_sale_filters(ctx))
    )


def debt_data(row, ctx):
    data = {
        key: getattr(row, key)
        for key in (
            "id",
            "operation_id",
            "party_id",
            "sale_id",
            "type",
            "due_date",
            "settlement_status",
            "created_at",
        )
    }
    data.update(
        original_amount=str(row.original_amount), remaining_amount=str(row.remaining_amount)
    )
    today = now().astimezone(ZoneInfo(ctx.company.timezone)).date()
    data["is_overdue"] = bool(row.remaining_amount > 0 and row.due_date and row.due_date < today)
    return data


@router.get("/debts")
async def debts(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    party_id: UUID | None = None,
    overdue: bool = False,
):
    async with tenant_transaction(request, claims, company_id, "debts.read") as ctx:
        query = debt_query(ctx)
        if party_id:
            query = query.where(Debt.party_id == party_id)
        if overdue:
            query = query.where(
                Debt.remaining_amount > 0,
                Debt.due_date < now().astimezone(ZoneInfo(ctx.company.timezone)).date(),
            )
        rows = await page(ctx.session, query, Debt, limit, after)
        result = paginated(request, rows, limit, lambda row: debt_data(row, ctx))
    return result


@router.get("/debts/{debt_id}")
async def debt(request: Request, claims: Claims, company_id: CompanyHeader, debt_id: UUID):
    async with tenant_transaction(request, claims, company_id, "debts.read") as ctx:
        row = await ctx.session.scalar(debt_query(ctx).where(Debt.id == debt_id))
        if not row:
            raise AppError("NOT_FOUND", "Qarz topilmadi", 404)
        result = debt_data(row, ctx)
    return success(result, request.state.request_id)
