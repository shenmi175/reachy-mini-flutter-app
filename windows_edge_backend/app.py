from __future__ import annotations

import time
from typing import Any
from uuid import uuid4

import uvicorn
from fastapi import Body, FastAPI, HTTPException, Query, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from . import __version__
from .config import ConfigValidationError, EdgeBackendConfig
from .log_store import InMemoryLogStore

SERVICE_NAME = "windows-edge-backend"


class EdgeApiError(Exception):
    def __init__(
        self,
        code: str,
        message: str,
        *,
        status_code: int = 400,
        detail: Any | None = None,
    ) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code
        self.detail = detail


def create_app(
    *,
    config: EdgeBackendConfig | None = None,
    log_store: InMemoryLogStore | None = None,
) -> FastAPI:
    app = FastAPI(
        title="Reachy Mini Windows Edge Backend",
        version=__version__,
        docs_url="/docs",
        redoc_url=None,
    )
    app.state.started_at = time.time()
    app.state.edge_config = config or EdgeBackendConfig.from_env()
    app.state.log_store = log_store or InMemoryLogStore(
        max_size=app.state.edge_config.log_retention_limit,
    )
    logs(app).append(
        level="INFO",
        module="edge",
        event="service_started",
        message="Windows Edge Backend foundation started",
        detail={"version": __version__},
    )

    @app.middleware("http")
    async def request_context(request: Request, call_next: Any) -> JSONResponse:
        request_id = _request_id_from_header(request)
        request.state.request_id = request_id
        started = time.perf_counter()
        response = await call_next(request)
        duration_ms = round((time.perf_counter() - started) * 1000)
        response.headers["X-Request-ID"] = request_id
        logs(app).append(
            level="INFO" if response.status_code < 400 else "WARNING",
            module="http",
            event="request_completed",
            message=f"{request.method} {request.url.path} completed",
            request_id=request_id,
            detail={
                "method": request.method,
                "path": request.url.path,
                "statusCode": response.status_code,
                "durationMs": duration_ms,
            },
        )
        return response

    @app.exception_handler(EdgeApiError)
    async def edge_api_error_handler(request: Request, exc: EdgeApiError) -> JSONResponse:
        return error_response(
            request,
            code=exc.code,
            message=exc.message,
            status_code=exc.status_code,
            detail=exc.detail,
        )

    @app.exception_handler(ConfigValidationError)
    async def config_error_handler(request: Request, exc: ConfigValidationError) -> JSONResponse:
        return error_response(
            request,
            code=exc.code,
            message=exc.message,
            status_code=400,
            detail=exc.detail,
        )

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(request: Request, exc: RequestValidationError) -> JSONResponse:
        return error_response(
            request,
            code="edge_request_invalid",
            message="Request validation failed",
            status_code=422,
            detail={"errors": exc.errors()},
        )

    @app.exception_handler(HTTPException)
    async def http_error_handler(request: Request, exc: HTTPException) -> JSONResponse:
        return error_response(
            request,
            code="edge_http_error",
            message=str(exc.detail),
            status_code=exc.status_code,
        )

    @app.exception_handler(Exception)
    async def internal_error_handler(request: Request, exc: Exception) -> JSONResponse:
        return error_response(
            request,
            code="edge_internal_error",
            message="Internal server error",
            status_code=500,
            detail={"errorType": exc.__class__.__name__},
        )

    @app.get("/")
    async def root(request: Request) -> JSONResponse:
        return ok_response(
            request,
            {
                "service": SERVICE_NAME,
                "version": __version__,
                "api": "/api/v1",
            },
        )

    @app.get("/api/v1/health")
    async def health(request: Request) -> JSONResponse:
        return ok_response(
            request,
            {
                "service": SERVICE_NAME,
                "version": __version__,
                "status": "ok",
                "uptimeSeconds": uptime_seconds(app),
                "checks": {
                    "config": "ok",
                    "logs": "ok",
                    "mediaPipeline": "not_started",
                },
            },
        )

    @app.get("/api/v1/status")
    async def status(request: Request) -> JSONResponse:
        current = edge_config(app)
        return ok_response(
            request,
            {
                "service": {
                    "name": SERVICE_NAME,
                    "version": __version__,
                    "status": "running",
                    "uptimeSeconds": uptime_seconds(app),
                },
                "mode": current.backend_mode,
                "connections": {
                    "robotDaemon": {
                        "url": current.robot_daemon_url,
                        "state": "configured_not_probed",
                        "reason": "P0-01 does not perform robot network probes",
                    },
                    "machineAgent": {
                        "url": current.machine_agent_url,
                        "state": "configured_not_probed",
                        "reason": "P0-01 does not perform robot network probes",
                    },
                },
                "media": {
                    "pipeline": "not_started",
                    "fallback": "not_available",
                    "reason": "P0-01 has no media pipeline or fallback behavior",
                },
            },
        )

    @app.get("/api/v1/config")
    async def get_config(request: Request) -> JSONResponse:
        return ok_response(request, edge_config(app).public_dict())

    @app.put("/api/v1/config")
    async def update_config(request: Request, payload: Any = Body(default=None)) -> JSONResponse:
        if not isinstance(payload, dict):
            raise EdgeApiError(
                "edge_config_invalid_body",
                "Config update body must be an object",
                status_code=400,
                detail={"receivedType": type(payload).__name__},
            )
        current = edge_config(app)
        next_config = current.updated(payload)
        app.state.edge_config = next_config
        logs(app).configure(max_size=next_config.log_retention_limit)
        logs(app).append(
            level="INFO",
            module="config",
            event="config_updated",
            message="Windows Edge Backend config updated",
            request_id=request_id(request),
            detail={"fields": sorted(payload.keys())},
        )
        return ok_response(request, next_config.public_dict())

    @app.get("/api/v1/logs")
    async def get_logs(
        request: Request,
        limit: int = Query(default=50),
        level: str | None = Query(default=None),
    ) -> JSONResponse:
        if limit < 1 or limit > 1000:
            raise EdgeApiError(
                "edge_logs_limit_out_of_range",
                "limit must be between 1 and 1000",
                status_code=400,
                detail={"limit": limit, "minimum": 1, "maximum": 1000},
            )
        return ok_response(
            request,
            {
                "events": logs(app).recent(limit=limit, level=level),
                "retentionLimit": edge_config(app).log_retention_limit,
            },
        )

    return app


