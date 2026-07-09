from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Query, Response

from ..schemas.envelope import ApiEnvelope
from ..schemas.media_operations import MediaRecordingStartRequest
from ..services.media_operations_route import (
    DaemonUrlProvider,
    DeepStandbyGuard,
    MediaLibraryProvider,
    MediaOperationsRouteService,
    MediaWorkerProvider,
    OperationManagerProvider,
    ResourceLockProvider,
)


def create_media_operations_router(
    media_library_provider: MediaLibraryProvider,
    reject_deep_standby: DeepStandbyGuard,
    daemon_url_provider: DaemonUrlProvider,
    operation_manager_provider: OperationManagerProvider | None = None,
    resource_locks_provider: ResourceLockProvider | None = None,
    media_worker_provider: MediaWorkerProvider | None = None,
) -> APIRouter:
    router = APIRouter()
    service = MediaOperationsRouteService(
        media_library_provider,
        reject_deep_standby,
        daemon_url_provider,
        operation_manager_provider,
        resource_locks_provider,
        media_worker_provider=media_worker_provider,
    )

    @router.post("/api/v2/media/camera/captures", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def media_camera_capture_v2() -> dict[str, Any]:
        return await service.capture()

    @router.post("/api/v2/media/recordings/start", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def media_recording_start_v2(request: MediaRecordingStartRequest | None = None) -> dict[str, Any]:
        return await service.start_recording(request or MediaRecordingStartRequest())

    @router.post("/api/v2/media/recordings/stop", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def media_recording_stop_v2() -> dict[str, Any]:
        return await service.stop_recording()

    @router.get("/api/v2/media/recordings/status", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def media_recording_status_v2() -> dict[str, Any]:
        return await service.recording_status()

    @router.get("/api/v2/media/stream-quality", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def media_stream_quality_v2() -> dict[str, Any]:
        return await service.stream_quality()

    @router.get("/api/v2/media/camera/frame")
    async def media_camera_frame_v2(
        quality: int = Query(default=70, ge=1, le=100),
        max_width: int = Query(default=960, ge=1, le=3840, alias="maxWidth"),
        max_height: int = Query(default=540, ge=1, le=2160, alias="maxHeight"),
    ) -> Response:
        try:
            data, meta = await service.latest_frame(
                quality=quality,
                max_width=max_width,
                max_height=max_height,
            )
        except Exception as exc:  # noqa: BLE001
            return Response(
                content=str(exc),
                media_type="text/plain",
                status_code=503,
                headers={"Cache-Control": "no-store"},
            )
        return Response(
            content=data,
            media_type=str(meta.get("mediaType") or "image/png"),
            headers={
                "Cache-Control": "no-store",
                "X-Reachy-Frame-Count": str(meta.get("frameCount") or ""),
                "X-Reachy-Frame-Age-Ms": str(meta.get("lastFrameAgeMs") or ""),
            },
        )

    return router
