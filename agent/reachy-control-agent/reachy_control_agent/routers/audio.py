from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Body

from ..schemas.audio import AudioDiagnosticsEnvelope, AudioRoutesEnvelope
from ..services.audio_route import AudioRouteService, BluetoothAudioProvider


def create_audio_router(
    bluetooth_audio_provider: BluetoothAudioProvider,
) -> APIRouter:
    router = APIRouter()
    service = AudioRouteService(bluetooth_audio_provider)

    @router.get("/api/v2/audio/routes", response_model=AudioRoutesEnvelope, response_model_exclude_none=True)
    async def audio_routes_v2() -> dict[str, Any]:
        return await service.routes()

    @router.get("/api/v2/audio/diagnostics", response_model=AudioDiagnosticsEnvelope, response_model_exclude_none=True)
    async def audio_diagnostics_v2() -> dict[str, Any]:
        return await service.diagnostics()

    @router.post("/api/v2/audio/bluetooth-exclusive/start")
    async def start_bluetooth_exclusive(payload: dict[str, Any] = Body(default_factory=dict)) -> dict[str, Any]:
        result = await bluetooth_audio_provider().start_exclusive_playback(str(payload.get("address") or ""))
        return {"ok": True, "data": result}

    @router.post("/api/v2/audio/bluetooth-exclusive/stop")
    async def stop_bluetooth_exclusive(payload: dict[str, Any] = Body(default_factory=dict)) -> dict[str, Any]:
        result = await bluetooth_audio_provider().stop_exclusive_playback(str(payload.get("address") or ""))
        return {"ok": True, "data": result}

    return router
