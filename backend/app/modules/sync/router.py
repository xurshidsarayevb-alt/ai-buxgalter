from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query, Request
from redis.exceptions import RedisError
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.common.api import CompanyHeader, Limit, page, paginated
from app.common.responses import success
from app.core.errors import AppError
from app.core.rate_limit import SCRIPT
from app.core.security import now, private_bucket
from app.core.tenant import tenant_transaction
from app.modules.auth.models import AuthSession
from app.modules.auth.router import Claims
from app.modules.companies.service import audit
from app.modules.sync.models import Device
from app.modules.sync.pull import pull_page
from app.modules.sync.schemas import DeviceRegister, PushRequest
from app.modules.sync.service import device_data, get_device, push_one, register_device

router = APIRouter(tags=["sync"])


async def rate_limit(request, claims, operation, limit):
    key = "sync-limit:" + private_bucket(
        request.app.state.settings, str(claims["sub"]) + ":" + operation
    )
    try:
        count = await request.app.state.resources.redis.eval(SCRIPT, 1, key, 60)
    except RedisError:
        raise AppError("SYNC_UNAVAILABLE", "Sinxronizatsiya vaqtincha mavjud emas", 503) from None
    if count > limit:
        raise AppError("RATE_LIMITED", "Bir daqiqadan keyin urinib ko‘ring", 429)


@router.post("/devices", status_code=201)
async def register(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: DeviceRegister
):
    await rate_limit(request, claims, "devices", 30)
    async with tenant_transaction(request, claims, company_id, "company.read", write=True) as ctx:
        data = await register_device(request, ctx, claims, payload)
    return success(data, request.state.request_id)


@router.get("/devices")
async def devices(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "company.read") as ctx:
        rows = await page(
            ctx.session,
            select(Device).where(Device.company_id == company_id, Device.user_id == ctx.user.id),
            Device,
            limit,
            after,
        )
        data = paginated(request, rows, limit, device_data)
    return data


@router.post("/devices/{device_id}/revoke")
async def revoke(request: Request, claims: Claims, company_id: CompanyHeader, device_id: UUID):
    async with tenant_transaction(request, claims, company_id, "company.read", write=True) as ctx:
        row = await get_device(ctx, device_id, origin=True)
        row.revoked_at = now()
        session = await ctx.session.get(AuthSession, row.auth_session_id)
        session.revoked_at = now()
        audit(request, ctx, "sync.device.revoked", row.id)
        data = device_data(row)
    return success(data, request.state.request_id)


@router.post("/sync/push")
async def push(request: Request, claims: Claims, company_id: CompanyHeader, payload: PushRequest):
    await rate_limit(request, claims, "push", 60)
    async with tenant_transaction(request, claims, company_id, "company.read") as ctx:
        await get_device(ctx, payload.device_id, claims)
    results = []
    for command in payload.commands:
        try:
            result = await push_one(request, claims, company_id, payload.device_id, command)
        except IntegrityError:
            # Tenant-global UUID collision may be hidden by the user's RLS. No data disclosure.
            result = {
                "client_operation_id": str(command.client_operation_id),
                "status": "CONFLICT",
                "error_code": "IDEMPOTENCY_CONFLICT",
                "receipt": None,
                "replayed": False,
            }
        except AppError as exc:
            if exc.status_code == 401 or exc.code in {"NOT_FOUND", "FORBIDDEN", "DEVICE_UNKNOWN"}:
                raise
            result = {
                "client_operation_id": str(command.client_operation_id),
                "status": "RETRY"
                if exc.status_code >= 500
                else "CONFLICT"
                if exc.status_code == 409
                else "REJECTED",
                "error_code": exc.code,
                "receipt": None,
                "replayed": False,
            }
        results.append(result)
    return success({"results": results, "server_time": now()}, request.state.request_id)


@router.get("/sync/pull")
async def pull(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    device_id: UUID,
    cursor: Annotated[str | None, Query(max_length=4096)] = None,
    limit: Limit = 100,
):
    await rate_limit(request, claims, "pull", 600)
    async with tenant_transaction(
        request, claims, company_id, "company.read", snapshot=True
    ) as ctx:
        await get_device(ctx, device_id, claims)
        data = await pull_page(request, ctx, device_id, cursor, limit)
    return success(data, request.state.request_id)
