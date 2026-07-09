from __future__ import annotations

from typing import Any

import httpx
from fastapi import APIRouter, FastAPI, WebSocket

from .app_factory import ControlAgentRouteHandlers, ControlAgentServices, create_control_agent_app
from .app_runtime_config import runtime_config


def build_route_handlers(runtime: Any) -> ControlAgentRouteHandlers:
    async def health() -> dict[str, Any]:
        return await runtime.health()

    async def snapshot() -> dict[str, Any]:
        return await runtime.snapshot()

    async def run_command(client: httpx.AsyncClient, command_id: str, params: dict[str, Any]) -> tuple[bool, Any]:
        return await runtime.route_run_command(client, command_id, params)

    async def live_ws(websocket: WebSocket) -> None:
        await runtime.ws_live(websocket)

    async def daemon_webrtc_ws(websocket: WebSocket) -> None:
        await runtime.ws_daemon_webrtc(websocket)

    async def reject_deep_standby(message: str) -> None:
        await runtime.reject_deep_standby(message)

    async def cameras() -> dict[str, Any]:
        return await runtime.cameras()

    async def camera_stream() -> Any:
        return await runtime.camera_stream()

    async def moves() -> dict[str, Any]:
        return await runtime.moves()

    async def move_sim(move_type: str, name: str) -> dict[str, Any]:
        return await runtime.move_sim(move_type, name)

    async def move_audio(name: str) -> Any:
        return await runtime.move_audio(name)

    async def model_urdf(path: str) -> Any:
        return await runtime.model_urdf(path)

    async def look_status() -> dict[str, Any]:
        return await runtime.look_status_payload()

    def look_modes() -> dict[str, Any]:
        return runtime.look_modes_payload()

    async def metrics_catalog() -> dict[str, Any]:
        return await runtime.metrics_catalog()

    async def metrics_summary() -> dict[str, Any]:
        return await runtime.metrics_summary()

    async def metrics_recent(view: str, range_id: str, step: str) -> dict[str, Any]:
        return await runtime.metrics_recent(view, range_id, step)

    return ControlAgentRouteHandlers(
        health=health,
        snapshot=snapshot,
        run_command=run_command,
        live_ws=live_ws,
        daemon_webrtc_ws=daemon_webrtc_ws,
        reject_deep_standby=reject_deep_standby,
        cameras=cameras,
        camera_stream=camera_stream,
        moves=moves,
        move_sim=move_sim,
        move_audio=move_audio,
        model_urdf=model_urdf,
        look_status=look_status,
        look_modes=look_modes,
        metrics_catalog=metrics_catalog,
        metrics_summary=metrics_summary,
        metrics_recent=metrics_recent,
    )


def build_route_services(runtime: Any) -> ControlAgentServices:
    return ControlAgentServices(
        media_library_provider=lambda: runtime.media_library,
        bluetooth_audio_provider=lambda: runtime.bluetooth_audio,
        nas_provider=lambda: runtime.nas,
        daemon_url_provider=lambda: runtime_config(runtime, "DAEMON_URL"),
        operation_manager_provider=lambda: runtime.operation_manager,
        resource_locks_provider=lambda: runtime.resource_locks,
        media_worker_provider=lambda: runtime.bluetooth_audio.media_worker,
    )


def create_app_from_runtime(
    *,
    runtime: Any,
    title: str,
    version: str,
    modules_router: APIRouter,
) -> FastAPI:
    return create_control_agent_app(
        title=title,
        version=version,
        handlers=build_route_handlers(runtime),
        services=build_route_services(runtime),
        modules_router=modules_router,
    )
