from datetime import timedelta
from uuid import UUID

import jwt
from sqlalchemy import select

from app.core.errors import AppError
from app.core.permissions import PERMISSIONS, can_read_cost
from app.core.security import now
from app.core.tenant import branch_filter
from app.modules.cash.models import FinancialAccount
from app.modules.cash.service import account_data, allowed_accounts
from app.modules.companies.models import Branch
from app.modules.companies.service import company_data
from app.modules.customers.models import Party
from app.modules.customers.service import customer_data
from app.modules.debts import service as debts
from app.modules.debts.models import Debt
from app.modules.expenses.models import ExpenseCategory
from app.modules.expenses.service import category_data as expense_category_data
from app.modules.inventory.models import InventoryStock, Warehouse
from app.modules.inventory.service import warehouse_data
from app.modules.products.models import Product, ProductCategory
from app.modules.products.router import category_data, product_data
from app.modules.sync.models import SyncCounter
from app.modules.sync.schemas import payload_digest

RESOURCES = (
    "company",
    "branches",
    "warehouses",
    "product_categories",
    "products",
    "stocks",
    "accounts",
    "customers",
    "suppliers",
    "expense_categories",
    "debts",
)


def encode_cursor(settings, state):
    issued = now()
    ttl = timedelta(days=7) if state["mode"] == "CHECKPOINT" else timedelta(minutes=15)
    return jwt.encode(
        {
            **state,
            "type": "sync_cursor_v1",
            "iss": settings.jwt_issuer,
            "aud": settings.jwt_audience + ":sync",
            "iat": issued,
            "exp": issued + ttl,
        },
        settings.jwt_signing_key.get_secret_value(),
        algorithm="HS256",
    )


def decode_cursor(settings, cursor):
    try:
        state = jwt.decode(
            cursor,
            settings.jwt_signing_key.get_secret_value(),
            algorithms=["HS256"],
            issuer=settings.jwt_issuer,
            audience=settings.jwt_audience + ":sync",
            options={
                "require": [
                    "exp",
                    "iat",
                    "iss",
                    "aud",
                    "type",
                    "company",
                    "user",
                    "device",
                    "scope",
                    "sequence",
                    "mode",
                    "resource",
                ]
            },
        )
        if (
            state["type"] != "sync_cursor_v1"
            or state["mode"] not in {"CHECKPOINT", "SNAPSHOT"}
            or type(state["resource"]) is not int
            or not 0 <= state["resource"] < len(RESOURCES)
            or type(state["sequence"]) is not int
            or state["sequence"] < 0
        ):
            raise ValueError("Invalid cursor")
        if state.get("after"):
            UUID(state["after"])
        return state
    except (jwt.InvalidTokenError, ValueError, TypeError, KeyError):
        raise AppError(
            "RESYNC_REQUIRED", "Keshni qayta yuklang; kutilayotgan amallarni saqlang", 409
        ) from None


async def scope_hash(ctx):
    account_ids = (
        sorted(str(x) for x in await ctx.session.scalars(allowed_accounts(ctx)))
        if "cash.read" in PERMISSIONS[ctx.membership.role]
        else []
    )
    return payload_digest(
        {
            "role": ctx.membership.role,
            "permissions": sorted(PERMISSIONS[ctx.membership.role]),
            "branches": sorted(str(x) for x in ctx.branch_ids)
            if ctx.branch_ids is not None
            else None,
            "accounts": account_ids,
        }
    )


def stock_data(row, ctx):
    data = {k: getattr(row, k) for k in ("id", "warehouse_id", "product_id", "version")}
    data["quantity"] = str(row.quantity)
    if can_read_cost(ctx):
        data.update(average_cost=str(row.average_cost), inventory_value=str(row.inventory_value))
    return data


