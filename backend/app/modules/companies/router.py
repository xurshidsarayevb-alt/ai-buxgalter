from uuid import UUID

from fastapi import APIRouter, Request
from sqlalchemy import select

from app.common.api import CompanyHeader, Limit, page, paginated
from app.common.responses import success
from app.core.errors import AppError
from app.core.permissions import PERMISSIONS
from app.core.security import now
from app.core.tenant import (
    branch_filter,
    require_all_scope,
    require_branch,
    tenant_transaction,
    user_transaction,
)
from app.modules.auth.router import Claims
from app.modules.companies import service
from app.modules.companies.models import AuditEvent, Branch, Company, Membership
from app.modules.companies.schemas import (
    BranchCreate,
    CompanyCreate,
    CompanyUpdate,
    MembershipCreate,
    MembershipUpdate,
    ScopeUpdate,
)

router = APIRouter(tags=["companies"])


@router.post("/companies", status_code=201)
async def create_company(request: Request, claims: Claims, payload: CompanyCreate):
    result = await service.create_company(request, claims, payload)
    return success(result, request.state.request_id)


@router.get("/companies")
async def companies(request: Request, claims: Claims, limit: Limit = 50, after: UUID | None = None):
    async with user_transaction(request, claims) as (db, user, _):
        query = (
            select(Company)
            .join(Membership, Membership.company_id == Company.id)
            .where(Membership.user_id == user.id, Membership.status == "ACTIVE")
        )
        rows = await page(db, query, Company, limit, after)
        result = paginated(request, rows, limit, service.company_data)
    return result


@router.get("/companies/{company_id}")
async def company(request: Request, claims: Claims, company_id: UUID):
    async with tenant_transaction(request, claims, company_id, "company.read") as ctx:
        result = service.company_data(ctx.company)
        result["scope_mode"] = ctx.membership.scope_mode
        result["branch_ids"] = (
            sorted(map(str, ctx.branch_ids)) if ctx.branch_ids is not None else []
        )
        result["role"] = ctx.membership.role
        result["permissions"] = sorted(PERMISSIONS[ctx.membership.role])
    return success(result, request.state.request_id)


@router.patch("/companies/{company_id}")
async def update_company(
    request: Request, claims: Claims, company_id: UUID, payload: CompanyUpdate
):
    async with tenant_transaction(request, claims, company_id, "company.write", write=True) as ctx:
        if ctx.company.version != payload.version:
            raise AppError("VERSION_CONFLICT", "Ma’lumot yangilangan; qayta yuklang", 409)
        before = {"name": ctx.company.name, "version": ctx.company.version}
        ctx.company.name, ctx.company.version = payload.name, ctx.company.version + 1
        ctx.company.updated_at = now()
        service.audit(
            request,
            ctx,
            "company.updated",
            ctx.company.id,
            before,
            {"name": ctx.company.name, "version": ctx.company.version},
        )
        result = service.company_data(ctx.company)
    return success(result, request.state.request_id)


@router.get("/memberships")
async def memberships(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "members.read") as ctx:
        require_all_scope(ctx)
        rows = await page(
            ctx.session,
            select(Membership).where(Membership.company_id == company_id),
            Membership,
            limit,
            after,
        )
        result = paginated(request, rows, limit, service.membership_data)
    return result


@router.post("/memberships", status_code=201)
async def add_member(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: MembershipCreate
):
    async with tenant_transaction(request, claims, company_id, "members.manage", write=True) as ctx:
        result = await service.add_member(request, ctx, payload)
    return success(result, request.state.request_id)


@router.patch("/memberships/{membership_id}")
async def edit_member(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    membership_id: UUID,
    payload: MembershipUpdate,
):
    async with tenant_transaction(request, claims, company_id, "members.manage", write=True) as ctx:
        result = await service.update_member(request, ctx, membership_id, payload)
    return success(result, request.state.request_id)


def branch_data(branch: Branch):
    return {
        "id": branch.id,
        "company_id": branch.company_id,
        "name": branch.name,
        "address": branch.address,
    }


@router.get("/branches")
async def branches(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "branches.read") as ctx:
        rows = await page(
            ctx.session,
            select(Branch).where(Branch.company_id == company_id, branch_filter(ctx, Branch.id)),
            Branch,
            limit,
            after,
        )
        result = paginated(request, rows, limit, branch_data)
    return result


@router.post("/branches", status_code=201)
async def create_branch(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: BranchCreate
):
    async with tenant_transaction(request, claims, company_id, "branches.write", write=True) as ctx:
        require_all_scope(ctx)
        branch = Branch(company_id=ctx.company.id, **payload.model_dump())
        ctx.session.add(branch)
        await ctx.session.flush()
        service.audit(request, ctx, "branch.created", branch.id, after={"name": branch.name})
        result = branch_data(branch)
    return success(result, request.state.request_id)


@router.get("/branches/{branch_id}")
async def branch(request: Request, claims: Claims, company_id: CompanyHeader, branch_id: UUID):
    async with tenant_transaction(request, claims, company_id, "branches.read") as ctx:
        row = await ctx.session.scalar(
            select(Branch).where(Branch.id == branch_id, Branch.company_id == company_id)
        )
        if not row:
            raise AppError("NOT_FOUND", "Filial topilmadi", 404)
        require_branch(ctx, row.id)
        result = branch_data(row)
    return success(result, request.state.request_id)


@router.get("/audit-events")
async def audit_events(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "audit.read") as ctx:
        require_all_scope(ctx)
        rows = await page(
            ctx.session,
            select(AuditEvent).where(AuditEvent.company_id == company_id),
            AuditEvent,
            limit,
            after,
        )
        result = paginated(
            request,
            rows,
            limit,
            lambda row: {
                "id": row.id,
                "actor_id": row.actor_id,
                "action": row.action,
                "entity_id": row.entity_id,
                "before": row.before,
                "after": row.after,
                "created_at": row.created_at,
                "request_id": row.request_id,
            },
        )
    return result


@router.patch("/memberships/{membership_id}/scope")
async def edit_scope(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    membership_id: UUID,
    payload: ScopeUpdate,
):
    async with tenant_transaction(request, claims, company_id, "members.manage", write=True) as ctx:
        result = await service.update_scope(request, ctx, membership_id, payload)
    return success(result, request.state.request_id)
