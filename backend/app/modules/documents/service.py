import asyncio
import hashlib
import logging
from uuid import uuid4

from redis.exceptions import RedisError
from sqlalchemy import or_, select
from sqlalchemy.exc import IntegrityError

from app.core.errors import AppError
from app.core.rate_limit import SCRIPT
from app.core.security import private_bucket
from app.core.tenant import branch_filter, require_branch, tenant_transaction
from app.modules.ai import actions
from app.modules.ai.models import AIAction
from app.modules.ai.schemas import ActionInput, ExpenseProposal
from app.modules.companies.service import audit
from app.modules.debts.service import validate_branch
from app.modules.documents.models import Document
from app.modules.documents.ocr import TesseractProvider, normalize_image
from app.modules.documents.storage import key, storage

logger = logging.getLogger(__name__)


def query(ctx):
    return select(Document).where(
        Document.company_id == ctx.company.id,
        Document.user_id == ctx.user.id,
        branch_filter(ctx, Document.branch_id),
    )


async def get_document(ctx, document_id):
    row = await ctx.session.scalar(query(ctx).where(Document.id == document_id))
    if not row:
        raise AppError("NOT_FOUND", "Hujjat topilmadi", 404)
    return row


async def data(ctx, row, *, detail=True):
    result = {
        name: getattr(row, name)
        for name in (
            "id",
            "branch_id",
            "client_upload_id",
            "file_size",
            "provider",
            "action_id",
            "version",
            "created_at",
        )
    }
    result["status"] = "READY_FOR_REVIEW"
    if row.action_id:
        result["status"] = await ctx.session.scalar(
            select(AIAction.status).where(AIAction.id == row.action_id)
        )
    if detail:
        result["extraction"] = row.extraction
    return result


async def existing(ctx, client_upload_id, source_hash, branch_id):
    rows = list(
        await ctx.session.scalars(
            select(Document).where(
                Document.company_id == ctx.company.id,
                Document.user_id == ctx.user.id,
                or_(
                    Document.client_upload_id == client_upload_id,
                    Document.source_hash == source_hash,
                ),
            )
        )
    )
    rows.sort(key=lambda r: r.client_upload_id != client_upload_id)
    if rows:
        row = rows[0]
        require_branch(ctx, row.branch_id)
        if row.source_hash != source_hash or row.branch_id != branch_id:
            raise AppError(
                "IDEMPOTENCY_CONFLICT", "Rasm yoki filial avvalgi hujjatga mos emas", 409
            )
        return row
    return None


async def limit_upload(request, ctx):
    settings = request.app.state.settings
    bucket = "ocr-limit:" + private_bucket(settings, f"{ctx.user.id}:{ctx.company.id}")
    try:
        count = await request.app.state.resources.redis.eval(SCRIPT, 1, bucket, 60)
        if count > settings.ocr_requests_per_minute:
            raise AppError("RATE_LIMITED", "Bir daqiqadan keyin qayta urinib ko‘ring", 429)
    except RedisError:
        raise AppError("OCR_UNAVAILABLE", "Hujjat xizmati vaqtincha mavjud emas", 503) from None


