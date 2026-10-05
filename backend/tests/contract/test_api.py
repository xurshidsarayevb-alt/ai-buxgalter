from uuid import UUID

from fastapi import HTTPException
from fastapi.testclient import TestClient
from pydantic import BaseModel, Field

from app.core.errors import AppError


def test_live_and_shutdown(app, resources):
    with TestClient(app) as client:
        response = client.get("/api/v1/health/live")
        assert response.status_code == 200
        assert response.json()["data"] == {"status": "alive"}
        request_id = response.json()["meta"]["request_id"]
        UUID(request_id)
        assert response.headers["X-Request-ID"] == request_id
        assert response.headers["Cache-Control"] == "no-store"
        assert not resources.closed
    assert resources.closed


def test_ready_and_dependency_failure(app, resources):
    with TestClient(app) as client:
        assert client.get("/api/v1/health/ready").status_code == 200
        resources.healthy = False
        response = client.get("/api/v1/health/ready")
        assert response.status_code == 503
        assert response.json()["error"]["code"] == "SERVICE_NOT_READY"
        assert client.get("/api/v1/health/live").status_code == 200


def test_404_405_and_auth_headers_use_envelope(app):
    @app.get("/protected-test")
    def protected():
        raise HTTPException(401, detail="private detail", headers={"WWW-Authenticate": "Bearer"})

    with TestClient(app) as client:
        for response, code in [
            (client.get("/not-found"), "NOT_FOUND"),
            (client.post("/api/v1/health/live"), "METHOD_NOT_ALLOWED"),
            (client.get("/protected-test"), "UNAUTHORIZED"),
        ]:
            assert response.json()["success"] is False
            assert response.json()["error"]["code"] == code
            assert "private detail" not in response.text
        assert client.get("/protected-test").headers["WWW-Authenticate"] == "Bearer"


def test_validation_never_echoes_payload(app):
    class Input(BaseModel):
        amount: int = Field(gt=0)

    @app.post("/validation-test")
    def validate(payload: Input):
        return payload

    with TestClient(app) as client:
        response = client.post("/validation-test", json={"amount": "SECRET-FINANCIAL-PAYLOAD"})
        assert response.status_code == 422
        assert response.json()["error"]["fields"][0]["location"] == ["body", "amount"]
        assert "SECRET-FINANCIAL-PAYLOAD" not in response.text


def test_internal_exception_is_sanitized(app, capsys):
    @app.get("/crash-test")
    def crash():
        raise RuntimeError("secret-token-123 customer balance 999999")

    with TestClient(app) as client:
        response = client.get("/crash-test?secret=private", headers={"Authorization": "private"})
        assert response.status_code == 500
        assert response.json()["error"]["code"] == "INTERNAL_ERROR"
        assert response.headers["X-Request-ID"] == response.json()["meta"]["request_id"]
    output = capsys.readouterr().out
    assert "secret-token-123" not in output + response.text
    assert "999999" not in output + response.text
    assert "private" not in output


def test_domain_error(app):
    @app.get("/domain-test")
    def domain():
        raise AppError("INSUFFICIENT_STOCK", "Omborda mahsulot yetarli emas", 409)

    with TestClient(app) as client:
        response = client.get("/domain-test")
        assert response.status_code == 409
        assert response.json()["error"]["code"] == "INSUFFICIENT_STOCK"


def test_cors_allowlist(app):
    with TestClient(app) as client:
        allowed = client.get("/api/v1/health/live", headers={"Origin": "http://localhost:3000"})
        denied = client.get("/api/v1/health/live", headers={"Origin": "https://untrusted.example"})
        assert allowed.headers["access-control-allow-origin"] == "http://localhost:3000"
        assert "access-control-allow-origin" not in denied.headers
        preflight = client.options(
            "/api/v1/health/live",
            headers={
                "Origin": "http://localhost:3000",
                "Access-Control-Request-Method": "GET",
            },
        )
        assert preflight.status_code == 200
        assert "X-Request-ID" in preflight.headers
        denied_preflight = client.options(
            "/api/v1/health/live",
            headers={
                "Origin": "https://untrusted.example",
                "Access-Control-Request-Method": "GET",
            },
        )
        assert denied_preflight.status_code == 400
        assert denied_preflight.json()["error"]["code"] == "CORS_REJECTED"
        assert "access-control-allow-origin" not in denied_preflight.headers


def test_host_guard_and_untrusted_request_id(app):
    with TestClient(app) as client:
        response = client.get("/api/v1/health/live", headers={"Host": "evil.example"})
        assert response.status_code == 400
        assert response.json()["error"]["code"] == "INVALID_HOST"
        response = client.get("/api/v1/health/live", headers={"X-Request-ID": "untrusted-id"})
        assert response.headers["X-Request-ID"] != "untrusted-id"


def test_openapi_lists_only_foundation_endpoints(app):
    with TestClient(app) as client:
        schema = client.get("/openapi.json").json()
        assert set(schema["paths"]) >= {"/api/v1/health/live", "/api/v1/health/ready"}
        assert "503" in schema["paths"]["/api/v1/health/ready"]["get"]["responses"]


def test_docs_can_be_disabled(settings, resources):
    from app.main import create_app

    app = create_app(settings.model_copy(update={"docs_enabled": False}), lambda _: resources)
    with TestClient(app) as client:
        assert client.get("/docs").status_code == 404
        assert client.get("/openapi.json").status_code == 404
