from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.core.errors import AppError
from app.core.permissions import require_permission
from app.core.security import now
from app.core.tenant import tenant_transaction
from app.modules.auth.models import AuthSession
from app.modules.cash import service as cash
from app.modules.cash.schemas import OpeningCreate, TransferCreate
from app.modules.companies.service import audit
from app.modules.debts import service as debts
from app.modules.debts.schemas import DebtPaymentCreate
from app.modules.expenses import service as expenses
from app.modules.expenses.schemas import ExpenseCreate
from app.modules.inventory import schemas as stock_schemas
from app.modules.inventory import service as inventory
from app.modules.sales.schemas import SaleCreate
from app.modules.sales.service import post_sale
from app.modules.sync.models import Device, SyncResult
from app.modules.sync.schemas import CashOpening, DebtPayment, payload_digest


async def get_device(ctx, device_id, claims=None, *, origin=False):
    row = await ctx.session.scalar(
        select(Device).where(
            Device.company_id == ctx.company.id,
            Device.user_id == ctx.user.id,
            Device.id == device_id,
        )
    )
    if not row:
        raise AppError("DEVICE_UNKNOWN", "Qurilmani ro‘yxatdan o‘tkazing", 409)
    if not origin and row.revoked_at:
        raise AppError("DEVICE_REVOKED", "Qurilma sessiyasi bekor qilingan", 401)
    if not origin and claims and row.auth_session_id != claims["sid"]:
        raise AppError("DEVICE_SESSION_CHANGED", "Qurilma uchun qayta kiring", 401)
    return row


async def register_device(request, ctx, claims, payload):
    row = await ctx.session.scalar(select(Device).where(Device.id == payload.id))
    if row:
        if row.revoked_at:
            raise AppError("DEVICE_REVOKED", "Yangi qurilma identifikatori kerak", 409)
        if row.auth_session_id != claims["sid"]:
            old = await ctx.session.get(AuthSession, row.auth_session_id)
            old.revoked_at = now()
        row.auth_session_id = claims["sid"]
        row.name = payload.name
    else:
        row = Device(
            company_id=ctx.company.id,
            user_id=ctx.user.id,
            auth_session_id=claims["sid"],
            **payload.model_dump(),
        )
        ctx.session.add(row)
    try:
        await ctx.session.flush()
    except IntegrityError:
        raise AppError("DEVICE_ID_CONFLICT", "Yangi qurilma identifikatori kerak", 409) from None
    audit(request, ctx, "sync.device.registered", row.id)
    return device_data(row)


def device_data(row):
    return {k: getattr(row, k) for k in ("id", "name", "platform", "revoked_at", "created_at")}


def result_data(row, replayed=False):
    return {
        "client_operation_id": str(row.client_operation_id),
        "status": row.status,
        "receipt": row.receipt,
        "error_code": row.error_code,
        "replayed": replayed,
    }


async def dispatch(request, ctx, command):
    if command.schema_version != 1:
        raise AppError("SYNC_SCHEMA_UNSUPPORTED", "Ilovani yangilang", 422)
    key = "sync:" + str(command.client_operation_id)
    role, payload = ctx.membership.role, command.payload
    if command.kind == "SALE":
        require_permission(role, "sales.create")
        body = SaleCreate.model_validate(payload)
        if any(item.expected_product_version is None for item in body.items):
            raise AppError("PRODUCT_VERSION_REQUIRED", "Mahsulot versiyasi kerak", 422)
        return await post_sale(request, ctx, body, key)
    stock = {
        "STOCK_OPENING": ("OPENING", stock_schemas.ReceiptCreate),
        "STOCK_RECEIPT": ("RECEIPT", stock_schemas.ReceiptCreate),
        "STOCK_WRITE_OFF": ("WRITE_OFF", stock_schemas.OutgoingCreate),
        "STOCK_TRANSFER": ("TRANSFER", stock_schemas.TransferCreate),
        "STOCK_ADJUSTMENT": ("ADJUSTMENT", stock_schemas.AdjustmentCreate),
    }
    if command.kind in stock:
        kind, schema = stock[command.kind]
        require_permission(role, "inventory." + kind.lower())
        return await inventory.post_document(
            request, ctx, kind, schema.model_validate(payload), key
        )
    if command.kind == "CASH_OPENING":
        require_permission(role, "cash.opening")
        body = CashOpening.model_validate(payload)
        return await cash.post_opening(
            request,
            ctx,
            body.account_id,
            OpeningCreate.model_validate(body.model_dump(exclude={"account_id"})),
            key,
        )
    if command.kind == "CASH_TRANSFER":
        require_permission(role, "cash.transfer")
        return await cash.post_transfer(request, ctx, TransferCreate.model_validate(payload), key)
    if command.kind == "DEBT_PAYMENT":
        require_permission(role, "debts.collect")
        body = DebtPayment.model_validate(payload)
        return await debts.post_payment(
            request,
            ctx,
            body.debt_id,
            DebtPaymentCreate.model_validate(body.model_dump(exclude={"debt_id"})),
            key,
        )
    if command.kind == "EXPENSE":
        require_permission(role, "expenses.write")
        body = ExpenseCreate.model_validate(payload)
        if body.date is not None:
            raise AppError("SERVER_DATE_REQUIRED", "Offline amal sanasini server belgilaydi", 422)
        return await expenses.post_expense(request, ctx, body, key)
    raise AppError("SYNC_KIND_UNSUPPORTED", "Amal turi qo‘llanmaydi", 422)


