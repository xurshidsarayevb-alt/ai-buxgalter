from uuid import uuid4

from fastapi import Request
from sqlalchemy import delete, func, select
from sqlalchemy.exc import IntegrityError

from app.core.errors import AppError
from app.core.tenant import TenantContext, set_context, user_transaction
from app.modules.auth.models import User
from app.modules.companies.models import AuditEvent, Branch, Company, Membership, MembershipScope
from app.modules.companies.schemas import CompanyCreate, MembershipCreate, MembershipUpdate


def company_data(company: Company) -> dict:
    return {
        name: getattr(company, name)
        for name in (
            "id",
            "name",
            "legal_name",
            "tin",
            "address",
            "phone",
            "email",
            "currency",
            "timezone",
            "version",
            "created_at",
            "updated_at",
        )
    }


def membership_data(member: Membership) -> dict:
    return {
        name: getattr(member, name)
        for name in ("id", "company_id", "user_id", "role", "status", "scope_mode")
    }


def audit(
    request: Request,
    ctx: TenantContext,
    action: str,
    entity_id,
    before: dict | None = None,
    after: dict | None = None,
) -> None:
    ctx.session.add(
        AuditEvent(
            company_id=ctx.company.id,
            actor_id=ctx.user.id,
            membership_id=ctx.membership.id,
            action=action,
            entity_id=entity_id,
            before=before,
            after=after,
            request_id=request.state.request_id,
            ip=request.client.host if request.client else "unknown",
        )
    )


async def create_company(request: Request, claims: dict, payload: CompanyCreate) -> dict:
    async with user_transaction(request, claims) as (db, user, _):
        company_id = uuid4()
        await set_context(db, "app.company_id", company_id)
        company = Company(id=company_id, created_by=user.id, **payload.model_dump())
        db.add(company)
        await db.flush()
        member = Membership(company_id=company.id, user_id=user.id, role="OWNER")
        db.add(member)
        await db.flush()
        audit(
            request,
            TenantContext(db, user, company, member),
            "company.created",
            company.id,
            after={"name": company.name},
        )
        result = company_data(company)
    return result


async def add_member(request: Request, ctx: TenantContext, payload: MembershipCreate) -> dict:
    user = await ctx.session.get(User, payload.user_id)
    if not user or not user.is_active:
        raise AppError("NOT_FOUND", "Faol foydalanuvchi topilmadi", 404)
    member = Membership(
        company_id=ctx.company.id,
        user_id=user.id,
        role=payload.role.value,
        scope_mode="ASSIGNED" if payload.role in {"CASHIER", "WAREHOUSE_MANAGER"} else "ALL",
    )
    ctx.session.add(member)
    try:
        await ctx.session.flush()
    except IntegrityError:
        raise AppError(
            "MEMBERSHIP_EXISTS", "Foydalanuvchi kompaniyaga allaqachon qo‘shilgan", 409
        ) from None
    audit(
        request,
        ctx,
        "membership.created",
        member.id,
        after={"role": member.role, "user_id": str(member.user_id)},
    )
    return membership_data(member)


async def update_member(
    request: Request, ctx: TenantContext, member_id, payload: MembershipUpdate
) -> dict:
    member = await ctx.session.scalar(
        select(Membership).where(
            Membership.id == member_id, Membership.company_id == ctx.company.id
        )
    )
    if not member:
        raise AppError("NOT_FOUND", "A’zolik topilmadi", 404)
    if (
        member.role == "OWNER"
        and member.status == "ACTIVE"
        and (payload.role != "OWNER" or payload.status != "ACTIVE")
    ):
        owners = await ctx.session.scalar(
            select(func.count())
            .select_from(Membership)
            .where(
                Membership.company_id == ctx.company.id,
                Membership.role == "OWNER",
                Membership.status == "ACTIVE",
            )
        )
        if owners <= 1:
            raise AppError("LAST_OWNER", "Oxirgi faol OWNERni olib tashlab bo‘lmaydi", 409)
    before = {"role": member.role, "status": member.status}
    if payload.role == "OWNER":
        member.scope_mode = "ALL"
        await ctx.session.execute(
            delete(MembershipScope).where(
                MembershipScope.company_id == ctx.company.id,
                MembershipScope.membership_id == member.id,
            )
        )
    member.role, member.status = payload.role.value, payload.status
    audit(
        request,
        ctx,
        "membership.updated",
        member.id,
        before,
        {"role": member.role, "status": member.status},
    )
    return membership_data(member)


async def update_scope(request, ctx, member_id, payload):
    member = await ctx.session.scalar(
        select(Membership).where(
            Membership.company_id == ctx.company.id, Membership.id == member_id
        )
    )
    if not member:
        raise AppError("NOT_FOUND", "A’zolik topilmadi", 404)
    if member.role == "OWNER" and payload.scope_mode != "ALL":
        raise AppError("OWNER_SCOPE", "OWNER barcha filiallarga kira olishi kerak", 409)
    branches = set(
        await ctx.session.scalars(
            select(Branch.id).where(
                Branch.company_id == ctx.company.id, Branch.id.in_(payload.branch_ids)
            )
        )
    )
    if branches != set(payload.branch_ids):
        raise AppError("NOT_FOUND", "Filial topilmadi", 404)
    old_ids = list(
        await ctx.session.scalars(
            select(MembershipScope.branch_id).where(
                MembershipScope.company_id == ctx.company.id,
                MembershipScope.membership_id == member.id,
            )
        )
    )
    before = {"scope_mode": member.scope_mode, "branch_ids": sorted(map(str, old_ids))}
    await ctx.session.execute(
        delete(MembershipScope).where(
            MembershipScope.company_id == ctx.company.id, MembershipScope.membership_id == member.id
        )
    )
    member.scope_mode = payload.scope_mode
    ctx.session.add_all(
        [
            MembershipScope(company_id=ctx.company.id, membership_id=member.id, branch_id=bid)
            for bid in branches
        ]
    )
    after = {"scope_mode": member.scope_mode, "branch_ids": sorted(map(str, branches))}
    audit(request, ctx, "membership.scope_updated", member.id, before, after)
    return {**membership_data(member), **after}