async def upload(request, claims, company_id, branch_id, client_upload_id):
    settings = request.app.state.settings
    mime = request.headers.get("content-type", "").split(";")[0].strip().lower()
    async with tenant_transaction(request, claims, company_id, "documents.write") as ctx:
        await validate_branch(ctx, branch_id)
        await limit_upload(request, ctx)
    if mime not in {"image/png", "image/jpeg", "image/webp"}:
        raise AppError("UNSUPPORTED_IMAGE", "PNG, JPEG yoki WEBP rasm yuboring", 415)
    try:
        await asyncio.wait_for(request.app.state.ocr_slots.acquire(), timeout=0.1)
    except TimeoutError:
        raise AppError("OCR_BUSY", "OCR band; birozdan keyin qayta urinib ko‘ring", 429) from None
    try:
        content = bytearray()
        async with asyncio.timeout(20):
            async for chunk in request.stream():
                content.extend(chunk)
                if len(content) > 10 * 1024 * 1024:
                    raise AppError("IMAGE_TOO_LARGE", "Rasm hajmi 10 MB dan oshmasin", 413)
        source_hash = hashlib.sha256(content).hexdigest()
        async with tenant_transaction(request, claims, company_id, "documents.write") as ctx:
            old = await existing(ctx, client_upload_id, source_hash, branch_id)
            if old:
                return await data(ctx, old), True
        clean = await asyncio.to_thread(normalize_image, bytes(content), mime)
        extraction = await TesseractProvider(settings.ocr_languages).recognize(clean)
    except TimeoutError:
        raise AppError("UPLOAD_TIMEOUT", "Rasm yuklash vaqti tugadi", 408) from None
    finally:
        request.app.state.ocr_slots.release()
    document_id = uuid4()
    object_key = key(company_id, document_id)
    store = storage(settings)
    put_attempted, committed = False, False
    try:
        # Reauthorize after OCR; do not hold a DB transaction during image recognition.
        async with tenant_transaction(
            request, claims, company_id, "documents.write", write=True
        ) as ctx:
            await validate_branch(ctx, branch_id)
            old = await existing(ctx, client_upload_id, source_hash, branch_id)
            if old:
                return await data(ctx, old), True
            put_attempted = True
            write_task = asyncio.create_task(asyncio.to_thread(store.put, object_key, clean))
            try:
                await asyncio.shield(write_task)
            except asyncio.CancelledError:
                # A cancelled request cannot race cleanup against a still-writing thread.
                try:
                    await write_task
                except Exception:
                    pass
                raise
            row = Document(
                id=document_id,
                company_id=company_id,
                user_id=ctx.user.id,
                branch_id=branch_id,
                client_upload_id=client_upload_id,
                source_hash=source_hash,
                stored_hash=hashlib.sha256(clean).hexdigest(),
                file_size=len(clean),
                provider="tesseract",
                extraction=extraction,
            )
            ctx.session.add(row)
            await ctx.session.flush()
            audit(
                request,
                ctx,
                "document.uploaded",
                row.id,
                after={"branch_id": str(branch_id), "size": len(clean)},
            )
            result = await data(ctx, row)
        committed = True
        return result, False
    except IntegrityError as error:
        if getattr(error.orig, "sqlstate", None) == "23505":
            raise AppError(
                "DOCUMENT_DUPLICATE", "Bu hujjat kompaniyada avval yuklangan", 409
            ) from None
        raise
    finally:
        if put_attempted and not committed:
            try:
                await asyncio.to_thread(store.delete, object_key)
            except Exception:
                # Identifiers only; no OCR content, credentials or bucket configuration in logs.
                logger.error("document_storage_cleanup_failed document_id=%s", document_id)


async def review(request, ctx, document_id, payload):
    row = await get_document(ctx, document_id)
    if payload.expense.branch_id != row.branch_id:
        raise AppError("BRANCH_MISMATCH", "Xarajat hujjat filialiga tegishli bo‘lsin", 422)
    old = await ctx.session.get(AIAction, row.action_id) if row.action_id else None
    same_action = bool(old and old.client_action_id == payload.client_action_id)
    if not same_action:
        if old and old.status == "EXECUTED":
            raise AppError("DOCUMENT_ALREADY_POSTED", "Hujjat allaqachon hisobga olingan", 409)
        if payload.version != row.version:
            raise AppError("VERSION_CONFLICT", "Hujjatni yangilab qayta ko‘ring", 409)
        if old and old.status == "PENDING":
            old.status = "CANCELLED"
            audit(request, ctx, "ai.action.superseded", old.id)
    action, replayed = await actions.propose(
        request,
        ctx,
        ActionInput(
            command=ExpenseProposal(kind="EXPENSE", payload=payload.expense),
            client_action_id=payload.client_action_id,
        ),
    )
    if not same_action:
        row.action_id = action.id
        row.version += 1
        audit(request, ctx, "document.reviewed", row.id, after={"action_id": str(action.id)})
        await ctx.session.flush()
    return {"document": await data(ctx, row), "action": actions.action_data(action)}, replayed


async def file_bytes(request, claims, company_id, document_id):
    async with tenant_transaction(request, claims, company_id, "documents.read") as ctx:
        row = await get_document(ctx, document_id)
        fingerprint = row.stored_hash
    content = await asyncio.to_thread(
        storage(request.app.state.settings).get, key(company_id, document_id)
    )
    if hashlib.sha256(content).hexdigest() != fingerprint:
        raise AppError("STORAGE_INTEGRITY", "Hujjat tekshiruvdan o‘tmadi", 502)
    return content