async def push_one(request, claims, company_id, transport_device_id, command):
    async with tenant_transaction(request, claims, company_id, "company.read", write=True) as ctx:
        await get_device(ctx, transport_device_id, claims)
        if command.company_id != company_id or command.actor_id != ctx.user.id:
            raise AppError("SYNC_IDENTITY_MISMATCH", "Amal egasi mos emas", 409)
        await get_device(ctx, command.device_id, origin=True)
        if payload_digest(command.payload) != command.payload_hash:
            raise AppError("SYNC_HASH_MISMATCH", "Amal mazmuni o‘zgargan", 409)
        fingerprint = payload_digest(command.model_dump(mode="json"))
        previous = await ctx.session.scalar(
            select(SyncResult).where(
                SyncResult.company_id == company_id,
                SyncResult.client_operation_id == command.client_operation_id,
            )
        )
        if previous:
            if previous.request_hash != fingerprint:
                raise AppError("IDEMPOTENCY_CONFLICT", "Bu UUID boshqa amal uchun ishlatilgan", 409)
            return result_data(previous, True)
        for dependency in command.depends_on:
            status = await ctx.session.scalar(
                select(SyncResult.status).where(
                    SyncResult.company_id == company_id,
                    SyncResult.client_operation_id == dependency,
                )
            )
            if status != "APPLIED":
                return {
                    "client_operation_id": str(command.client_operation_id),
                    "status": "BLOCKED",
                    "error_code": "DEPENDENCY_PENDING",
                    "receipt": None,
                    "replayed": False,
                }
        receipt, error_code, status = None, None, "APPLIED"
        try:
            async with ctx.session.begin_nested():
                data, _ = await dispatch(request, ctx, command)
                # Identifier-only receipts remain safe to replay after a role change.
                receipt = {
                    "id": str(data["id"]),
                    "operation_id": str(data["operation_id"]),
                    "kind": command.kind,
                }
        except ValidationError:
            status, error_code = "REJECTED", "VALIDATION_ERROR"
        except AppError as exc:
            if exc.status_code >= 500:
                raise
            status = "CONFLICT" if exc.status_code == 409 else "REJECTED"
            error_code = exc.code
        row = SyncResult(
            company_id=company_id,
            user_id=ctx.user.id,
            device_id=command.device_id,
            client_operation_id=command.client_operation_id,
            request_hash=fingerprint,
            kind=command.kind,
            status=status,
            receipt=receipt,
            error_code=error_code,
            client_created_at=command.client_created_at,
        )
        ctx.session.add(row)
        await ctx.session.flush()
        audit(
            request,
            ctx,
            "sync.command." + status.lower(),
            row.id,
            after={
                "client_operation_id": str(command.client_operation_id),
                "origin_device_id": str(command.device_id),
                "transport_device_id": str(transport_device_id),
                "kind": command.kind,
            },
        )
        result = result_data(row)
    return result
