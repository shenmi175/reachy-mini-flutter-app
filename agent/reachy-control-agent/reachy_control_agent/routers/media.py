from __future__ import annotations

from typing import Any

from fastapi import APIRouter
from fastapi.responses import StreamingResponse

from ..schemas.media import CamerasEnvelope
from ..services.media_route import JsonProvider, MediaRouteService, StreamProvider


def create_media_router(
    cameras_provider: JsonProvider,
    camera_stream_provider: StreamProvider,
) -> APIRouter:
    router = APIRouter()
    service = MediaRouteService(cameras_provider, camera_stream_provider)

    @router.get("/api/v2/cameras", response_model=CamerasEnvelope, response_model_exclude_none=True)
    async def cameras_v2() -> dict[str, Any]:
        return await service.cameras()

    @router.get("/api/v2/cameras/stream")
    async def camera_stream_v2() -> StreamingResponse:
        return await service.camera_stream()

    return router
