"""Allowlisted read tools. Identifiers/scopes come from auth, never from the model."""

from datetime import timedelta
from decimal import Decimal, localcontext
from zoneinfo import ZoneInfo

from sqlalchemy import Date, and_, cast, func, select

from app.core.permissions import PERMISSIONS, require_permission
from app.core.security import now
from app.modules.inventory.models import InventoryStock, Warehouse
from app.modules.products.models import Product
from app.modules.reports import service as reports
from app.modules.reports.domain import amount, percent
from app.modules.reports.schemas import ReportQuery
from app.modules.sales.models import Sale, SaleItem

REPORT_TOOLS = {
    "get_sales_summary": "sales",
    "get_profit_summary": "profit-loss",
    "get_inventory_status": "inventory",
    "get_customer_debts": "debts",
    "get_expense_analysis": "expenses",
    "get_cash_flow": "cashflow",
}


async def top_products(ctx, query):
    period = await reports.prepare(ctx, query)
    revenue = func.sum(SaleItem.total_amount).label("revenue")
    stmt = (
        select(Product.id, Product.name, revenue)
        .join(
            SaleItem,
            and_(SaleItem.product_id == Product.id, SaleItem.company_id == Product.company_id),
        )
        .join(Sale, and_(Sale.id == SaleItem.sale_id, Sale.company_id == SaleItem.company_id))
        .where(*reports.sale_scope(ctx, query, period), Product.company_id == ctx.company.id)
        .group_by(Product.id, Product.name)
        .order_by(revenue.desc(), Product.id)
        .limit(5)
    )
    return dict(
        rows=[
            dict(id=str(r.id), name=r.name, revenue=amount(r.revenue))
            for r in (await ctx.session.execute(stmt))
        ],
        date_from=str(period.date_from),
        date_to=str(period.date_to),
        ranking="REVENUE_DESC",
        limit=5,
    )


async def compare(ctx, query, plan):
    previous = query.model_copy(
        update={"date_from": plan.comparison_from, "date_to": plan.comparison_to}
    )
    if previous.date_from is None or previous.date_to is None:
        period = await reports.prepare(ctx, query)
        end = period.date_from - timedelta(days=1)
        previous = query.model_copy(
            update={"date_to": end, "date_from": end - (period.date_to - period.date_from)}
        )
    current_period, previous_period = (
        await reports.prepare(ctx, query),
        await reports.prepare(ctx, previous),
    )
    names = ["sales", "expenses"]
    if "reports.profit" in PERMISSIONS[ctx.membership.role]:
        names.append("profit-loss")
    metrics = []
    for name in names:
        current = (await reports.build_report(ctx, name, query, current_period))["summary"]
        before = (await reports.build_report(ctx, name, previous, previous_period))["summary"]
        for key in current:
            if key.endswith("percent"):
                continue
            a, b = Decimal(str(current[key])), Decimal(str(before[key]))
            metrics.append(
                dict(
                    metric=f"{name}.{key}",
                    current=str(a),
                    previous=str(b),
                    change=amount(a - b),
                    change_percent=percent(a - b, abs(b)),
                )
            )
    return dict(
        current_period=dict(
            date_from=str(current_period.date_from),
            date_to=str(current_period.date_to),
            days=(current_period.date_to - current_period.date_from).days + 1,
        ),
        previous_period=dict(
            date_from=str(previous_period.date_from),
            date_to=str(previous_period.date_to),
            days=(previous_period.date_to - previous_period.date_from).days + 1,
        ),
        rows=metrics,
        interpretation="DIFFERENCE_ONLY_NOT_CAUSATION",
    )