def ok_response(request: Request, data: Any, *, status_code: int = 200) -> JSONResponse:
    return JSONResponse(
        status_code=status_code,
        content={
            "ok": True,
            "request_id": request_id(request),
            "data": data,
            "error": None,
        },
    )


def error_response(
    request: Request,
    *,
    code: str,
    message: str,
    status_code: int,
    detail: Any | None = None,
) -> JSONResponse:
    logs(request.app).append(
        level="ERROR" if status_code >= 500 else "WARNING",
        module="edge",
        event="request_failed",
        message=message,
        request_id=request_id(request),
        error_code=code,
        detail=detail,
    )
    return JSONResponse(
        status_code=status_code,
        content={
            "ok": False,
            "request_id": request_id(request),
            "data": None,
            "error": {
                "code": code,
                "message": message,
                "detail": detail,
            },
        },
    )


def edge_config(app: FastAPI) -> EdgeBackendConfig:
    return app.state.edge_config


def logs(app: FastAPI) -> InMemoryLogStore:
    return app.state.log_store


def uptime_seconds(app: FastAPI) -> int:
    return max(0, int(time.time() - float(app.state.started_at)))


def request_id(request: Request) -> str:
    value = getattr(request.state, "request_id", "")
    if isinstance(value, str) and value:
        return value
    return uuid4().hex


def _request_id_from_header(request: Request) -> str:
    value = request.headers.get("X-Request-ID", "").strip()
    if 1 <= len(value) <= 128:
        return value
    return uuid4().hex


def main() -> None:
    config = EdgeBackendConfig.from_env()
    uvicorn.run(
        "windows_edge_backend.app:create_app",
        factory=True,
        host=config.bind_host,
        port=config.bind_port,
        log_level=config.log_level.lower(),
    )
