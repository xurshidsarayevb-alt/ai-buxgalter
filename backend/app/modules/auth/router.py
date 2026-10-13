from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, BackgroundTasks, Depends, Query, Request
from fastapi.security import HTTPAuthorizationCredentials
from sqlalchemy import select

from app.common.responses import success
from app.core.errors import AppError
from app.core.rate_limit import limit_auth
from app.core.security import now
from app.core.tenant import bearer, claims_from_credentials, user_transaction
from app.modules.auth import recovery, service
from app.modules.auth.models import AuthSession
from app.modules.auth.schemas import (
    ChallengeConfirm,
    ChallengeRequest,
    LoginInput,
    PasswordReset,
    RefreshInput,
    RegisterInput,
)

router = APIRouter(prefix="/auth", tags=["authentication"])


def get_claims(
    request: Request, credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)]
):
    return claims_from_credentials(request, credentials)


Claims = Annotated[dict, Depends(get_claims)]


@router.post("/register", status_code=201)
async def register(request: Request, payload: RegisterInput):
    await limit_auth(request, payload.email or payload.phone)
    return success(await service.register(request, payload), request.state.request_id)


@router.post("/login")
async def login(request: Request, payload: LoginInput):
    await limit_auth(request, payload.identifier)
    return success(await service.login(request, payload), request.state.request_id)


@router.post("/refresh")
async def refresh(request: Request, payload: RefreshInput):
    await limit_auth(request)
    return success(await service.refresh(request, payload.refresh_token), request.state.request_id)


@router.post("/challenges", status_code=202)
async def challenge(request: Request, payload: ChallengeRequest, tasks: BackgroundTasks):
    await limit_auth(request, payload.identifier)
    return success(
        await recovery.request_challenge(request, payload, tasks), request.state.request_id
    )


@router.post("/verify")
async def verify(request: Request, payload: ChallengeConfirm, tasks: BackgroundTasks):
    await limit_auth(request, payload.identifier)
    return success(
        await recovery.confirm(request, payload, "VERIFY", tasks), request.state.request_id
    )


@router.post("/reset-password")
async def reset_password(request: Request, payload: PasswordReset, tasks: BackgroundTasks):
    await limit_auth(request, payload.identifier)
    return success(
        await recovery.confirm(request, payload, "RESET", tasks), request.state.request_id
    )


@router.get("/me")
async def me(request: Request, claims: Claims):
    async with user_transaction(request, claims) as (_, user, _session):
        result = service.user_data(user)
    return success(result, request.state.request_id)


@router.post("/logout")
async def logout(request: Request, claims: Claims):
    async with user_transaction(request, claims) as (_, _user, session):
        session.revoked_at = now()
    return success({"logged_out": True}, request.state.request_id)


@router.get("/sessions")
async def sessions(
    request: Request,
    claims: Claims,
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
    after: UUID | None = None,
):
    async with user_transaction(request, claims) as (db, user, current):
        query = select(AuthSession).where(AuthSession.user_id == user.id)
        if after:
            query = query.where(AuthSession.id > after)
        rows = (await db.scalars(query.order_by(AuthSession.id).limit(limit + 1))).all()
        result = [
            {
                "id": row.id,
                "created_at": row.created_at,
                "expires_at": row.expires_at,
                "revoked_at": row.revoked_at,
                "current": row.id == current.id,
            }
            for row in rows[:limit]
        ]
    response = success(result, request.state.request_id)
    response["meta"]["next_cursor"] = str(rows[limit - 1].id) if len(rows) > limit else None
    return response


@router.delete("/sessions/{session_id}")
async def revoke(request: Request, claims: Claims, session_id: UUID):
    async with user_transaction(request, claims) as (db, user, _):
        session = await db.scalar(
            select(AuthSession)
            .where(AuthSession.id == session_id, AuthSession.user_id == user.id)
            .with_for_update()
        )
        if not session:
            raise AppError("NOT_FOUND", "Sessiya topilmadi", 404)
        session.revoked_at = now()
    return success({"revoked": True}, request.state.request_id)
