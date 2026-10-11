from uuid import uuid4

from sqlalchemy import select

from app.common.idempotency import previous_operation, remember, request_hash
from app.common.money import ZERO, average, money
from app.core.errors import AppError
from app.core.permissions import can_read_cost, require_permission
from app.core.tenant import branch_filter
from app.modules.accounting.models import BusinessOperation
from app.modules.cash.models import FinancialAccount, Payment, PaymentAllocation
from app.modules.cash.service import allowed_accounts, lock_accounts, move_money
from app.modules.companies.service import audit
from app.modules.customers.service import get_customer
from app.modules.debts.models import Debt
from app.modules.inventory.domain import outgoing_value
from app.modules.inventory.service import get_warehouse, lock_stocks, move
from app.modules.products.models import Product
from app.modules.sales.domain import allocate_discount, line_amount, settlement
from app.modules.sales.models import Sale, SaleItem


def visible_sale_filters(ctx):
    filters = [Sale.company_id == ctx.company.id, branch_filter(ctx, Sale.branch_id)]
    if ctx.membership.role == "CASHIER":
        filters.append(Sale.cashier_id == ctx.user.id)
    return filters


def sale_header(row, ctx):
    data = {
        key: getattr(row, key)
        for key in (
            "id",
            "operation_id",
            "document_number",
            "branch_id",
            "warehouse_id",
            "customer_id",
            "cashier_id",
            "status",
            "payment_status",
            "created_at",
        )
    }
    for key in (
        "gross_amount",
        "line_discount_amount",
        "discount_amount",
        "total_amount",
        "paid_amount",
        "debt_amount",
    ):
        data[key] = str(money(getattr(row, key)))
    if can_read_cost(ctx):
        data.update(
            cogs_amount=str(row.cogs_amount),
            gross_profit=str(money(row.total_amount - row.cogs_amount)),
        )
    return data


async def get_sale(ctx, sale_id=None, operation_id=None):
    query = select(Sale).where(*visible_sale_filters(ctx))
    query = (
        query.where(Sale.id == sale_id)
        if sale_id
        else query.where(Sale.operation_id == operation_id)
    )
    row = await ctx.session.scalar(query)
    if not row:
        raise AppError("NOT_FOUND", "Savdo topilmadi", 404)
    return row


async def sale_data(ctx, row):
    result = sale_header(row, ctx)
    items = (
        await ctx.session.scalars(
            select(SaleItem)
            .where(SaleItem.company_id == ctx.company.id, SaleItem.sale_id == row.id)
            .order_by(SaleItem.product_id)
        )
    ).all()
    result["items"] = []
    for item in items:
        data = {
            key: getattr(item, key) for key in ("id", "product_id", "product_name", "sku", "unit")
        }
        for key in (
            "quantity",
            "price",
            "gross_amount",
            "discount_amount",
            "allocated_discount",
            "total_amount",
        ):
            data[key] = (
                format(item.quantity, ".6f")
                if key == "quantity"
                else str(money(getattr(item, key)))
            )
        if can_read_cost(ctx):
            data.update(
                unit_cost_snapshot=format(item.unit_cost_snapshot, ".8f"),
                cogs_amount=str(item.cogs_amount),
            )
        result["items"].append(data)
    payments = (
        await ctx.session.scalars(
            select(Payment)
            .join(
                PaymentAllocation,
                (PaymentAllocation.company_id == Payment.company_id)
                & (PaymentAllocation.payment_id == Payment.id),
            )
            .where(Payment.company_id == ctx.company.id, PaymentAllocation.sale_id == row.id)
            .order_by(Payment.account_id)
        )
    ).all()
    result["payments"] = []
    payment_account_ids = {payment.account_id for payment in payments}
    accessible = set(
        await ctx.session.scalars(
            allowed_accounts(ctx).where(FinancialAccount.id.in_(payment_account_ids))
        )
    )
    if accessible != payment_account_ids:
        raise AppError("NOT_FOUND", "To‘lov hisobi topilmadi", 404)
    for payment in payments:
        result["payments"].append(
            {
                "id": payment.id,
                "account_id": payment.account_id,
                "amount": str(money(payment.amount)),
                "method": payment.method,
                "paid_at": payment.paid_at,
            }
        )
    result["debt_id"] = await ctx.session.scalar(
        select(Debt.id).where(Debt.company_id == ctx.company.id, Debt.sale_id == row.id)
    )
    return result


