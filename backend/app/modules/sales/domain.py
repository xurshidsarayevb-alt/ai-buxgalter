from decimal import Decimal, localcontext

from app.common.money import ZERO, money
from app.core.errors import AppError


def line_amount(quantity, price, discount):
    with localcontext() as ctx:
        ctx.prec = 50
        gross = money(quantity * price)
    if discount > gross:
        raise AppError("DISCOUNT_EXCEEDS_TOTAL", "Chegirma satr summasidan katta", 422)
    return gross, money(gross - discount)


def allocate_discount(bases: dict, discount: Decimal):
    """Largest-remainder apportionment in integer cents; stable UUID tie break."""
    total = money(sum(bases.values(), ZERO))
    if discount > total:
        raise AppError("DISCOUNT_EXCEEDS_TOTAL", "Chegirma jami summadan katta", 422)
    allocations = {key: ZERO for key in bases}
    if discount == 0:
        return allocations
    cents = {key: int(value * 100) for key, value in bases.items()}
    denominator = sum(cents.values())
    budget = int(discount * 100)
    parts = {key: divmod(budget * value, denominator) for key, value in cents.items()}
    left = budget - sum(whole for whole, _ in parts.values())
    ranking = sorted(parts, key=lambda key: (-parts[key][1], str(key)))
    bonuses = set(ranking[:left])
    return {key: Decimal(whole + (key in bonuses)) / 100 for key, (whole, _) in parts.items()}


def settlement(total, paid, customer_id, due_date):
    if paid > total:
        raise AppError("OVERPAYMENT", "To‘lov savdo summasidan katta; sof summani kiriting", 422)
    debt = money(total - paid)
    if debt and not customer_id:
        raise AppError("CREDIT_CUSTOMER_REQUIRED", "Nasiya savdosi uchun mijoz kerak", 422)
    if not debt and due_date is not None:
        raise AppError(
            "DUE_DATE_NOT_ALLOWED", "To‘liq to‘langan savdoga qarz muddati kerak emas", 422
        )
    status = "PAID" if debt == 0 else ("PARTIAL" if paid else "UNPAID")
    return debt, status
