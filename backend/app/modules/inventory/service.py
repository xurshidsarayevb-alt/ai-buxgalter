from sqlalchemy import select

from app.common.idempotency import request_hash
from app.common.money import ZERO, average, money
from app.core.errors import AppError
from app.core.permissions import can_read_cost
from app.core.tenant import require_branch
from app.modules.accounting.models import BusinessOperation
from app.modules.companies.service import audit
from app.modules.inventory.domain import apply_delta, incoming_value, outgoing_value
from app.modules.inventory.models import (
    IdempotencyRecord,
    InventoryStock,
    InventoryTransaction,
    StockDocument,
    StockDocumentItem,
    Warehouse,
)
from app.modules.products.models import Product


def warehouse_data(row):
    return {
        key: getattr(row, key) for key in ("id", "branch_id", "name", "is_active", "created_at")
    }


async def get_warehouse(ctx, warehouse_id, *, active=False):
    row = await ctx.session.scalar(
        select(Warehouse).where(
            Warehouse.company_id == ctx.company.id, Warehouse.id == warehouse_id
        )
    )
    if not row:
        raise AppError("NOT_FOUND", "Ombor topilmadi", 404)
    require_branch(ctx, row.branch_id)
    if active and not row.is_active:
        raise AppError("WAREHOUSE_INACTIVE", "Ombor faol emas", 409)
    return row


def document_header(row, ctx):
    data = {
        key: getattr(row, key)
        for key in (
            "id",
            "operation_id",
            "warehouse_id",
            "destination_warehouse_id",
            "type",
            "reason",
            "created_by",
            "created_at",
        )
    }
    data["status"] = "POSTED"
    if can_read_cost(ctx):
        data["total_value"] = str(row.total_value)
    return data


async def document_data(ctx, doc):
    await get_warehouse(ctx, doc.warehouse_id)
    if doc.destination_warehouse_id:
        await get_warehouse(ctx, doc.destination_warehouse_id)
    items = (
        await ctx.session.scalars(
            select(StockDocumentItem)
            .where(
                StockDocumentItem.company_id == ctx.company.id,
                StockDocumentItem.document_id == doc.id,
            )
            .order_by(StockDocumentItem.product_id)
        )
    ).all()
    result = document_header(doc, ctx)
    result["items"] = []
    for row in items:
        item = {
            "product_id": row.product_id,
            "quantity": str(row.quantity),
            "quantity_delta": str(row.quantity_delta),
        }
        if can_read_cost(ctx):
            item.update(unit_cost=str(row.unit_cost), value_amount=str(row.value_amount))
        result["items"].append(item)
    return result


async def lock_stocks(ctx, warehouse_ids, product_ids):
    rows = {}
    # Company lock is already held. Stable ordering also prepares for finer-grained locks.
    for wid in sorted(warehouse_ids, key=str):
        for pid in sorted(product_ids, key=str):
            row = await ctx.session.scalar(
                select(InventoryStock)
                .where(
                    InventoryStock.company_id == ctx.company.id,
                    InventoryStock.warehouse_id == wid,
                    InventoryStock.product_id == pid,
                )
                .with_for_update()
            )
            if row is None:
                row = InventoryStock(
                    company_id=ctx.company.id,
                    warehouse_id=wid,
                    product_id=pid,
                    quantity=ZERO,
                    inventory_value=ZERO,
                    average_cost=ZERO,
                    version=0,
                )
                ctx.session.add(row)
            rows[wid, pid] = row
    await ctx.session.flush()
    return rows


def move(ctx, row, operation, kind, qty_delta, value_delta):
    balance = apply_delta(row.quantity, row.inventory_value, qty_delta, value_delta)
    row.quantity, row.inventory_value, row.average_cost = (
        balance.quantity,
        balance.value,
        balance.average_cost,
    )
    row.version += 1
    ctx.session.add(
        InventoryTransaction(
            company_id=ctx.company.id,
            operation_id=operation.id,
            warehouse_id=row.warehouse_id,
            product_id=row.product_id,
            type=kind,
            quantity_delta=qty_delta,
            value_delta=value_delta,
        )
    )