async def post_sale(request, ctx, payload, key):
    fingerprint = request_hash(payload)
    previous = await previous_operation(ctx, "SALE_CREATE", key, fingerprint)
    if previous:
        return await sale_data(ctx, await get_sale(ctx, operation_id=previous)), True
    warehouse = await get_warehouse(ctx, payload.warehouse_id, active=True)
    if payload.customer_id:
        await get_customer(ctx, payload.customer_id, active=True)
    ids = {line.product_id for line in payload.items}
    products = {
        product.id: product
        for product in await ctx.session.scalars(
            select(Product).where(Product.company_id == ctx.company.id, Product.id.in_(ids))
        )
    }
    if set(products) != ids:
        raise AppError("NOT_FOUND", "Mahsulot topilmadi", 404)
    if any(not product.is_active for product in products.values()):
        raise AppError("PRODUCT_INACTIVE", "Mahsulot faol emas", 409)
    if payload.discount_amount or any(line.discount_amount for line in payload.items):
        require_permission(ctx.membership.role, "sales.discount")
    lines = []
    bases = {}
    for line in payload.items:
        product = products[line.product_id]
        if (
            line.expected_product_version is not None
            and product.version != line.expected_product_version
        ):
            raise AppError(
                "PRODUCT_VERSION_CONFLICT",
                "Mahsulot yangilangan; narxni qayta yuklab, savdoni qayta tekshiring",
                409,
            )
        price = product.sale_price if line.price is None else line.price
        if price != product.sale_price:
            require_permission(ctx.membership.role, "sales.price_override")
        gross, base = line_amount(line.quantity, price, line.discount_amount)
        bases[line.product_id] = base
        lines.append(
            {
                "product": product,
                "quantity": line.quantity,
                "price": price,
                "gross_amount": gross,
                "discount_amount": line.discount_amount,
            }
        )
    allocation = allocate_discount(bases, payload.discount_amount)
    gross = money(sum((line["gross_amount"] for line in lines), ZERO))
    line_discount = money(sum((line["discount_amount"] for line in lines), ZERO))
    total = money(gross - line_discount - payload.discount_amount)
    paid = money(sum((payment.amount for payment in payload.payments), ZERO))
    debt, payment_status = settlement(total, paid, payload.customer_id, payload.due_date)
    # Lock all resources in deterministic order under the existing company lock.
    stocks = await lock_stocks(ctx, {warehouse.id}, ids)
    accounts = await lock_accounts(ctx, [payment.account_id for payment in payload.payments])
    operation = BusinessOperation(company_id=ctx.company.id, actor_id=ctx.user.id, type="SALE")
    ctx.session.add(operation)
    await ctx.session.flush()
    cogs = ZERO
    for line in lines:
        product = line["product"]
        stock = stocks[warehouse.id, product.id]
        cost = outgoing_value(stock.quantity, stock.inventory_value, line["quantity"])
        line["cogs_amount"] = cost
        line["unit_cost_snapshot"] = average(cost, line["quantity"])
        cogs = money(cogs + cost)
        move(ctx, stock, operation, "SALE", -line["quantity"], -cost)
    sale_id = uuid4()
    sale = Sale(
        id=sale_id,
        company_id=ctx.company.id,
        operation_id=operation.id,
        branch_id=warehouse.branch_id,
        warehouse_id=warehouse.id,
        customer_id=payload.customer_id,
        cashier_id=ctx.user.id,
        document_number="S-" + sale_id.hex,
        gross_amount=gross,
        line_discount_amount=line_discount,
        discount_amount=payload.discount_amount,
        total_amount=total,
        paid_amount=paid,
        debt_amount=debt,
        cogs_amount=cogs,
        payment_status=payment_status,
    )
    ctx.session.add(sale)
    await ctx.session.flush()
    for line in lines:
        product = line.pop("product")
        allocated = allocation[product.id]
        ctx.session.add(
            SaleItem(
                company_id=ctx.company.id,
                sale_id=sale.id,
                product_id=product.id,
                product_name=product.name,
                sku=product.sku,
                unit=product.unit,
                allocated_discount=allocated,
                total_amount=money(bases[product.id] - allocated),
                **line,
            )
        )
    for part in payload.payments:
        account = accounts[part.account_id]
        payment = Payment(
            company_id=ctx.company.id,
            operation_id=operation.id,
            account_id=account.id,
            party_id=payload.customer_id,
            amount=part.amount,
            method=account.type,
        )
        ctx.session.add(payment)
        move_money(ctx, account, operation.id, "IN", part.amount, "SALE_PAYMENT")
        await ctx.session.flush()
        ctx.session.add(
            PaymentAllocation(
                company_id=ctx.company.id,
                payment_id=payment.id,
                sale_id=sale.id,
                amount=part.amount,
            )
        )
    if debt:
        ctx.session.add(
            Debt(
                company_id=ctx.company.id,
                operation_id=operation.id,
                party_id=payload.customer_id,
                sale_id=sale.id,
                branch_id=sale.branch_id,
                original_amount=debt,
                remaining_amount=debt,
                due_date=payload.due_date,
            )
        )
    remember(ctx, "SALE_CREATE", key, fingerprint, operation.id)
    audit(
        request,
        ctx,
        "sale.posted",
        sale.id,
        after={
            "operation_id": str(operation.id),
            "total_amount": str(total),
            "paid_amount": str(paid),
            "debt_amount": str(debt),
            "cogs_amount": str(cogs),
        },
    )
    await ctx.session.flush()
    return await sale_data(ctx, sale), False
