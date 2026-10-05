import re
from decimal import ROUND_HALF_UP, Decimal, localcontext
from typing import Annotated

from pydantic import BeforeValidator, Field

from app.core.errors import AppError

ZERO = Decimal("0")
CENT = Decimal("0.01")
COST_TICK = Decimal("0.00000001")
MAX_MONEY = Decimal("9999999999999999.99")
MAX_QUANTITY = Decimal("999999999999.999999")
MAX_COST = Decimal("9999999999999999.99999999")


def exact_input(value):
    if isinstance(value, (float, bool)):
        raise ValueError("Pul va miqdorni decimal string yoki butun son bilan yuboring")
    if isinstance(value, str):
        # Bound expansion before Decimal/Pydantic normalization (e.g. 0e-999999999).
        if len(value) > 64 or not re.fullmatch(r"[+-]?[0-9]+(?:\.[0-9]+)?", value):
            raise ValueError("Oddiy decimal yozuvi kerak; eksponent va ajratgich ishlatmang")
    if isinstance(value, Decimal) and (
        not value.is_finite() or abs(value.as_tuple().exponent) > 64
    ):
        raise ValueError("Decimal qiymati chegaradan tashqarida")
    return value


Money = Annotated[
    Decimal, BeforeValidator(exact_input), Field(ge=0, max_digits=18, decimal_places=2)
]
Quantity = Annotated[
    Decimal, BeforeValidator(exact_input), Field(ge=0, max_digits=18, decimal_places=6)
]
PositiveQuantity = Annotated[Quantity, Field(gt=0)]
Cost = Annotated[
    Decimal, BeforeValidator(exact_input), Field(ge=0, max_digits=24, decimal_places=8)
]


def money(value: Decimal) -> Decimal:
    with localcontext() as ctx:
        ctx.prec = 50
        result = value.quantize(CENT, rounding=ROUND_HALF_UP)
    if not result.is_finite() or abs(result) > MAX_MONEY:
        raise AppError("AMOUNT_OUT_OF_RANGE", "Pul qiymati ruxsat etilgan chegaradan katta", 422)
    return result


def quantity(value: Decimal) -> Decimal:
    if not value.is_finite() or abs(value) > MAX_QUANTITY:
        raise AppError("QUANTITY_OUT_OF_RANGE", "Miqdor ruxsat etilgan chegaradan katta", 422)
    return value


def average(value: Decimal, amount: Decimal) -> Decimal:
    if not amount:
        return ZERO.quantize(COST_TICK)
    with localcontext() as ctx:
        ctx.prec = 50
        result = (value / amount).quantize(COST_TICK, rounding=ROUND_HALF_UP)
    if result > MAX_COST:
        raise AppError("COST_OUT_OF_RANGE", "Birlik tannarxi chegaradan katta", 422)
    return result
