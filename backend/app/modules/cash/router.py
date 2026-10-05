from uuid import UUID

from fastapi import APIRouter, Request
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.common.api import CompanyHeader, IdempotencyKey, Limit, page, paginated
from app.common.money import money
from app.common.responses import success
from app.core.errors import AppError
from app.core.tenant import tenant_transaction
from app.modules.auth.router import Claims
from app.modules.cash import service
from app.modules.cash.models import (
    AccountTransfer,
    FinancialAccount,
    MoneyTransaction,
    Payment,
    PaymentAllocation,
)
from app.modules.cash.schemas import AccountCreate, AccountUpdate, OpeningCreate, TransferCreate
from app.modules.companies.service import audit
from app.modules.sales.models import Sale
from app.modules.sales.service import visible_sale_filters

router = APIRouter(tags=["cash"])


@router.get("/financial-accounts")
async def accounts(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "cash.read") as ctx:
        rows = await page(
            ctx.session,
            select(FinancialAccount).where(*service.account_scope(ctx)),
            FinancialAccount,
            limit,
            after,
        )
        result = paginated(request, rows, limit, service.account_data)
    return result


@router.get("/financial-accounts/{account_id}")
async def account(request: Request, claims: Claims, company_id: CompanyHeader, account_id: UUID):
    async with tenant_transaction(request, claims, company_id, "cash.read") as ctx:
        result = service.account_data(await service.get_account(ctx, account_id))
    return success(result, request.state.request_id)


@router.post("/financial-accounts", status_code=201)
async def create_account(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: AccountCreate
):
    async with tenant_transaction(request, claims, company_id, "cash.manage", write=True) as ctx:
        await service.validate_account_owner(ctx, payload.branch_id, payload.cashier_membership_id)
        row = FinancialAccount(company_id=company_id, **payload.model_dump())
        ctx.session.add(row)
        try:
            await ctx.session.flush()
        except IntegrityError:
            raise AppError("ACCOUNT_EXISTS", "Bu nomdagi moliyaviy hisob mavjud", 409) from None
        audit(
            request, ctx, "cash.account.created", row.id, after={"name": row.name, "type": row.type}
        )
        result = service.account_data(row)
    return success(result, request.state.request_id)


@router.patch("/financial-accounts/{account_id}")
async def update_account(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    account_id: UUID,
    payload: AccountUpdate,
):
    async with tenant_transaction(request, claims, company_id, "cash.manage", write=True) as ctx:
        row = await service.get_account(ctx, account_id, lock=True)
        if row.version != payload.version:
            raise AppError("VERSION_CONFLICT", "Hisob ma’lumotlari yangilangan", 409)
        if payload.is_active is False and row.current_balance != 0:
            raise AppError("ACCOUNT_NOT_EMPTY", "Hisobni yopishdan oldin mablag‘ni ko‘chiring", 409)
        fields = payload.model_dump(exclude_unset=True, exclude={"version"})
        if "cashier_membership_id" in fields:
            await service.validate_account_owner(ctx, row.branch_id, payload.cashier_membership_id)
        before = {
            key: str(getattr(row, key)) if getattr(row, key) is not None else None for key in fields
        }
        for key, value in fields.items():
            setattr(row, key, value)
        row.version += 1
        audit(
            request,
            ctx,
            "cash.account.updated",
            row.id,
            before,
            {key: str(value) if value is not None else None for key, value in fields.items()},
        )
        result = service.account_data(row)
    return success(result, request.state.request_id)


@router.post("/financial-accounts/{account_id}/opening", status_code=201)
async def opening(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    account_id: UUID,
    payload: OpeningCreate,
    key: IdempotencyKey,
):
    async with tenant_transaction(request, claims, company_id, "cash.opening", write=True) as ctx:
        data, replayed = await service.post_opening(request, ctx, account_id, payload, key)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
    return result


@router.post("/account-transfers", status_code=201)
async def transfer(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: TransferCreate,
    key: IdempotencyKey,
):
    async with tenant_transaction(request, claims, company_id, "cash.transfer", write=True) as ctx:
        data, replayed = await service.post_transfer(request, ctx, payload, key)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
    return result


@router.get("/account-transfers")
async def transfers(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "cash.read") as ctx:
        allowed = service.allowed_accounts(ctx)
        query = select(AccountTransfer).where(
            AccountTransfer.company_id == company_id,
            AccountTransfer.from_account_id.in_(allowed),
            AccountTransfer.to_account_id.in_(allowed),
        )
        rows = await page(ctx.session, query, AccountTransfer, limit, after)
        result = paginated(request, rows, limit, service.transfer_data)
    return result


@router.get("/account-transfers/{transfer_id}")
async def transfer_detail(
    request: Request, claims: Claims, company_id: CompanyHeader, transfer_id: UUID
):
    async with tenant_transaction(request, claims, company_id, "cash.read") as ctx:
        row = await ctx.session.scalar(
            select(AccountTransfer).where(
                AccountTransfer.company_id == company_id, AccountTransfer.id == transfer_id
            )
        )
        if not row:
            raise AppError("NOT_FOUND", "O‘tkazma topilmadi", 404)
        await service.get_account(ctx, row.from_account_id)
        await service.get_account(ctx, row.to_account_id)
        result = service.transfer_data(row)
    return success(result, request.state.request_id)


@router.get("/money-transactions")
async def transactions(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    account_id: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "cash.read") as ctx:
        query = select(MoneyTransaction).where(
            MoneyTransaction.company_id == company_id,
            MoneyTransaction.account_id.in_(service.allowed_accounts(ctx)),
        )
        if account_id:
            await service.get_account(ctx, account_id)
            query = query.where(MoneyTransaction.account_id == account_id)
        rows = await page(ctx.session, query, MoneyTransaction, limit, after)
        result = paginated(request, rows, limit, service.transaction_data)
    return result


def payment_query(ctx):
    return (
        select(Payment)
        .join(
            PaymentAllocation,
            (PaymentAllocation.company_id == Payment.company_id)
            & (PaymentAllocation.payment_id == Payment.id),
        )
        .join(
            Sale,
            (Sale.company_id == PaymentAllocation.company_id)
            & (Sale.id == PaymentAllocation.sale_id),
        )
        .where(
            Payment.company_id == ctx.company.id,
            Payment.account_id.in_(service.allowed_accounts(ctx)),
            *visible_sale_filters(ctx),
        )
    )


def payment_data(row):
    data = {
        key: getattr(row, key)
        for key in (
            "id",
            "operation_id",
            "account_id",
            "party_id",
            "direction",
            "method",
            "paid_at",
        )
    }
    data["amount"] = str(money(row.amount))
    return data


@router.get("/payments")
async def payments(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "cash.read") as ctx:
        rows = await page(ctx.session, payment_query(ctx), Payment, limit, after)
        result = paginated(request, rows, limit, payment_data)
    return result


@router.get("/payments/{payment_id}")
async def payment(request: Request, claims: Claims, company_id: CompanyHeader, payment_id: UUID):
    async with tenant_transaction(request, claims, company_id, "cash.read") as ctx:
        row = await ctx.session.scalar(payment_query(ctx).where(Payment.id == payment_id))
        if not row:
            raise AppError("NOT_FOUND", "To‘lov topilmadi", 404)
        result = payment_data(row)
        allocation = await ctx.session.scalar(
            select(PaymentAllocation).where(
                PaymentAllocation.company_id == company_id, PaymentAllocation.payment_id == row.id
            )
        )
        result["allocation"] = {
            "sale_id": allocation.sale_id,
            "amount": str(money(allocation.amount)),
        }
    return success(result, request.state.request_id)
