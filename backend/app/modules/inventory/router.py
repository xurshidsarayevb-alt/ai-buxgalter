from uuid import UUID

from fastapi import APIRouter, Request
from sqlalchemy import and_, func, or_, select

from app.common.api import CompanyHeader, IdempotencyKey, Limit, page, paginated
from app.common.responses import success
from app.core.errors import AppError
from app.core.permissions import can_read_cost
from app.core.tenant import branch_filter, require_branch, tenant_transaction
from app.modules.auth.router import Claims
from app.modules.companies.models import Branch
from app.modules.companies.service import audit
from app.modules.inventory import service
from app.modules.inventory.models import (
    InventoryStock,
    InventoryTransaction,
    StockDocument,
    Warehouse,
)
from app.modules.inventory.schemas import (
    AdjustmentCreate,
    OutgoingCreate,
    ReceiptCreate,
    TransferCreate,
    WarehouseCreate,
    WarehouseUpdate,
)
from app.modules.products.models import Product

router = APIRouter(tags=["inventory"])


def allowed_warehouses(ctx):
    return select(Warehouse.id).where(
        Warehouse.company_id == ctx.company.id, branch_filter(ctx, Warehouse.branch_id)
    )


@router.get("/warehouses")
async def warehouses(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    branch_id: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "warehouses.read") as ctx:
        query = select(Warehouse).where(
            Warehouse.company_id == company_id, branch_filter(ctx, Warehouse.branch_id)
        )
        if branch_id:
            query = query.where(Warehouse.branch_id == branch_id)
        rows = await page(ctx.session, query, Warehouse, limit, after)
        result = paginated(request, rows, limit, service.warehouse_data)
    return result


@router.get("/warehouses/{warehouse_id}")
async def warehouse(
    request: Request, claims: Claims, company_id: CompanyHeader, warehouse_id: UUID
):
    async with tenant_transaction(request, claims, company_id, "warehouses.read") as ctx:
        result = service.warehouse_data(await service.get_warehouse(ctx, warehouse_id))
    return success(result, request.state.request_id)


@router.post("/warehouses", status_code=201)
async def create_warehouse(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: WarehouseCreate
):
    async with tenant_transaction(
        request, claims, company_id, "warehouses.write", write=True
    ) as ctx:
        branch = await ctx.session.scalar(
            select(Branch).where(Branch.company_id == company_id, Branch.id == payload.branch_id)
        )
        if not branch:
            raise AppError("NOT_FOUND", "Filial topilmadi", 404)
        require_branch(ctx, branch.id)
        row = Warehouse(company_id=company_id, **payload.model_dump())
        ctx.session.add(row)
        await ctx.session.flush()
        audit(
            request,
            ctx,
            "warehouse.created",
            row.id,
            after={"name": row.name, "branch_id": str(row.branch_id)},
        )
        result = service.warehouse_data(row)
    return success(result, request.state.request_id)


@router.patch("/warehouses/{warehouse_id}")
async def update_warehouse(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    warehouse_id: UUID,
    payload: WarehouseUpdate,
):
    async with tenant_transaction(
        request, claims, company_id, "warehouses.write", write=True
    ) as ctx:
        row = await service.get_warehouse(ctx, warehouse_id)
        if not payload.is_active:
            nonempty = await ctx.session.scalar(
                select(InventoryStock.id)
                .where(
                    InventoryStock.company_id == company_id,
                    InventoryStock.warehouse_id == row.id,
                    InventoryStock.quantity != 0,
                )
                .limit(1)
            )
            if nonempty:
                raise AppError(
                    "WAREHOUSE_NOT_EMPTY", "Omborni yopishdan oldin qoldiqni ko‘chiring", 409
                )
        before = {"is_active": row.is_active}
        row.is_active = payload.is_active
        audit(request, ctx, "warehouse.updated", row.id, before, {"is_active": row.is_active})
        result = service.warehouse_data(row)
    return success(result, request.state.request_id)


async def post(request, claims, company_id, kind, payload, key):
    async with tenant_transaction(
        request, claims, company_id, f"inventory.{kind.lower()}", write=True
    ) as ctx:
        data, replayed = await service.post_document(request, ctx, kind, payload, key)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
    return result


@router.post("/inventory/openings", status_code=201)
async def opening(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: ReceiptCreate,
    key: IdempotencyKey,
):
    return await post(request, claims, company_id, "OPENING", payload, key)


@router.post("/inventory/receipts", status_code=201)
async def receipt(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: ReceiptCreate,
    key: IdempotencyKey,
):
    return await post(request, claims, company_id, "RECEIPT", payload, key)


@router.post("/inventory/write-offs", status_code=201)
async def write_off(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: OutgoingCreate,
    key: IdempotencyKey,
):
    return await post(request, claims, company_id, "WRITE_OFF", payload, key)


