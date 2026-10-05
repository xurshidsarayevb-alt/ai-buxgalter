from typing import Annotated
from uuid import UUID

from fastapi import Header, Query, Request

from app.common.responses import success

CompanyHeader = Annotated[UUID, Header(alias="X-Company-ID")]
Limit = Annotated[int, Query(ge=1, le=100)]
IdempotencyKey = Annotated[
    str, Header(alias="Idempotency-Key", min_length=8, max_length=128, pattern=r"^[A-Za-z0-9_-]+$")
]


def paginated(request: Request, rows, limit: int, serializer):
    response = success([serializer(row) for row in rows[:limit]], request.state.request_id)
    response["meta"]["next_cursor"] = str(rows[limit - 1].id) if len(rows) > limit else None
    return response


async def page(db, query, model, limit, after):
    if after:
        query = query.where(model.id > after)
    return (await db.scalars(query.order_by(model.id).limit(limit + 1))).all()
