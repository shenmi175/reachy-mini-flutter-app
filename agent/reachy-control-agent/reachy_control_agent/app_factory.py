from __future__ import annotations

from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Any

import httpx
from fastapi import APIRouter, FastAPI, WebSocket
from fastapi.responses import FileResponse, StreamingResponse

from .routers.audio import create_audio_router
from .routers.bluetooth import create_bluetooth_router
from .routers.commands import create_commands_router
from .routers.health import create_health_router
from .routers.live import create_live_router
from .routers.logs import create_logs_router
from .routers.look import create_look_router
from .routers.media import create_media_router
from .routers.media_library import create_media_library_router
from .routers.media_operations import create_media_operations_router
from .routers.metrics import create_metrics_router
from .routers.moves import create_moves_router
from .routers.nas import create_nas_router
from .routers.operations import create_operations_router
from .routers.snapshot import create_snapshot_router

JsonProvider = Callable[[], Awaitable[dict[str, Any]]]
CommandRunner = Callable[[httpx.AsyncClient, str, dict[str, Any]], Awaitable[tuple[bool, Any]]]
WebSocketHandler = Callable[[WebSocket], Awaitable[None]]
DeepStandbyGuard = Callable[[str], Awaitable[None]]
CameraStreamProvider = Callable[[], Awaitable[StreamingResponse]]
MoveSimulationProvider = Callable[[str, str], Awaitable[dict[str, Any]]]
FileProvider = Callable[[str], Awaitable[FileResponse]]
LookModesProvider = Callable[[], dict[str, Any]]


def _missing_service() -> None:
    return None


@dataclass(frozen=True)
class ControlAgentRouteHandlers:
    health: JsonProvider
    snapshot: JsonProvider
    run_command: CommandRunner
    live_ws: WebSocketHandler
    daemon_webrtc_ws: WebSocketHandler
    reject_deep_standby: DeepStandbyGuard
    cameras: JsonProvider
    camera_stream: CameraStreamProvider
    moves: JsonProvider
    move_sim: MoveSimulationProvider
    move_audio: FileProvider
    model_urdf: FileProvider
    look_status: JsonProvider
    look_modes: LookModesProvider
    metrics_catalog: JsonProvider
    metrics_summary: JsonProvider
    metrics_recent: Callable[[str, str, str], Awaitable[dict[str, Any]]]


@dataclass(frozen=True)
class ControlAgentServices:
    media_library_provider: Callable[[], Any]
    bluetooth_audio_provider: Callable[[], Any]
    nas_provider: Callable[[], Any]
    daemon_url_provider: Callable[[], str]
    operation_manager_provider: Callable[[], Any] = _missing_service
    resource_locks_provider: Callable[[], Any] = _missing_service
    media_worker_provider: Callable[[], Any] = _missing_service


def create_control_agent_app(
    *,
    title: str,
    version: str,
    handlers: ControlAgentRouteHandlers,
    services: ControlAgentServices,
    modules_router: APIRouter,
) -> FastAPI:
    app = FastAPI(title=title, version=version)
    app.include_router(modules_router)
    app.include_router(create_operations_router(services.operation_manager_provider))
    app.include_router(
        create_media_library_router(
            services.media_library_provider,
            handlers.reject_deep_standby,
            services.resource_locks_provider,
        )
    )
    app.include_router(
        create_media_operations_router(
            services.media_library_provider,
            handlers.reject_deep_standby,
            services.daemon_url_provider,
            services.operation_manager_provider,
            services.resource_locks_provider,
            services.media_worker_provider,
        )
    )
    app.include_router(create_nas_router(services.nas_provider, services.operation_manager_provider, services.resource_locks_provider))
    app.include_router(create_bluetooth_router(services.bluetooth_audio_provider))
    app.include_router(create_audio_router(services.bluetooth_audio_provider))
    app.include_router(create_media_router(handlers.cameras, handlers.camera_stream))
    app.include_router(create_moves_router(handlers.moves, handlers.move_sim, handlers.move_audio, handlers.model_urdf))
    app.include_router(
        create_look_router(
            handlers.look_status,
            handlers.look_modes,
        )
    )
    app.include_router(create_health_router(handlers.health))
    app.include_router(create_snapshot_router(handlers.snapshot))
    app.include_router(create_metrics_router(handlers.metrics_catalog, handlers.metrics_summary, handlers.metrics_recent))
    app.include_router(create_commands_router(lambda: handlers.run_command))
    app.include_router(create_logs_router())
    app.include_router(create_live_router(handlers.live_ws, handlers.daemon_webrtc_ws))
    return app
