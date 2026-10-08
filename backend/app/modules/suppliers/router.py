from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query, Request
from sqlalchemy import or_, select

from app.common.api import CompanyHeader, Limit, page, paginated
from app.common.responses import success
from app.core.errors import AppError
from app.core.tenant import require_all_scope, tenant_transaction
from app.modules.auth.router import Claims
from app.modules.companies.service import audit
from app.modules.customers.models import Party
from app.modules.customers.schemas import CustomerCreate, CustomerUpdate
from app.modules.customers.service import customer_data, require_customer_scope
from app.modules.debts.service import get_party

router = APIRouter(tags=["suppliers"])


@router.get("/suppliers")
async def suppliers(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    q: Annotated[str | None, Query(min_length=1, max_length=160)] = None,
):
    async with tenant_transaction(request, claims, company_id, "suppliers.read") as ctx:
        require_customer_scope(ctx)
        query = select(Party).where(Party.company_id == company_id, Party.is_supplier.is_(True))
        if q:
            query = query.where(or_(Party.name.icontains(q, autoescape=True), Party.phone == q))
        rows = await page(ctx.session, query, Party, limit, after)
        result = paginated(request, rows, limit, lambda row: customer_data(row, ctx))
    return result


@router.get("/suppliers/{supplier_id}")
async def supplier(request: Request, claims: Claims, company_id: CompanyHeader, supplier_id: UUID):
    async with tenant_transaction(request, claims, company_id, "suppliers.read") as ctx:
        require_customer_scope(ctx)
        result = customer_data(await get_party(ctx, supplier_id, "PAYABLE"), ctx)
    return success(result, request.state.request_id)


@router.post("/suppliers", status_code=201)
async def create_supplier(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: CustomerCreate
):
    async with tenant_transaction(
        request, claims, company_id, "suppliers.write", write=True
    ) as ctx:
        require_customer_scope(ctx)
        row = Party(
            company_id=company_id, is_customer=False, is_supplier=True, **payload.model_dump()
        )
        ctx.session.add(row)
        await ctx.session.flush()
        audit(request, ctx, "supplier.created", row.id, after={"name": row.name})
        result = customer_data(row, ctx)
    return success(result, request.state.request_id)


@router.patch("/suppliers/{supplier_id}")
async def update_supplier(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    supplier_id: UUID,
    payload: CustomerUpdate,
):
    async with tenant_transaction(
        request, claims, company_id, "suppliers.write", write=True
    ) as ctx:
        require_all_scope(ctx)
        row = await get_party(ctx, supplier_id, "PAYABLE")
        if row.version != payload.version:
            raise AppError("VERSION_CONFLICT", "Kontragent ma’lumotlari yangilangan", 409)
        fields = payload.model_dump(exclude_unset=True, exclude={"version"})
        before = {key: getattr(row, key) for key in fields}
        for key, value in fields.items():
            setattr(row, key, value)
        row.version += 1
        audit(request, ctx, "supplier.updated", row.id, before, fields)
        result = customer_data(row, ctx)
    return success(result, request.state.request_id)
