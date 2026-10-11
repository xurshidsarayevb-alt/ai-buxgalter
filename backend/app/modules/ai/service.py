from zoneinfo import ZoneInfo

from redis.exceptions import RedisError
from sqlalchemy import func, select

from app.common.idempotency import canonical, request_hash
from app.core.errors import AppError
from app.core.rate_limit import SCRIPT
from app.core.security import now, private_bucket
from app.core.tenant import branch_filter, tenant_transaction
from app.modules.ai import actions, providers
from app.modules.ai.models import AIConversation, AIMessage
from app.modules.ai.schemas import ActionInput, DebtProposal
from app.modules.ai.tools import run_tool
from app.modules.companies.models import Branch
from app.modules.companies.service import audit
from app.modules.customers.models import Party
from app.modules.debts.schemas import DebtOpeningCreate
from app.modules.debts.service import validate_branch


async def limit_ai(request, user_id, company_id):
    settings = request.app.state.settings
    key = "ai-limit:" + private_bucket(settings, f"{user_id}:{company_id}")
    try:
        count = await request.app.state.resources.redis.eval(SCRIPT, 1, key, 60)
        if count > settings.ai_requests_per_minute:
            raise AppError("RATE_LIMITED", "Bir daqiqadan keyin qayta urinib ko‘ring", 429)
    except RedisError:
        raise AppError("AI_UNAVAILABLE", "AI xizmati vaqtincha mavjud emas", 503) from None


def message_data(ctx, row):
    visible = row.scope_hash == actions.scope_hash(ctx)
    return dict(
        id=row.id,
        conversation_id=row.conversation_id,
        client_message_id=row.client_message_id,
        question=row.question if visible else None,
        answer=row.answer if visible else {"type": "REDACTED", "text": "Vakolat o‘zgargan"},
        provider=row.provider,
        created_at=row.created_at,
    )


async def previous(ctx, payload):
    row = await ctx.session.scalar(
        select(AIMessage).where(
            AIMessage.company_id == ctx.company.id,
            AIMessage.user_id == ctx.user.id,
            AIMessage.client_message_id == payload.client_message_id,
        )
    )
    if row:
        if row.request_hash != request_hash(payload):
            raise AppError("IDEMPOTENCY_CONFLICT", "Xabar kaliti avval ishlatilgan", 409)
        return message_data(ctx, row)
    return None


async def debt_suggestion(request, ctx, payload, plan, conversation_id):
    uz = payload.locale == "uz"
    if not plan.party_name or not plan.amount or not plan.debt_type:
        return {
            "type": "CLARIFICATION",
            "text": "Kontragent, summa va qarz turini ko‘rsating."
            if uz
            else "Укажите контрагента, сумму и тип задолженности.",
        }
    branch_id = payload.branch_id
    if branch_id:
        await validate_branch(ctx, branch_id)
    else:
        branches = list(
            await ctx.session.scalars(
                select(Branch.id)
                .where(
                    Branch.company_id == ctx.company.id,
                    branch_filter(ctx, Branch.id),
                )
                .order_by(Branch.id)
                .limit(2)
            )
        )
        if len(branches) != 1:
            return {
                "type": "CLARIFICATION",
                "text": "Qarz yoziladigan filialni tanlang."
                if uz
                else "Выберите филиал для записи задолженности.",
            }
        branch_id = branches[0]
    flag = Party.is_customer if plan.debt_type == "RECEIVABLE" else Party.is_supplier
    name = plan.party_name.strip().lower()
    matches = list(
        await ctx.session.scalars(
            select(Party)
            .where(
                Party.company_id == ctx.company.id,
                flag.is_(True),
                Party.is_active.is_(True),
                func.lower(Party.name).in_([name, name + " aka"]),
            )
            .order_by(Party.id)
            .limit(2)
        )
    )
    if len(matches) != 1:
        return {
            "type": "CLARIFICATION",
            "text": (
                "Kontragentning ro‘yxatdagi to‘liq nomini yozing. "
                "Yangi kontragentni avval yarating."
            )
            if uz
            else "Укажите полное имя контрагента из списка. Сначала создайте нового контрагента.",
        }
    command = DebtProposal(
        kind="DEBT_OPENING",
        payload=DebtOpeningCreate(
            branch_id=branch_id,
            party_id=matches[0].id,
            type=plan.debt_type,
            amount=plan.amount,
            due_date=plan.due_date,
            reason="AI orqali kiritilgan boshlang‘ich qarz",
        ),
    )
    draft, _ = await actions.propose(
        request,
        ctx,
        ActionInput(
            command=command,
            client_action_id=payload.client_message_id,
            conversation_id=conversation_id,
        ),
    )
    return {
        "type": "ACTION_PROPOSAL",
        "tool": "propose_debt",
        "text": "Tekshiring va tasdiqlang. Hali moliyaviy yozuv yaratilmadi."
        if uz
        else "Проверьте и подтвердите. Финансовая запись ещё не создана.",
        "action": canonical(actions.action_data(draft)),
    }


async def chat(request, claims, company_id, payload):
    async with tenant_transaction(request, claims, company_id, "ai.read") as ctx:
        result = await previous(ctx, payload)
        if result:
            return result, True
        if payload.branch_id:
            await validate_branch(ctx, payload.branch_id)
        if payload.conversation_id:
            await actions.conversation(ctx, payload.conversation_id)
        await limit_ai(request, ctx.user.id, company_id)
        today = now().astimezone(ZoneInfo(ctx.company.timezone)).date()
    # No DB lock/transaction is held during an external provider request.
    plan = await providers.planner(request.app.state.settings).plan(payload.message, today)
    async with tenant_transaction(request, claims, company_id, "ai.read", write=True) as ctx:
        result = await previous(ctx, payload)
        if result:
            return result, True
        if payload.branch_id:
            await validate_branch(ctx, payload.branch_id)
        if payload.conversation_id:
            conv = await actions.conversation(ctx, payload.conversation_id)
        else:
            conv = AIConversation(
                company_id=ctx.company.id, user_id=ctx.user.id, title=payload.message[:80]
            )
            ctx.session.add(conv)
            await ctx.session.flush()
        if plan.tool == "propose_debt":
            answer = await debt_suggestion(request, ctx, payload, plan, conv.id)
        else:
            answer = await run_tool(ctx, plan, payload.branch_id, payload.locale)
        row = AIMessage(
            company_id=ctx.company.id,
            user_id=ctx.user.id,
            conversation_id=conv.id,
            client_message_id=payload.client_message_id,
            request_hash=request_hash(payload),
            scope_hash=actions.scope_hash(ctx),
            question=payload.message,
            answer=canonical(answer),
            provider=request.app.state.settings.ai_provider,
        )
        ctx.session.add(row)
        await ctx.session.flush()
        audit(
            request,
            ctx,
            "ai.tool.called",
            row.id,
            after={"tool": plan.tool, "provider": row.provider},
        )
        return message_data(ctx, row), False
