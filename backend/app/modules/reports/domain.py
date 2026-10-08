from dataclasses import dataclass
from datetime import UTC, date, datetime, time, timedelta
from decimal import ROUND_HALF_UP, Decimal, localcontext
from zoneinfo import ZoneInfo

from app.core.errors import AppError
from app.core.security import now


def amount(value) -> str:
    # Aggregate totals may legitimately exceed the limit for one posting.
    with localcontext() as ctx:
        ctx.prec = 60
        return format(Decimal(value or 0).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP), "f")


def percent(profit, revenue):
    if not revenue:
        return None
    with localcontext() as ctx:
        ctx.prec = 60
        return amount(profit * 100 / revenue)


@dataclass(frozen=True)
class Period:
    date_from: date
    date_to: date
    start: datetime
    end: datetime
    timezone: str

    @classmethod
    def create(cls, timezone, date_from=None, date_to=None):
        zone = ZoneInfo(timezone)
        today = now().astimezone(zone).date()
        finish = date_to or today
        begin = date_from or finish.replace(day=1)
        if begin.year < 1970 or begin > finish or (finish - begin).days > 365 or finish > today:
            raise AppError("INVALID_PERIOD", "Davr 1–366 kun va kelajakda bo‘lmasligi kerak", 422)
        start = datetime.combine(begin, time.min, zone).astimezone(UTC)
        end = datetime.combine(finish + timedelta(days=1), time.min, zone).astimezone(UTC)
        return cls(begin, finish, start, end, timezone)

    def buckets(self, group_by):
        cursor = self.date_from
        if group_by == "month":
            cursor = cursor.replace(day=1)
        while cursor <= self.date_to:
            yield cursor.isoformat()
            if group_by == "month":
                cursor = (cursor.replace(day=28) + timedelta(days=4)).replace(day=1)
            else:
                cursor += timedelta(days=1)


def age_bucket(due_date, as_of):
    if due_date is None:
        return "NO_DUE_DATE"
    days = (as_of - due_date).days
    if days <= 0:
        return "NOT_DUE"
    if days <= 30:
        return "1_30"
    if days <= 60:
        return "31_60"
    if days <= 90:
        return "61_90"
    return "OVER_90"
