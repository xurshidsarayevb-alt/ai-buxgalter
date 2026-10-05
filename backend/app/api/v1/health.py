from typing import Literal

from fastapi import APIRouter, Request
from pydantic import BaseModel

from app.common.responses import ErrorResponse, SuccessResponse, success
from app.core.errors import AppError

router = APIRouter(prefix="/health", tags=["health"])


class HealthData(BaseModel):
    status: Literal["alive", "ready"]


@router.get("/live", response_model=SuccessResponse[HealthData])
async def live(request: Request):
    return success({"status": "alive"}, request.state.request_id)


@router.get(
    "/ready",
    response_model=SuccessResponse[HealthData],
    responses={503: {"model": ErrorResponse}},
)
async def ready(request: Request):
    resources = request.app.state.resources
    if not await resources.ready(request.app.state.settings.dependency_timeout_seconds):
        raise AppError("SERVICE_NOT_READY", "Xizmat vaqtincha tayyor emas", 503)
    return success({"status": "ready"}, request.state.request_id)