async def post_document(request, ctx, kind, payload, key):
    fingerprint = request_hash(payload)
    previous = await ctx.session.scalar(
        select(IdempotencyRecord).where(
            IdempotencyRecord.company_id == ctx.company.id,
            IdempotencyRecord.actor_id == ctx.user.id,
            IdempotencyRecord.route == kind,
            IdempotencyRecord.key == key,
        )
    )
    if previous:
        if previous.request_hash != fingerprint:
            raise AppError("IDEMPOTENCY_CONFLICT", "Bu kalit boshqa so‘rov uchun ishlatilgan", 409)
        doc = await ctx.session.scalar(
            select(StockDocument).where(
                StockDocument.company_id == ctx.company.id, StockDocument.id == previous.document_id
            )
        )
        return await document_data(ctx, doc), True

    await get_warehouse(ctx, payload.warehouse_id, active=True)
    destination = getattr(payload, "destination_warehouse_id", None)
    warehouses = {payload.warehouse_id}
    if destination:
        await get_warehouse(ctx, destination, active=True)
        warehouses.add(destination)
    ids = {item.product_id for item in payload.items}
    products = (
        await ctx.session.scalars(
            select(Product).where(Product.company_id == ctx.company.id, Product.id.in_(ids))
        )
    ).all()
    if {product.id for product in products} != ids:
        raise AppError("NOT_FOUND", "Mahsulot topilmadi", 404)
    if any(not product.is_active for product in products):
        raise AppError("PRODUCT_INACTIVE", "Mahsulot faol emas", 409)
    stocks = await lock_stocks(ctx, warehouses, ids)
    operation = BusinessOperation(
        company_id=ctx.company.id, actor_id=ctx.user.id, type=f"STOCK_{kind}"
    )
    ctx.session.add(operation)
    await ctx.session.flush()
    doc = StockDocument(
        company_id=ctx.company.id,
        operation_id=operation.id,
        warehouse_id=payload.warehouse_id,
        destination_warehouse_id=destination,
        type=kind,
        reason=payload.reason,
        total_value=ZERO,
        created_by=ctx.user.id,
    )
    # Calculate all lines before appending immutable document records.
    lines = []
    total = ZERO
    for item in payload.items:
        stock = stocks[payload.warehouse_id, item.product_id]
        if kind == "ADJUSTMENT":
            if stock.version != item.expected_version:
                raise AppError("VERSION_CONFLICT", "Qoldiq yangilangan; qayta sanang", 409)
            delta = item.counted_quantity - stock.quantity
            if not delta:
                raise AppError("NO_CHANGE", "Sanov qoldiqdan farq qilmaydi", 409)
            if delta > 0 and item.unit_cost is None:
                raise AppError("UNIT_COST_REQUIRED", "Ortiqcha qoldiq uchun tannarx kerak", 422)
            if delta < 0 and item.unit_cost is not None:
                raise AppError(
                    "UNIT_COST_NOT_ALLOWED", "Kamomad joriy tannarx bilan baholanadi", 422
                )
        elif kind in {"OPENING", "RECEIPT"}:
            delta = item.quantity
            if kind == "OPENING" and stock.version != 0:
                raise AppError(
                    "OPENING_EXISTS", "Bu ombor-mahsulot uchun harakat allaqachon mavjud", 409
                )
        else:
            delta = -item.quantity
        amount = abs(delta)
        if delta > 0:
            value = incoming_value(amount, item.unit_cost)
            unit_cost = item.unit_cost
        else:
            value = outgoing_value(stock.quantity, stock.inventory_value, amount)
            unit_cost = average(value, amount)
        move(ctx, stock, operation, kind, delta, value if delta > 0 else -value)
        if destination:
            move(ctx, stocks[destination, item.product_id], operation, kind, amount, value)
        total = money(total + value)
        lines.append((item.product_id, amount, unit_cost, value, delta))
    doc.total_value = total
    ctx.session.add(doc)
    await ctx.session.flush()
    ctx.session.add_all(
        [
            StockDocumentItem(
                company_id=ctx.company.id,
                document_id=doc.id,
                product_id=pid,
                quantity=qty,
                unit_cost=cost,
                value_amount=value,
                quantity_delta=delta,
            )
            for pid, qty, cost, value, delta in lines
        ]
    )
    ctx.session.add(
        IdempotencyRecord(
            company_id=ctx.company.id,
            actor_id=ctx.user.id,
            route=kind,
            key=key,
            request_hash=fingerprint,
            document_id=doc.id,
        )
    )
    audit(
        request,
        ctx,
        f"inventory.{kind.lower()}.posted",
        doc.id,
        after={"operation_id": str(operation.id), "total_value": str(total), "lines": len(lines)},
    )
    await ctx.session.flush()
    return await document_data(ctx, doc), False
