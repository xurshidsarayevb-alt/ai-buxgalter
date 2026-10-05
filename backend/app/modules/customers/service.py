from sqlalchemy import select

from app.core.errors import AppError
from app.core.permissions import PERMISSIONS
from app.modules.customers.models import Party


def require_customer_scope(ctx):
    if ctx.branch_ids is not None and not ctx.branch_ids:
        raise AppError("FORBIDDEN", "Avval filial vakolatini biriktiring", 403)


def customer_data(row, ctx):
    data = {
        key: getattr(row, key)
        for key in ("id", "name", "phone", "is_active", "version", "created_at")
    }
    if "customers.private.read" in PERMISSIONS[ctx.membership.role]:
        data.update(address=row.address, notes=row.notes)
    return data


def validate_customer_fields(ctx, fields):
    if ctx.membership.role == "CASHIER" and fields & {"address", "notes", "is_active"}:
        raise AppError("FORBIDDEN", "Bu mijoz maydonlarini o‘zgartirishga ruxsat yo‘q", 403)


async def get_customer(ctx, customer_id, *, active=False):
    row = await ctx.session.scalar(
        select(Party).where(
            Party.company_id == ctx.company.id, Party.id == customer_id, Party.is_customer.is_(True)
        )
    )
    if not row:
        raise AppError("NOT_FOUND", "Mijoz topilmadi", 404)
    if active and not row.is_active:
        raise AppError("CUSTOMER_INACTIVE", "Mijoz faol emas", 409)
    return row