async def resource_page(ctx, name, after, limit):
    permissions = PERMISSIONS[ctx.membership.role]
    if name == "company":
        return [
            {
                **company_data(ctx.company),
                "role": ctx.membership.role,
                "permissions": sorted(permissions),
                "branch_ids": sorted(str(x) for x in ctx.branch_ids)
                if ctx.branch_ids is not None
                else None,
            }
        ], None
    warehouse_ids = select(Warehouse.id).where(
        Warehouse.company_id == ctx.company.id, branch_filter(ctx, Warehouse.branch_id)
    )
    choices = {
        "branches": (
            Branch,
            "branches.read",
            [branch_filter(ctx, Branch.id)],
            lambda row: {k: getattr(row, k) for k in ("id", "name", "address")},
        ),
        "warehouses": (
            Warehouse,
            "warehouses.read",
            [branch_filter(ctx, Warehouse.branch_id)],
            warehouse_data,
        ),
        "product_categories": (ProductCategory, "products.read", [], category_data),
        "products": (Product, "products.read", [], lambda row: product_data(row, ctx)),
        "stocks": (
            InventoryStock,
            "inventory.read",
            [InventoryStock.warehouse_id.in_(warehouse_ids)],
            lambda row: stock_data(row, ctx),
        ),
        "accounts": (
            FinancialAccount,
            "cash.read",
            [FinancialAccount.id.in_(allowed_accounts(ctx))],
            account_data,
        ),
        "customers": (
            Party,
            "customers.read",
            [Party.is_customer.is_(True)],
            lambda row: customer_data(row, ctx),
        ),
        "suppliers": (
            Party,
            "suppliers.read",
            [Party.is_supplier.is_(True)],
            lambda row: customer_data(row, ctx),
        ),
        "expense_categories": (ExpenseCategory, "expenses.read", [], expense_category_data),
        "debts": (
            Debt,
            "debts.read",
            [*debts.debt_filters(ctx), debts.remaining_expression() > 0],
            None,
        ),
    }
    model, permission, filters, serializer = choices[name]
    if permission not in permissions or (
        name in {"customers", "suppliers"} and ctx.branch_ids == frozenset()
    ):
        return [], None
    query = select(model).where(model.company_id == ctx.company.id, *filters)
    if after:
        query = query.where(model.id > UUID(after))
    rows = (await ctx.session.scalars(query.order_by(model.id).limit(limit + 1))).all()
    next_after = str(rows[limit - 1].id) if len(rows) > limit else None
    rows = rows[:limit]
    if name == "debts":
        balances = await debts.balances(ctx, rows)
        return [debts.debt_data(row, ctx, balances[row.id]) for row in rows], next_after
    return [serializer(row) for row in rows], next_after


async def pull_page(request, ctx, device_id, cursor, limit):
    settings = request.app.state.settings
    sequence = (
        await ctx.session.scalar(
            select(SyncCounter.last_sequence).where(SyncCounter.company_id == ctx.company.id)
        )
        or 0
    )
    scope = await scope_hash(ctx)
    identity = {"company": str(ctx.company.id), "user": str(ctx.user.id), "device": str(device_id)}
    state = {
        **identity,
        "scope": scope,
        "sequence": sequence,
        "mode": "SNAPSHOT",
        "resource": 0,
        "after": None,
    }
    reset = True
    if cursor:
        prior = decode_cursor(settings, cursor)
        if any(prior[k] != v for k, v in identity.items()):
            raise AppError("RESYNC_REQUIRED", "Cursor egasi mos emas", 409)
        if prior["scope"] != scope:
            raise AppError("SYNC_SCOPE_CHANGED", "Vakolat o‘zgargan; eski keshni tozalang", 409)
        if prior["mode"] == "CHECKPOINT":
            if prior["sequence"] == sequence:
                return {
                    "mode": "UNCHANGED",
                    "resource": None,
                    "records": [],
                    "next_cursor": None,
                    "checkpoint": encode_cursor(settings, prior),
                    "complete": True,
                    "reset": False,
                    "sequence": str(sequence),
                    "scope_hash": scope,
                    "server_time": now(),
                }
        else:
            if prior["sequence"] != sequence:
                raise AppError(
                    "RESYNC_REQUIRED", "Ma’lumot o‘zgargan; snapshotni qayta boshlang", 409
                )
            state, reset = prior, False
    name = RESOURCES[state["resource"]]
    records, after = await resource_page(ctx, name, state.get("after"), limit)
    complete = after is None and state["resource"] == len(RESOURCES) - 1
    next_state = {**state, "after": after}
    if after is None and not complete:
        next_state["resource"] += 1
    checkpoint = (
        encode_cursor(settings, {**state, "mode": "CHECKPOINT", "resource": 0, "after": None})
        if complete
        else None
    )
    return {
        "mode": "SNAPSHOT",
        "resource": name,
        "records": records,
        "next_cursor": None if complete else encode_cursor(settings, next_state),
        "checkpoint": checkpoint,
        "complete": complete,
        "reset": reset,
        "sequence": str(sequence),
        "scope_hash": scope,
        "server_time": now(),
    }