@router.post("/inventory/transfers", status_code=201)
async def transfer(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: TransferCreate,
    key: IdempotencyKey,
):
    return await post(request, claims, company_id, "TRANSFER", payload, key)


@router.post("/inventory/adjustments", status_code=201)
async def adjustment(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    payload: AdjustmentCreate,
    key: IdempotencyKey,
):
    return await post(request, claims, company_id, "ADJUSTMENT", payload, key)


@router.get("/inventory/stocks")
async def stocks(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    warehouse_id: UUID,
    limit: Limit = 50,
    after: UUID | None = None,
    low_stock: bool = False,
    include_inactive: bool = True,
):
    async with tenant_transaction(request, claims, company_id, "inventory.read") as ctx:
        await service.get_warehouse(ctx, warehouse_id)
        query = (
            select(Product, InventoryStock)
            .outerjoin(
                InventoryStock,
                and_(
                    InventoryStock.company_id == company_id,
                    InventoryStock.warehouse_id == warehouse_id,
                    InventoryStock.product_id == Product.id,
                ),
            )
            .where(Product.company_id == company_id)
        )
        if not include_inactive:
            query = query.where(Product.is_active.is_(True))
        if low_stock:
            query = query.where(func.coalesce(InventoryStock.quantity, 0) < Product.minimum_stock)
        if after:
            query = query.where(Product.id > after)
        rows = (await ctx.session.execute(query.order_by(Product.id).limit(limit + 1))).all()
        data = []
        for product, stock in rows[:limit]:
            item = {
                "product_id": product.id,
                "sku": product.sku,
                "name": product.name,
                "unit": product.unit,
                "warehouse_id": warehouse_id,
                "quantity": str(stock.quantity) if stock else "0.000000",
                "minimum_stock": str(product.minimum_stock),
                "version": stock.version if stock else 0,
            }
            if can_read_cost(ctx):
                item.update(
                    inventory_value=str(stock.inventory_value) if stock else "0.00",
                    average_cost=str(stock.average_cost) if stock else "0.00000000",
                )
            data.append(item)
        result = success(data, request.state.request_id)
        result["meta"]["next_cursor"] = str(rows[limit - 1][0].id) if len(rows) > limit else None
    return result


@router.get("/inventory/documents")
async def documents(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    warehouse_id: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "inventory.read") as ctx:
        allowed = allowed_warehouses(ctx)
        query = select(StockDocument).where(
            StockDocument.company_id == company_id,
            StockDocument.warehouse_id.in_(allowed),
            or_(
                StockDocument.destination_warehouse_id.is_(None),
                StockDocument.destination_warehouse_id.in_(allowed),
            ),
        )
        if warehouse_id:
            await service.get_warehouse(ctx, warehouse_id)
            query = query.where(
                or_(
                    StockDocument.warehouse_id == warehouse_id,
                    StockDocument.destination_warehouse_id == warehouse_id,
                )
            )
        rows = await page(ctx.session, query, StockDocument, limit, after)
        result = paginated(request, rows, limit, lambda row: service.document_header(row, ctx))
    return result


@router.get("/inventory/documents/{document_id}")
async def document(request: Request, claims: Claims, company_id: CompanyHeader, document_id: UUID):
    async with tenant_transaction(request, claims, company_id, "inventory.read") as ctx:
        row = await ctx.session.scalar(
            select(StockDocument).where(
                StockDocument.company_id == company_id, StockDocument.id == document_id
            )
        )
        if not row:
            raise AppError("NOT_FOUND", "Hujjat topilmadi", 404)
        result = await service.document_data(ctx, row)
    return success(result, request.state.request_id)


@router.get("/inventory/transactions")
async def transactions(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    warehouse_id: UUID | None = None,
    product_id: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "inventory.read") as ctx:
        query = select(InventoryTransaction).where(
            InventoryTransaction.company_id == company_id,
            InventoryTransaction.warehouse_id.in_(allowed_warehouses(ctx)),
        )
        if warehouse_id:
            await service.get_warehouse(ctx, warehouse_id)
            query = query.where(InventoryTransaction.warehouse_id == warehouse_id)
        if product_id:
            query = query.where(InventoryTransaction.product_id == product_id)
        rows = await page(ctx.session, query, InventoryTransaction, limit, after)

        def serialize(row):
            result = {
                key: getattr(row, key)
                for key in (
                    "id",
                    "operation_id",
                    "warehouse_id",
                    "product_id",
                    "type",
                    "created_at",
                )
            }
            result["quantity_delta"] = str(row.quantity_delta)
            if can_read_cost(ctx):
                result["value_delta"] = str(row.value_delta)
            return result

        result = paginated(request, rows, limit, serialize)
    return result
