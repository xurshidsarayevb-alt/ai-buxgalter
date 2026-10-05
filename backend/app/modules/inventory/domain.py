"""Exact stock valuation; the persisted value, not rounded average, is authoritative."""

from dataclasses import dataclass
from decimal import Decimal, localcontext

from app.common.money import ZERO, average, money, quantity
from app.core.errors import AppError


@dataclass(frozen=True)
class Balance:
    quantity: Decimal
    value: Decimal
    average_cost: Decimal


def apply_delta(old_quantity, old_value, quantity_delta, value_delta):
    with localcontext() as ctx:
        ctx.prec = 50
        new_quantity = quantity(old_quantity + quantity_delta)
        new_value = money(old_value + value_delta)
    if new_quantity < 0 or new_value < 0:
        raise AppError("INSUFFICIENT_STOCK", "Omborda yetarli qoldiq yo‘q", 409)
    if new_quantity == 0 and new_value != 0:
        raise AppError("VALUATION_CONFLICT", "Nol qoldiq qiymati nol bo‘lishi kerak", 409)
    return Balance(new_quantity, new_value, average(new_value, new_quantity))


def incoming_value(amount, cost):
    with localcontext() as ctx:
        ctx.prec = 50
        return money(amount * cost)


def outgoing_value(old_quantity, old_value, amount):
    if amount <= ZERO or amount > old_quantity:
        raise AppError("INSUFFICIENT_STOCK", "Omborda yetarli qoldiq yo‘q", 409)
    if amount == old_quantity:
        return old_value
    with localcontext() as ctx:
        ctx.prec = 50
        return money(old_value * amount / old_quantity)
