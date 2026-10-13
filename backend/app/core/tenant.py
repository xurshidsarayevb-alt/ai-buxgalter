from contextlib import asynccontextmanager
from dataclasses import dataclass
from uuid import UUID

from fastapi import Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select, text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError
from app.core.permissions import require_permission
from app.core.security import decode_token, now
from app.db.session import transaction_session
from app.modules.auth.models import AuthSession, User
from app.modules.companies.models import Company, Membership, MembershipScope

bearer = HTTPBearer(auto_error=False)


def claims_from_credentials(request: Request, credentials: HTTPAuthorizationCredentials | None):
    if not credentials or credentials.scheme.lower() != "bearer":
        raise AppError("UNAUTHORIZED", "Tizimga kiring", 401)
    return decode_token(request.app.state.settings, credentials.credentials, "access")


async def set_context(session: AsyncSession, key: str, value: UUID | None) -> None:
    if key not in {"app.user_id", "app.company_id"}:
        raise ValueError("Unsupported context key")
    await session.execute(
        text("SELECT set_config(:key, :value, true)"),
        {"key": key, "value": str(value) if value else ""},
    )


@asynccontextmanager
async def user_transaction(request: Request, claims: dict, *, snapshot: bool = False):
    async with transaction_session(request.app.state.resources.sessions) as session:
        if snapshot:
            # Must precede the first query: every total in a report sees one committed snapshot.
            await session.execute(
                text("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
            )
        user = await session.get(User, claims["sub"])
        auth_session = await session.get(AuthSession, claims["sid"])
        if (
            not user
            or not user.is_active
            or (request.app.state.settings.auth_require_verification and not user.verified_at)
            or not auth_session
            or auth_session.user_id != user.id
            or auth_session.revoked_at
            or auth_session.expires_at <= now()
        ):
            raise AppError("INVALID_SESSION", "Sessiya tugagan, qayta kiring", 401)
        await set_context(session, "app.user_id", user.id)
        await set_context(session, "app.company_id", None)
        yield session, user, auth_session


@dataclass
class TenantContext:
    session: AsyncSession
    user: User
    company: Company
    membership: Membership
    branch_ids: frozenset[UUID] | None = None


@asynccontextmanager
async def tenant_transaction(
    request: Request,
    claims: dict,
    company_id: UUID,
    permission: str,
    *,
    write: bool = False,
    snapshot: bool = False,
):
    if write and snapshot:
        raise ValueError("A read snapshot cannot be used for mutations")
    async with user_transaction(request, claims, snapshot=snapshot) as (session, user, _):
        query = select(Membership).where(
            Membership.company_id == company_id,
            Membership.user_id == user.id,
            Membership.status == "ACTIVE",
        )
        membership = await session.scalar(query)
        if not membership:
            raise AppError("NOT_FOUND", "Kompaniya topilmadi", 404)
        await set_context(session, "app.company_id", company_id)
        company_query = select(Company).where(Company.id == company_id)
        if write:
            company_query = company_query.with_for_update()
        company = await session.scalar(company_query)
        if not company:
            raise AppError("NOT_FOUND", "Kompaniya topilmadi", 404)
        # Mutations serialize on the company row; recheck after waiting for concurrent role edits.
        membership = await session.scalar(query.execution_options(populate_existing=True))
        if not membership:
            raise AppError("FORBIDDEN", "Kompaniyaga kirish huquqi bekor qilingan", 403)
        require_permission(membership.role, permission)
        branch_ids = None
        if membership.scope_mode == "ASSIGNED":
            branch_ids = frozenset(
                await session.scalars(
                    select(MembershipScope.branch_id).where(
                        MembershipScope.company_id == company_id,
                        MembershipScope.membership_id == membership.id,
                    )
                )
            )
        yield TenantContext(session, user, company, membership, branch_ids)


def require_all_scope(ctx: TenantContext) -> None:
    if ctx.branch_ids is not None:
        raise AppError("FORBIDDEN", "Barcha filiallar uchun vakolat kerak", 403)


def require_branch(ctx: TenantContext, branch_id: UUID) -> None:
    if ctx.branch_ids is not None and branch_id not in ctx.branch_ids:
        raise AppError("NOT_FOUND", "Filial yoki ombor topilmadi", 404)


def branch_filter(ctx: TenantContext, column):
    return column.in_(ctx.branch_ids) if ctx.branch_ids is not None else True
