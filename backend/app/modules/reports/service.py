from decimal import Decimal, localcontext

from sqlalchemy import Date, and_, case, cast, func, select

from app.core.permissions import can_read_cost, require_permission
from app.core.tenant import branch_filter
from app.modules.cash.models import FinancialAccount, MoneyTransaction
from app.modules.cash.service import account_scope
from app.modules.customers.models import Party
from app.modules.debts.models import Debt, DebtPayment
from app.modules.debts.service import debt_filters, settlement_effect, validate_branch
from app.modules.expenses.models import Expense, ExpenseCategory
from app.modules.inventory.models import InventoryTransaction, Warehouse
from app.modules.products.models import Product
from app.modules.reports.domain import Period, age_bucket, amount, percent
from app.modules.sales.models import Sale, SaleItem


def scope(ctx, company_column, branch_column, query):
    result = [company_column == ctx.company.id, branch_filter(ctx, branch_column)]
    if query.branch_id:
        result.append(branch_column == query.branch_id)
    return result


def sum_(expression):
    return func.coalesce(func.sum(expression), 0)


async def prepare(ctx, query):
    if query.branch_id:
        await validate_branch(ctx, query.branch_id)
    return Period.create(ctx.company.timezone, query.date_from, query.date_to)


def sale_scope(ctx, query, period):
    return [
        *scope(ctx, Sale.company_id, Sale.branch_id, query),
        Sale.created_at >= period.start,
        Sale.created_at < period.end,
    ]


async def sales_summary(ctx, query, period):
    cols = [
        func.count(Sale.id),
        sum_(Sale.total_amount),
        sum_(Sale.paid_amount),
        sum_(Sale.debt_amount),
    ]
    if can_read_cost(ctx):
        cols.append(sum_(Sale.cogs_amount))
    row = (await ctx.session.execute(select(*cols).where(*sale_scope(ctx, query, period)))).one()
    result = dict(
        sale_count=row[0],
        revenue=amount(row[1]),
        paid_at_sale=amount(row[2]),
        credit_at_sale=amount(row[3]),
    )
    if can_read_cost(ctx):
        result.update(
            cogs=amount(row[4]),
            gross_profit=amount(row[1] - row[4]),
            margin_percent=percent(row[1] - row[4], row[1]),
        )
    return result


async def sales_report(ctx, query, period):
    bucket = cast(
        func.date_trunc(query.group_by, func.timezone(period.timezone, Sale.created_at)), Date
    )
    cols = [bucket, func.count(Sale.id), sum_(Sale.total_amount)]
    if can_read_cost(ctx):
        cols.append(sum_(Sale.cogs_amount))
    records = (
        await ctx.session.execute(
            select(*cols).where(*sale_scope(ctx, query, period)).group_by(bucket)
        )
    ).all()
    grouped = {str(row[0]): row for row in records}
    rows = []
    for key in period.buckets(query.group_by):
        row = grouped.get(key, (None, 0, Decimal(0), Decimal(0)))
        item = dict(period=key, sale_count=row[1], revenue=amount(row[2]))
        if can_read_cost(ctx):
            item.update(cogs=amount(row[3]), gross_profit=amount(row[2] - row[3]))
        rows.append(item)
    return dict(summary=await sales_summary(ctx, query, period), rows=rows, next_cursor=None)


def expense_scope(ctx, query, period):
    return [
        *scope(ctx, Expense.company_id, Expense.branch_id, query),
        Expense.date >= period.date_from,
        Expense.date <= period.date_to,
    ]


async def expenses_report(ctx, query, period):
    filters = expense_scope(ctx, query, period)
    count, total = (
        await ctx.session.execute(
            select(func.count(Expense.id), sum_(Expense.amount)).where(*filters)
        )
    ).one()
    base = (
        select(
            Expense.category_id.label("id"),
            sum_(Expense.amount).label("amount"),
            func.count(Expense.id).label("expense_count"),
        )
        .where(*filters)
        .group_by(Expense.category_id)
        .subquery()
    )
    stmt = select(base, ExpenseCategory.name).join(
        ExpenseCategory,
        and_(ExpenseCategory.id == base.c.id, ExpenseCategory.company_id == ctx.company.id),
    )
    if query.after:
        stmt = stmt.where(base.c.id > query.after)
    records = (
        (await ctx.session.execute(stmt.order_by(base.c.id).limit(query.limit + 1)))
        .mappings()
        .all()
    )
    return dict(
        summary=dict(expense_count=count, expenses=amount(total)),
        rows=[
            dict(
                id=str(r["id"]),
                category=r["name"],
                expense_count=r["expense_count"],
                amount=amount(r["amount"]),
            )
            for r in records[: query.limit]
        ],
        next_cursor=str(records[query.limit - 1]["id"]) if len(records) > query.limit else None,
    )


