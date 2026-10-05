import logging
import time
from uuid import uuid4

from starlette.datastructures import MutableHeaders
from starlette.middleware.cors import CORSMiddleware
from starlette.requests import Request
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.core.errors import error_response

logger = logging.getLogger("app.requests")


class ApiCORSMiddleware(CORSMiddleware):
    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] == "http":
            request = Request(scope)
            if (
                request.method == "OPTIONS"
                and "origin" in request.headers
                and "access-control-request-method" in request.headers
            ):
                response = self.preflight_response(request.headers)
                if response.status_code == 400:
                    headers = {
                        k: v
                        for k, v in response.headers.items()
                        if k not in {"content-length", "content-type"}
                    }
                    response = error_response(
                        request,
                        400,
                        "CORS_REJECTED",
                        "Origin yoki so‘rovga ruxsat yo‘q",
                        headers=headers,
                    )
                await response(scope, receive, send)
                return
        await super().__call__(scope, receive, send)


class RequestContextMiddleware:
    def __init__(self, app: ASGIApp):
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        # Generate a trusted correlation ID; untrusted input never becomes a log field.
        request_id = str(uuid4())
        scope.setdefault("state", {})["request_id"] = request_id
        started = time.monotonic()
        status = 500
        response_started = False

        async def send_with_headers(message: Message) -> None:
            nonlocal status, response_started
            if message["type"] == "http.response.start":
                response_started = True
                status = message["status"]
                headers = MutableHeaders(scope=message)
                headers["X-Request-ID"] = request_id
                headers["X-Content-Type-Options"] = "nosniff"
                headers["Cache-Control"] = "no-store"
            await send(message)

        try:
            await self.app(scope, receive, send_with_headers)
        except Exception as exc:
            logger.error(
                "",
                extra={
                    "event": "request_failed",
                    "request_id": request_id,
                    "exception_type": type(exc).__name__,
                },
            )
            if response_started:
                # Do not emit another response or leak the original exception to server logs.
                raise RuntimeError("Response stream failed; see request ID") from None
            response = error_response(
                Request(scope), 500, "INTERNAL_ERROR", "Ichki xatolik yuz berdi"
            )
            await response(scope, receive, send_with_headers)
        finally:
            route = scope.get("route")
            logger.info(
                "",
                extra={
                    "event": "request_completed",
                    "request_id": request_id,
                    "method": scope["method"],
                    "route": getattr(route, "path", "unmatched"),
                    "status": status,
                    "duration_ms": round((time.monotonic() - started) * 1000, 2),
                },
            )


class HostGuardMiddleware:
    def __init__(self, app: ASGIApp, allowed_hosts: list[str]):
        self.app = app
        self.allowed_hosts = set(allowed_hosts)

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] == "http":
            request = Request(scope)
            host = request.headers.get("host", "").split(":", 1)[0].lower()
            if host not in self.allowed_hosts:
                response = error_response(request, 400, "INVALID_HOST", "Noto‘g‘ri host")
                await response(scope, receive, send)
                return
        await self.app(scope, receive, send)
