from uuid import UUID

from fastapi import APIRouter, Request, Response

from app.common.api import CompanyHeader, Limit, page
from app.common.responses import success
from app.core.tenant import tenant_transaction
from app.modules.auth.router import Claims
from app.modules.documents import service
from app.modules.documents.models import Document
from app.modules.documents.schemas import DocumentReview

router = APIRouter(prefix="/documents", tags=["documents"])


@router.post(
    "",
    status_code=201,
    openapi_extra={
        "requestBody": {
            "required": True,
            "content": {
                mime: {"schema": {"type": "string", "format": "binary"}}
                for mime in ("image/png", "image/jpeg", "image/webp")
            },
        }
    },
)
async def upload(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    branch_id: UUID,
    client_upload_id: UUID,
):
    data, replayed = await service.upload(request, claims, company_id, branch_id, client_upload_id)
    result = success(data, request.state.request_id)
    result["meta"]["replayed"] = replayed
    return result


@router.get("")
async def documents(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "documents.read") as ctx:
        rows = await page(ctx.session, service.query(ctx), Document, limit, after)
        result = success(
            [await service.data(ctx, row, detail=False) for row in rows[:limit]],
            request.state.request_id,
        )
        result["meta"]["next_cursor"] = str(rows[limit - 1].id) if len(rows) > limit else None
        return result


@router.get("/{document_id}")
async def document(request: Request, claims: Claims, company_id: CompanyHeader, document_id: UUID):
    async with tenant_transaction(request, claims, company_id, "documents.read") as ctx:
        return success(
            await service.data(ctx, await service.get_document(ctx, document_id)),
            request.state.request_id,
        )


@router.get("/{document_id}/file")
async def file(request: Request, claims: Claims, company_id: CompanyHeader, document_id: UUID):
    content = await service.file_bytes(request, claims, company_id, document_id)
    return Response(
        content,
        media_type="image/png",
        headers={
            "Content-Disposition": f'attachment; filename="{document_id}.png"',
            "Cache-Control": "private, no-store",
            "X-Content-Type-Options": "nosniff",
        },
    )


@router.post("/{document_id}/review")
async def review(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    document_id: UUID,
    payload: DocumentReview,
):
    async with tenant_transaction(
        request, claims, company_id, "documents.write", write=True
    ) as ctx:
        data, replayed = await service.review(request, ctx, document_id, payload)
        result = success(data, request.state.request_id)
        result["meta"]["replayed"] = replayed
        return result
