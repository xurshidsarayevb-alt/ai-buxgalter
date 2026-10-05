from typing import Any, Literal

from pydantic import BaseModel, Field


class Meta(BaseModel):
    request_id: str


class SuccessResponse[T](BaseModel):
    success: Literal[True] = True
    data: T
    meta: Meta


class ErrorDetail(BaseModel):
    code: str
    message: str
    fields: list[dict[str, Any]] = Field(default_factory=list)


class ErrorResponse(BaseModel):
    success: Literal[False] = False
    error: ErrorDetail
    meta: Meta


def success(data: Any, request_id: str) -> dict[str, Any]:
    return {"success": True, "data": data, "meta": {"request_id": request_id}}