async def profit_report(ctx, query, period):
    require_permission(ctx.membership.role, "reports.profit")
    sales = await sales_summary(ctx, query, period)
    expenses = await ctx.session.scalar(
        select(sum_(Expense.amount)).where(*expense_scope(ctx, query, period))
    )
    adjustments = await ctx.session.scalar(
        select(sum_(InventoryTransaction.value_delta))
        .join(
            Warehouse,
            and_(
                Warehouse.id == InventoryTransaction.warehouse_id,
                Warehouse.company_id == InventoryTransaction.company_id,
            ),
        )
        .where(
            *scope(ctx, InventoryTransaction.company_id, Warehouse.branch_id, query),
            InventoryTransaction.created_at >= period.start,
            InventoryTransaction.created_at < period.end,
            InventoryTransaction.type.in_(["WRITE_OFF", "ADJUSTMENT"]),
        )
    )
    result = dict(
        revenue=sales["revenue"],
        cogs=sales["cogs"],
        gross_profit=sales["gross_profit"],
        expenses=amount(expenses),
        inventory_adjustment_result=amount(adjustments),
        operating_result=amount(Decimal(sales["gross_profit"]) - expenses + adjustments),
    )
    return dict(
        summary=result, rows=[dict(metric=k, amount=v) for k, v in result.items()], next_cursor=None
    )


async def cashflow_report(ctx, query, period):
    m = MoneyTransaction
    signed = case((m.direction == "IN", m.amount), else_=-m.amount)
    inside = and_(m.created_at >= period.start, m.created_at < period.end)
    operation = and_(inside, m.kind.notin_(["OPENING", "TRANSFER"]))
    columns = {
        "opening": sum_(case((m.created_at < period.start, signed), else_=0)),
        "opening_entries": sum_(case((and_(inside, m.kind == "OPENING"), signed), else_=0)),
        "inflow": sum_(case((and_(operation, m.direction == "IN"), m.amount), else_=0)),
        "outflow": sum_(case((and_(operation, m.direction == "OUT"), m.amount), else_=0)),
        "transfer_in": sum_(
            case((and_(inside, m.kind == "TRANSFER", m.direction == "IN"), m.amount), else_=0)
        ),
        "transfer_out": sum_(
            case((and_(inside, m.kind == "TRANSFER", m.direction == "OUT"), m.amount), else_=0)
        ),
        "closing": sum_(signed),
    }
    ledger = (
        select(m.account_id, *(v.label(k) for k, v in columns.items()))
        .where(m.company_id == ctx.company.id, m.created_at < period.end)
        .group_by(m.account_id)
        .subquery()
    )
    filters = [*account_scope(ctx), FinancialAccount.created_at < period.end]
    if query.branch_id:
        filters.append(FinancialAccount.branch_id == query.branch_id)
    stmt = (
        select(
            FinancialAccount.id,
            FinancialAccount.name,
            FinancialAccount.type,
            *(func.coalesce(ledger.c[k], 0).label(k) for k in columns),
        )
        .outerjoin(ledger, ledger.c.account_id == FinancialAccount.id)
        .where(*filters)
    )
    all_accounts = stmt.subquery()
    totals = (
        (await ctx.session.execute(select(*(sum_(all_accounts.c[k]).label(k) for k in columns))))
        .mappings()
        .one()
    )
    if query.after:
        stmt = stmt.where(FinancialAccount.id > query.after)
    records = (
        (await ctx.session.execute(stmt.order_by(FinancialAccount.id).limit(query.limit + 1)))
        .mappings()
        .all()
    )
    summary = {k: amount(v) for k, v in totals.items()}
    summary["net_operating_cash"] = amount(totals["inflow"] - totals["outflow"])
    rows = [
        dict(
            id=str(r["id"]), account=r["name"], type=r["type"], **{k: amount(r[k]) for k in columns}
        )
        for r in records[: query.limit]
    ]
    return dict(
        summary=summary,
        rows=rows,
        next_cursor=str(records[query.limit - 1]["id"]) if len(records) > query.limit else None,
    )


