from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.envelope import ApiEnvelope
from ..schemas.media_operations import MediaRecordingStartRequest
from ..services.media_operations_route import (
    DaemonUrlProvider,
    DeepStandbyGuard,
    MediaLibraryProvider,
    MediaOperationsRouteService,
    OperationManagerProvider,
    ResourceLockProvider,
)


def create_media_operations_router(
    media_library_provider: MediaLibraryProvider,
    reject_deep_standby: DeepStandbyGuard,
    daemon_url_provider: DaemonUrlProvider,
    operation_manager_provider: OperationManagerProvider | None = None,
    resource_locks_provider: ResourceLockProvider | None = None,
) -> APIRouter:
    router = APIRouter()
    service = MediaOperationsRouteService(
        media_library_provider,
        reject_deep_standby,
        daemon_url_provider,
        operation_manager_provider,
        resource_locks_provider,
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

    return router
