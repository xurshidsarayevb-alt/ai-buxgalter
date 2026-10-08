from typing import Literal
from uuid import UUID
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Request

from app.common.api import CompanyHeader, IdempotencyKey, Limit, page, paginated
from app.common.responses import success
from app.core.security import now
from app.core.tenant import tenant_transaction
from app.modules.auth.router import Claims
from app.modules.debts import service
from app.modules.debts.models import Debt, DebtPayment
from app.modules.debts.schemas import DebtOpeningCreate, DebtPaymentCreate, DebtPaymentReverse

router = APIRouter(tags=["debts"])


@router.get("/debts")
async def debts(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    party_id: UUID | None = None,
    overdue: bool = False,
    type: Literal["RECEIVABLE", "PAYABLE"] | None = None,
    settlement_status: Literal["OPEN", "PARTIAL", "PAID"] | None = None,
):
    async with tenant_transaction(request, claims, company_id, "debts.read") as ctx:
        query = service.debt_query(ctx)
        remaining = service.remaining_expression()
        if party_id:
            query = query.where(Debt.party_id == party_id)
        if type:
            query = query.where(Debt.type == type)
        if overdue:
            query = query.where(
                remaining > 0,
                Debt.due_date < now().astimezone(ZoneInfo(ctx.company.timezone)).date(),
            )
        if settlement_status == "PAID":
            query = query.where(remaining == 0)
        elif settlement_status == "OPEN":
            query = query.where(remaining == Debt.original_amount)
        elif settlement_status == "PARTIAL":
            query = query.where(remaining > 0, remaining < Debt.original_amount)
        rows = await page(ctx.session, query, Debt, limit, after)
        balances = await service.balances(ctx, rows)
        result = paginated(
            request, rows, limit, lambda row: service.debt_data(row, ctx, balances[row.id])
        )
    return result


@router.get("/debts/{debt_id}")
async def debt(request: Request, claims: Claims, company_id: CompanyHeader, debt_id: UUID):
    async with tenant_transaction(request, claims, company_id, "debts.read") as ctx:
        row = await service.get_debt(ctx, debt_id)
        result = service.debt_data(row, ctx, (await service.balances(ctx, [row]))[row.id])
    return success(result, request.state.request_id)


@router.post("/debts/openings", status_code=201)
async def opening(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: DebtOpeningCreate,
    key: IdempotencyKey,
):
    async with tenant_transaction(request, claims, company_id, "debts.opening", write=True) as ctx:
        data, replayed = await service.post_opening(request, ctx, payload, key)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
    return result


@router.post("/debts/{debt_id}/payments", status_code=201)
async def post_payment(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    debt_id: UUID,
    payload: DebtPaymentCreate,
    key: IdempotencyKey,
):
    async with tenant_transaction(request, claims, company_id, "debts.collect", write=True) as ctx:
        data, replayed = await service.post_payment(request, ctx, debt_id, payload, key)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
    return result


@router.get("/debt-payments")
async def payments(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    debt_id: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "debts.read") as ctx:
        query = service.payment_query(ctx)
        if debt_id:
            query = query.where(DebtPayment.debt_id == debt_id)
        rows = await page(ctx.session, query, DebtPayment, limit, after)
        result = paginated(request, rows, limit, service.payment_data)
    return result


@router.get("/debt-payments/{payment_id}")
async def payment(request: Request, claims: Claims, company_id: CompanyHeader, payment_id: UUID):
    async with tenant_transaction(request, claims, company_id, "debts.read") as ctx:
        result = service.payment_data(await service.get_payment(ctx, payment_id))
    return success(result, request.state.request_id)


@router.post("/debt-payments/{payment_id}/reversals", status_code=201)
async def reversal(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payment_id: UUID,
    payload: DebtPaymentReverse,
    key: IdempotencyKey,
):
    async with tenant_transaction(request, claims, company_id, "debts.reverse", write=True) as ctx:
        data, replayed = await service.reverse_payment(request, ctx, payment_id, payload, key)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
    return result