async def debts_report(ctx, query, period):
    paid = (
        select(DebtPayment.debt_id, sum_(settlement_effect()).label("paid"))
        .where(DebtPayment.company_id == ctx.company.id, DebtPayment.created_at < period.end)
        .group_by(DebtPayment.debt_id)
        .subquery()
    )
    remaining = Debt.original_amount - func.coalesce(paid.c.paid, 0)
    filters = [*debt_filters(ctx), Debt.created_at < period.end, remaining > 0]
    if query.branch_id:
        filters.append(Debt.branch_id == query.branch_id)
    base = (
        select(Debt.id, Debt.party_id, Debt.type, Debt.due_date, remaining.label("remaining"))
        .outerjoin(paid, paid.c.debt_id == Debt.id)
        .where(*filters)
        .subquery()
    )
    age = case(
        (base.c.due_date.is_(None), "NO_DUE_DATE"),
        (base.c.due_date >= period.date_to, "NOT_DUE"),
        ((period.date_to - base.c.due_date) <= 30, "1_30"),
        ((period.date_to - base.c.due_date) <= 60, "31_60"),
        ((period.date_to - base.c.due_date) <= 90, "61_90"),
        else_="OVER_90",
    )
    grouped = (
        await ctx.session.execute(
            select(base.c.type, age, sum_(base.c.remaining), func.count()).group_by(
                base.c.type, age
            )
        )
    ).all()
    summary = dict(
        receivable="0.00",
        payable="0.00",
        overdue_receivable="0.00",
        overdue_payable="0.00",
        debt_count=0,
    )
    aging = []
    for kind, bucket, value, count in grouped:
        key = kind.lower()
        summary[key] = amount(Decimal(summary[key]) + value)
        summary["debt_count"] += count
        if bucket not in {"NO_DUE_DATE", "NOT_DUE"}:
            summary["overdue_" + key] = amount(Decimal(summary["overdue_" + key]) + value)
        aging.append(dict(type=kind, bucket=bucket, amount=amount(value), count=count))
    stmt = select(base, Party.name).join(
        Party, and_(Party.id == base.c.party_id, Party.company_id == ctx.company.id)
    )
    if query.after:
        stmt = stmt.where(base.c.id > query.after)
    records = (
        (await ctx.session.execute(stmt.order_by(base.c.id).limit(query.limit + 1)))
        .mappings()
        .all()
    )
    rows = [
        dict(
            id=str(r["id"]),
            party=r["name"],
            type=r["type"],
            due_date=str(r["due_date"]) if r["due_date"] else None,
            remaining=amount(r["remaining"]),
            age_bucket=age_bucket(r["due_date"], period.date_to),
        )
        for r in records[: query.limit]
    ]
    return dict(
        summary=summary,
        aging=sorted(aging, key=lambda r: (r["type"], r["bucket"])),
        rows=rows,
        next_cursor=str(records[query.limit - 1]["id"]) if len(records) > query.limit else None,
    )


async def inventory_report(ctx, query, period):
    t = InventoryTransaction
    cols = [t.product_id, sum_(t.quantity_delta).label("quantity")]
    if can_read_cost(ctx):
        cols.append(sum_(t.value_delta).label("inventory_value"))
    stock = (
        select(*cols)
        .join(Warehouse, and_(Warehouse.id == t.warehouse_id, Warehouse.company_id == t.company_id))
        .where(*scope(ctx, t.company_id, Warehouse.branch_id, query), t.created_at < period.end)
        .group_by(t.product_id)
        .subquery()
    )
    stmt = select(
        Product.id,
        Product.name,
        Product.sku,
        Product.unit,
        Product.minimum_stock,
        stock.c.quantity,
        (stock.c.quantity <= Product.minimum_stock).label("low_stock"),
    )
    if can_read_cost(ctx):
        stmt = stmt.add_columns(stock.c.inventory_value)
    stmt = stmt.join(stock, stock.c.product_id == Product.id).where(
        Product.company_id == ctx.company.id
    )
    all_rows = stmt.subquery()
    total_columns = [func.count(), sum_(case((all_rows.c.low_stock, 1), else_=0))]
    if can_read_cost(ctx):
        total_columns.append(sum_(all_rows.c.inventory_value))
    total = (await ctx.session.execute(select(*total_columns).select_from(all_rows))).one()
    summary = dict(product_count=total[0], low_stock_count=int(total[1]))
    if can_read_cost(ctx):
        summary["inventory_value"] = amount(total[2])
    if query.after:
        stmt = stmt.where(Product.id > query.after)
    records = (
        (await ctx.session.execute(stmt.order_by(Product.id).limit(query.limit + 1)))
        .mappings()
        .all()
    )
    rows = []
    for r in records[: query.limit]:
        item = dict(
            id=str(r["id"]),
            product=r["name"],
            sku=r["sku"],
            unit=r["unit"],
            quantity=format(r["quantity"], "f"),
            minimum_stock=format(r["minimum_stock"], "f"),
            low_stock=r["low_stock"],
        )
        if can_read_cost(ctx):
            item["inventory_value"] = amount(r["inventory_value"])
        rows.append(item)
    return dict(
        summary=summary,
        rows=rows,
        next_cursor=str(records[query.limit - 1]["id"]) if len(records) > query.limit else None,
    )


