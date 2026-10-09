from uuid import UUID

from fastapi import APIRouter, Request
from sqlalchemy import select

from app.common.api import CompanyHeader, Limit, page, paginated
from app.common.responses import success
from app.core.tenant import tenant_transaction
from app.modules.ai import actions, service
from app.modules.ai.models import AIConversation, AIMessage
from app.modules.ai.schemas import ActionInput, ChatInput, ConfirmInput
from app.modules.auth.router import Claims

router = APIRouter(prefix="/ai", tags=["ai"])


def reply(request, data, replayed=False):
    result = success(data, request.state.request_id)
    result["meta"]["replayed"] = replayed
    return result


@router.post("/chat")
async def chat(request: Request, claims: Claims, company_id: CompanyHeader, payload: ChatInput):
    data, replayed = await service.chat(request, claims, company_id, payload)
    return reply(request, data, replayed)


@router.get("/conversations")
async def conversations(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "ai.read") as ctx:
        query = select(AIConversation).where(
            AIConversation.company_id == company_id, AIConversation.user_id == ctx.user.id
        )
        rows = await page(ctx.session, query, AIConversation, limit, after)
        return paginated(
            request, rows, limit, lambda r: dict(id=r.id, title=r.title, created_at=r.created_at)
        )


@router.get("/conversations/{conversation_id}")
async def messages(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    conversation_id: UUID,
    limit: Limit = 50,
    after: UUID | None = None,
):
    async with tenant_transaction(request, claims, company_id, "ai.read") as ctx:
        await actions.conversation(ctx, conversation_id)
        query = select(AIMessage).where(
            AIMessage.company_id == company_id,
            AIMessage.user_id == ctx.user.id,
            AIMessage.conversation_id == conversation_id,
        )
        rows = await page(ctx.session, query, AIMessage, limit, after)
        return paginated(request, rows, limit, lambda r: service.message_data(ctx, r))


@router.post("/actions", status_code=201)
async def propose(
    request: Request, claims: Claims, company_id: CompanyHeader, payload: ActionInput
):
    async with tenant_transaction(request, claims, company_id, "ai.propose", write=True) as ctx:
        row, replayed = await actions.propose(request, ctx, payload)
        return reply(request, actions.action_data(row), replayed)


@router.get("/actions/{action_id}")
async def get_action(request: Request, claims: Claims, company_id: CompanyHeader, action_id: UUID):
    async with tenant_transaction(request, claims, company_id, "ai.propose") as ctx:
        return reply(request, actions.action_data(await actions.get_action(ctx, action_id)))


@router.post("/actions/{action_id}/confirm")
async def confirm(
    request: Request,
    claims: Claims,
    company_id: CompanyHeader,
    action_id: UUID,
    payload: ConfirmInput,
):
    async with tenant_transaction(request, claims, company_id, "ai.propose", write=True) as ctx:
        data, replayed = await actions.confirm(request, ctx, action_id, payload)
        return reply(request, data, replayed)


@router.post("/actions/{action_id}/cancel")
async def cancel(request: Request, claims: Claims, company_id: CompanyHeader, action_id: UUID):
    async with tenant_transaction(request, claims, company_id, "ai.propose", write=True) as ctx:
        return reply(request, await actions.cancel(request, ctx, action_id))
