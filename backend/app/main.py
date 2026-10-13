import asyncio
from collections.abc import Callable
from contextlib import asynccontextmanager

from fastapi import FastAPI

from app.api.v1.router import router
from app.core.config import Settings, get_settings
from app.core.errors import register_exception_handlers
from app.core.logging import configure_logging
from app.core.middleware import ApiCORSMiddleware, HostGuardMiddleware, RequestContextMiddleware
from app.core.resources import Resources, create_resources


def create_app(
    settings: Settings | None = None,
    resource_factory: Callable[[Settings], Resources] = create_resources,
) -> FastAPI:
    settings = settings or get_settings()
    configure_logging(settings.log_level)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        resources = resource_factory(settings)
        app.state.resources = resources
        try:
            await resources.validate_app_role()
            app.state.password_slots = asyncio.Semaphore(4)
            app.state.ocr_slots = asyncio.Semaphore(2)
            yield
        finally:
            await resources.close()

    app = FastAPI(
        title="AI Buxgalter API",
        version="0.11.0",
        lifespan=lifespan,
        docs_url="/docs" if settings.docs_enabled else None,
        redoc_url=None,
        openapi_url="/openapi.json" if settings.docs_enabled else None,
    )
    app.state.settings = settings
    register_exception_handlers(app)
    app.include_router(router)
    app.add_middleware(
        ApiCORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=[
            "Authorization",
            "Content-Type",
            "X-Company-ID",
            "Idempotency-Key",
            "X-CSRF-Token",
        ],
        expose_headers=["X-Request-ID"],
    )
    # Reverse insertion order: request context -> host guard -> CORS -> routes.
    app.add_middleware(HostGuardMiddleware, allowed_hosts=settings.allowed_hosts)
    app.add_middleware(RequestContextMiddleware)
    return app