async def products_report(ctx, query, period):
    # Sum immutable sale-line monetary snapshots; never add quantities with different units.
    cols = [SaleItem.product_id, sum_(SaleItem.total_amount).label("revenue")]
    if can_read_cost(ctx):
        cols.append(sum_(SaleItem.cogs_amount).label("cogs"))
    grouped = (
        select(*cols)
        .join(Sale, and_(Sale.id == SaleItem.sale_id, Sale.company_id == SaleItem.company_id))
        .where(SaleItem.company_id == ctx.company.id, *sale_scope(ctx, query, period))
        .group_by(SaleItem.product_id)
        .subquery()
    )
    stmt = (
        select(Product.id, Product.name, Product.sku, grouped.c.revenue)
        .join(grouped, grouped.c.product_id == Product.id)
        .where(Product.company_id == ctx.company.id)
    )
    if can_read_cost(ctx):
        stmt = stmt.add_columns(grouped.c.cogs)
    if query.after:
        stmt = stmt.where(Product.id > query.after)
    records = (
        (await ctx.session.execute(stmt.order_by(Product.id).limit(query.limit + 1)))
        .mappings()
        .all()
    )
    rows = []
    for r in records[: query.limit]:
        item = dict(id=str(r["id"]), product=r["name"], sku=r["sku"], revenue=amount(r["revenue"]))
        if can_read_cost(ctx):
            item.update(
                cogs=amount(r["cogs"]),
                gross_profit=amount(r["revenue"] - r["cogs"]),
                margin_percent=percent(r["revenue"] - r["cogs"], r["revenue"]),
            )
        rows.append(item)
    return dict(
        summary=await sales_summary(ctx, query, period),
        rows=rows,
        next_cursor=str(records[query.limit - 1]["id"]) if len(records) > query.limit else None,
    )


REPORTS = {
    "sales": sales_report,
    "expenses": expenses_report,
    "profit-loss": profit_report,
    "cashflow": cashflow_report,
    "debts": debts_report,
    "inventory": inventory_report,
    "product-sales": products_report,
    "product-profitability": products_report,
}


async def build_report(ctx, name, query, period=None):
    require_permission(ctx.membership.role, "reports.read")
    if name in {"profit-loss", "product-profitability"}:
        require_permission(ctx.membership.role, "reports.profit")
    period = period or await prepare(ctx, query)
    with localcontext() as decimal_context:
        decimal_context.prec = 60
        result = await REPORTS[name](ctx, query, period)
    result.update(
        report=name,
        company=ctx.company.name,
        currency=ctx.company.currency,
        date_from=str(period.date_from),
        date_to=str(period.date_to),
        timezone=period.timezone,
        branch_id=str(query.branch_id) if query.branch_id else None,
        scope="ALL" if ctx.branch_ids is None else "ASSIGNED",
        basis="AS_OF_DATE_TO" if name in {"debts", "inventory"} else "PERIOD",
        generated_at=(await ctx.session.scalar(select(func.now()))).isoformat(),
    )
    return result


async def dashboard(ctx, query):
    period = await prepare(ctx, query)
    result = dict(
        period=dict(
            date_from=str(period.date_from), date_to=str(period.date_to), timezone=period.timezone
        ),
        currency=ctx.company.currency,
    )
    for name in ("sales", "expenses", "cashflow", "debts", "inventory"):
        report = await build_report(ctx, name, query, period)
        result[name] = report["summary"]
        if name == "sales":
            result["sales_series"] = report["rows"]
    if can_read_cost(ctx):
        result["profit_loss"] = (await build_report(ctx, "profit-loss", query, period))["summary"]
    return result