async def stock_forecast(ctx, branch_id):
    """Transparent baseline, last 28 complete days, at least 14 active sale days/product."""
    today = now().astimezone(ZoneInfo(ctx.company.timezone)).date()
    query = ReportQuery(
        date_from=today - timedelta(days=28), date_to=today - timedelta(days=1), branch_id=branch_id
    )
    period = await reports.prepare(ctx, query)
    sale_day = cast(func.timezone(ctx.company.timezone, Sale.created_at), Date)
    demand = (
        select(
            SaleItem.product_id,
            func.sum(SaleItem.quantity).label("quantity"),
            func.count(func.distinct(sale_day)).label("active_days"),
            func.count(func.distinct(SaleItem.unit)).label("unit_count"),
            func.min(SaleItem.unit).label("unit"),
        )
        .join(Sale, and_(Sale.id == SaleItem.sale_id, Sale.company_id == SaleItem.company_id))
        .where(*reports.sale_scope(ctx, query, period), SaleItem.company_id == ctx.company.id)
        .group_by(SaleItem.product_id)
        .subquery()
    )
    stock = (
        select(InventoryStock.product_id, func.sum(InventoryStock.quantity).label("quantity"))
        .join(
            Warehouse,
            and_(
                Warehouse.id == InventoryStock.warehouse_id,
                Warehouse.company_id == InventoryStock.company_id,
            ),
        )
        .where(*reports.scope(ctx, InventoryStock.company_id, Warehouse.branch_id, query))
        .group_by(InventoryStock.product_id)
        .subquery()
    )
    on_hand = func.coalesce(stock.c.quantity, 0)
    days_left = on_hand * 28 / demand.c.quantity
    eligible = and_(
        demand.c.active_days >= 14, demand.c.unit_count == 1, demand.c.unit == Product.unit
    )
    stmt = (
        select(
            Product.id,
            Product.name,
            Product.unit,
            on_hand.label("on_hand"),
            demand.c.quantity,
            demand.c.active_days,
        )
        .join(demand, demand.c.product_id == Product.id)
        .outerjoin(stock, stock.c.product_id == Product.id)
        .where(
            Product.company_id == ctx.company.id,
            Product.is_active.is_(True),
            eligible,
            days_left <= 5,
        )
        .order_by(days_left, Product.id)
        .limit(5)
    )
    rows = []
    for r in await ctx.session.execute(stmt):
        daily = r.quantity / Decimal(28)
        rows.append(
            dict(
                id=str(r.id),
                name=r.name,
                unit=r.unit,
                on_hand=str(r.on_hand),
                average_daily=str(daily.quantize(Decimal("0.000001"))),
                days_remaining=str((r.on_hand / daily).quantize(Decimal("0.1"))),
                active_sale_days=r.active_days,
            )
        )
    eligible_count = await ctx.session.scalar(
        select(func.count())
        .select_from(Product)
        .join(demand, demand.c.product_id == Product.id)
        .where(Product.company_id == ctx.company.id, Product.is_active.is_(True), eligible)
    )
    return dict(
        date_from=str(query.date_from),
        date_to=str(query.date_to),
        horizon_days=5,
        status="ESTIMATE" if eligible_count else "INSUFFICIENT_HISTORY",
        eligible_products=eligible_count,
        rows=rows,
        method="28_DAY_MEAN_MINIMUM_14_ACTIVE_DAYS",
        assumptions=[
            "CONSTANT_DEMAND",
            "NO_NEW_RECEIPTS",
            "NO_SEASONALITY_MODEL",
            "LOST_SALES_NOT_OBSERVED",
        ],
    )


async def run_tool(ctx, plan, branch_id, locale):
    require_permission(ctx.membership.role, "reports.read")
    query = ReportQuery(
        date_from=plan.date_from, date_to=plan.date_to, branch_id=branch_id, limit=10
    )
    # Validate even a non-report tool's branch argument before querying data.
    await reports.prepare(ctx, query)
    with localcontext() as decimal_context:
        decimal_context.prec = 60
        if plan.tool in REPORT_TOOLS:
            data = await reports.build_report(ctx, REPORT_TOOLS[plan.tool], query)
        elif plan.tool == "get_top_products":
            data = await top_products(ctx, query)
        elif plan.tool == "compare_periods":
            data = await compare(ctx, query, plan)
        elif plan.tool == "get_stock_forecast":
            data = await stock_forecast(ctx, branch_id)
        else:
            return dict(
                type="HELP",
                tool="help",
                text=(
                    "Savdo, foyda, xarajat, qarz, pul oqimi va ombor haqida so‘rang. "
                    "Masalan: Bugungi savdo qancha? Ali akaga 2 million qarz yoz."
                    if locale == "uz"
                    else "Спросите о продажах, прибыли, расходах, долгах, деньгах или складе."
                ),
            )
    forecast = plan.tool == "get_stock_forecast"
    return dict(
        type="FORECAST" if forecast else "ACTUAL",
        tool=plan.tool,
        data=data,
        text=(
            "Bu taxmin; kafolatlangan natija emas."
            if forecast
            else "Hisob bazadagi yozuvlar asosida olindi."
        )
        if locale == "uz"
        else ("Это оценка, а не гарантия." if forecast else "Расчёт основан на записях учёта."),
        currency=ctx.company.currency,
        timezone=ctx.company.timezone,
        branch_id=str(branch_id) if branch_id else None,
        generated_at=now().isoformat(),
        sources=["/api/v1/reports/" + REPORT_TOOLS[plan.tool]]
        if plan.tool in REPORT_TOOLS
        else ["sales", "sale_items", "inventory_stocks"]
        if forecast
        else ["sales", "expenses"],
    )
