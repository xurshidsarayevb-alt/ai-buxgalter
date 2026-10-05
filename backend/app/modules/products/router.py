from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query, Request
from sqlalchemy import or_, select
from sqlalchemy.exc import IntegrityError

from app.common.api import CompanyHeader, Limit, page, paginated
from app.common.responses import success
from app.core.errors import AppError
from app.core.permissions import can_read_cost, require_permission
from app.core.security import now
from app.core.tenant import require_all_scope, tenant_transaction
from app.modules.auth.router import Claims
from app.modules.companies.service import audit
from app.modules.products.models import Product, ProductCategory
from app.modules.products.schemas import CategoryCreate, ProductCreate, ProductUpdate

router = APIRouter(tags=["products"])


def product_data(row, ctx):
    data = {
        key: getattr(row, key)
        for key in (
            "id",
            "sku",
            "barcode",
            "name",
            "description",
            "category_id",
            "unit",
            "is_active",
            "version",
            "created_at",
            "updated_at",
        )
    }
    for key in ("sale_price", "minimum_stock"):
        data[key] = str(getattr(row, key))
    if can_read_cost(ctx):
        data["purchase_price"] = str(row.purchase_price)
    return data


def category_data(row):
    return {"id": row.id, "name": row.name, "parent_id": row.parent_id}


async def category_exists(ctx, category_id):
    if category_id and not await ctx.session.scalar(
        select(ProductCategory.id).where(
            ProductCategory.company_id == ctx.company.id, ProductCategory.id == category_id
        )
    ):
        raise AppError("NOT_FOUND", "Kategoriya topilmadi", 404)


async def flush_catalog(ctx):
    try:
        await ctx.session.flush()
    except IntegrityError:
        raise AppError("CATALOG_CONFLICT", "SKU, barkod yoki kategoriya nomi band", 409) from None


@router.get("/product-categories")
async def categories(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "products.read") as ctx:
        rows = await page(
            ctx.session,
            select(ProductCategory).where(ProductCategory.company_id == company_id),
            ProductCategory,
            limit,
            after,
        )
        result = paginated(request, rows, limit, category_data)
    return result


@router.post("/product-categories", status_code=201)
async def create_category(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: CategoryCreate
):
    async with tenant_transaction(request, claims, company_id, "products.write", write=True) as ctx:
        require_all_scope(ctx)
        await category_exists(ctx, payload.parent_id)
        row = ProductCategory(company_id=company_id, **payload.model_dump())
        ctx.session.add(row)
        await flush_catalog(ctx)
        audit(request, ctx, "category.created", row.id, after={"name": row.name})
        result = category_data(row)
    return success(result, request.state.request_id)


@router.get("/products")
async def products(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
    q: Annotated[str | None, Query(min_length=1, max_length=200)] = None,
    category_id: UUID | None = None,
    is_active: bool | None = None,
):
    async with tenant_transaction(request, claims, company_id, "products.read") as ctx:
        query = select(Product).where(Product.company_id == company_id)
        if q:
            query = query.where(
                or_(
                    Product.name.icontains(q, autoescape=True),
                    Product.sku.icontains(q, autoescape=True),
                    Product.barcode == q,
                )
            )
        if category_id:
            query = query.where(Product.category_id == category_id)
        if is_active is not None:
            query = query.where(Product.is_active == is_active)
        rows = await page(ctx.session, query, Product, limit, after)
        result = paginated(request, rows, limit, lambda row: product_data(row, ctx))
    return result


@router.get("/products/{product_id}")
async def product(request: Request, claims: Claims, company_id: CompanyHeader, product_id: UUID):
    async with tenant_transaction(request, claims, company_id, "products.read") as ctx:
        row = await get_product(ctx, product_id)
        result = product_data(row, ctx)
    return success(result, request.state.request_id)


async def get_product(ctx, product_id):
    row = await ctx.session.scalar(
        select(Product).where(Product.company_id == ctx.company.id, Product.id == product_id)
    )
    if not row:
        raise AppError("NOT_FOUND", "Mahsulot topilmadi", 404)
    return row


@router.post("/products", status_code=201)
async def create_product(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: ProductCreate
):
    async with tenant_transaction(request, claims, company_id, "products.write", write=True) as ctx:
        require_all_scope(ctx)
        if "purchase_price" in payload.model_fields_set:
            require_permission(ctx.membership.role, "inventory.cost.read")
        await category_exists(ctx, payload.category_id)
        row = Product(company_id=company_id, **payload.model_dump())
        ctx.session.add(row)
        await flush_catalog(ctx)
        audit(request, ctx, "product.created", row.id, after={"sku": row.sku, "name": row.name})
        result = product_data(row, ctx)
    return success(result, request.state.request_id)


@router.patch("/products/{product_id}")
async def update_product(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    product_id: UUID,
    payload: ProductUpdate,
):
    async with tenant_transaction(request, claims, company_id, "products.write", write=True) as ctx:
        require_all_scope(ctx)
        if "purchase_price" in payload.model_fields_set:
            require_permission(ctx.membership.role, "inventory.cost.read")
        row = await get_product(ctx, product_id)
        if row.version != payload.version:
            raise AppError("VERSION_CONFLICT", "Ma’lumot yangilangan; qayta yuklang", 409)
        await category_exists(ctx, payload.category_id)
        fields = payload.model_dump(exclude_unset=True, exclude={"version"})
        before = {k: str(getattr(row, k)) if getattr(row, k) is not None else None for k in fields}
        for key, value in fields.items():
            setattr(row, key, value)
        row.version += 1
        row.updated_at = now()
        await flush_catalog(ctx)
        audit(
            request,
            ctx,
            "product.updated",
            row.id,
            before,
            {k: str(v) if v is not None else None for k, v in fields.items()},
        )
        result = product_data(row, ctx)
    return success(result, request.state.request_id)
