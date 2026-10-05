from uuid import UUID

from fastapi import APIRouter, Request
from sqlalchemy import select

from app.common.api import CompanyHeader, IdempotencyKey, Limit, page, paginated
from app.common.responses import success
from app.core.tenant import tenant_transaction
from app.modules.auth.router import Claims
from app.modules.sales.models import Sale
from app.modules.sales.schemas import SaleCreate
from app.modules.sales.service import (
    get_sale,
    post_sale,
    sale_data,
    sale_header,
    visible_sale_filters,
)

router = APIRouter(tags=["sales"])


@router.post("/sales", status_code=201)
async def create_sale(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: SaleCreate,
    key: IdempotencyKey,
):
    async with tenant_transaction(request, claims, company_id, "sales.create", write=True) as ctx:
        data, replayed = await post_sale(request, ctx, payload, key)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
    return result


@router.get("/sales")
async def sales(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    branch_id: UUID | None = None,
    customer_id: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "sales.read") as ctx:
        query = select(Sale).where(*visible_sale_filters(ctx))
        if branch_id:
            query = query.where(Sale.branch_id == branch_id)
        if customer_id:
            query = query.where(Sale.customer_id == customer_id)
        rows = await page(ctx.session, query, Sale, limit, after)
        result = paginated(request, rows, limit, lambda row: sale_header(row, ctx))
    return result


@router.get("/sales/{sale_id}")
async def sale(request: Request, claims: Claims, company_id: CompanyHeader, sale_id: UUID):
    async with tenant_transaction(request, claims, company_id, "sales.read") as ctx:
        result = await sale_data(ctx, await get_sale(ctx, sale_id))
    return success(result, request.state.request_id)
