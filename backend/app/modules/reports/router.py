from typing import Annotated, Literal

from fastapi import APIRouter, Query, Request, Response
from starlette.concurrency import run_in_threadpool

from app.common.api import CompanyHeader
from app.common.responses import success
from app.core.errors import AppError
from app.core.tenant import tenant_transaction
from app.modules.auth.router import Claims
from app.modules.reports.exports import pdf_bytes, xlsx_bytes
from app.modules.reports.schemas import ReportName, ReportQuery
from app.modules.reports.service import build_report, dashboard

router = APIRouter(tags=["reports"])
QueryParams = Annotated[ReportQuery, Query()]


@router.get("/dashboard")
async def get_dashboard(
    request: Request, claims: Claims, company_id: CompanyHeader, query: QueryParams
):
    async with tenant_transaction(
        request, claims, company_id, "reports.read", snapshot=True
    ) as ctx:
        data = await dashboard(ctx, query)
    return success(data, request.state.request_id)


@router.get("/reports/{report_name}")
async def get_report(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    report_name: ReportName,
    query: QueryParams,
):
    async with tenant_transaction(
        request, claims, company_id, "reports.read", snapshot=True
    ) as ctx:
        data = await build_report(ctx, report_name, query)
    return success(data, request.state.request_id)


@router.get("/reports/{report_name}/export/{format}")
async def export_report(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    report_name: ReportName,
    format: Literal["xlsx", "pdf"],
    query: QueryParams,
):
    if query.after:
        raise AppError(
            "INVALID_EXPORT", "Eksport to‘liq hisobotni beradi; after ishlatilmaydi", 422
        )
    cap = 1000 if format == "pdf" else 5000
    async with tenant_transaction(
        request, claims, company_id, "reports.read", snapshot=True
    ) as ctx:
        data = await build_report(ctx, report_name, query.model_copy(update={"limit": cap}))
        if data["next_cursor"] or len(data["rows"]) > cap:
            raise AppError("EXPORT_TOO_LARGE", "Eksport uchun davr yoki filialni toraytiring", 422)
    content = await run_in_threadpool(xlsx_bytes if format == "xlsx" else pdf_bytes, data)
    media = (
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        if format == "xlsx"
        else "application/pdf"
    )
    return Response(
        content,
        media_type=media,
        headers={
            "Content-Disposition": (
                f'attachment; filename="{report_name}-{data["date_to"]}.{format}"'
            ),
            "Cache-Control": "no-store",
        },
    )
