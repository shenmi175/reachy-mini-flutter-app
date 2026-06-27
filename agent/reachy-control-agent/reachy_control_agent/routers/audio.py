from __future__ import annotations

from typing import Any

from fastapi import APIRouter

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

    return router
