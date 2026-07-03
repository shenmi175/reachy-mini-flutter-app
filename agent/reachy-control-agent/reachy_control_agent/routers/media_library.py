from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.media_library import (
    MediaCaptureRequest,
    MediaLibraryArchiveEnvelope,
    MediaLibraryCaptureEnvelope,
    MediaLibraryConfigEnvelope,
    MediaLibraryConfigRequest,
    MediaLibraryDeleteEnvelope,
    MediaLibraryFilesEnvelope,
    MediaLibraryStatusEnvelope,
)
from ..services.media_library_route import DeepStandbyGuard, MediaLibraryProvider, MediaLibraryRouteService


def create_media_library_router(
    media_library_provider: MediaLibraryProvider,
    reject_deep_standby: DeepStandbyGuard,
) -> APIRouter:
    router = APIRouter()
    service = MediaLibraryRouteService(media_library_provider, reject_deep_standby)

    @router.get("/api/v2/media/library/config", response_model=MediaLibraryConfigEnvelope, response_model_exclude_none=True)
    async def media_library_config_v2() -> dict[str, Any]:
        return service.config()

    @router.put("/api/v2/media/library/config", response_model=MediaLibraryConfigEnvelope, response_model_exclude_none=True)
    async def media_library_update_config_v2(request: MediaLibraryConfigRequest) -> dict[str, Any]:
        return service.update_config(request)

    @router.get("/api/v2/media/library/status", response_model=MediaLibraryStatusEnvelope, response_model_exclude_none=True)
    async def media_library_status_v2() -> dict[str, Any]:
        return await service.status()

    @router.get("/api/v2/media/library/files", response_model=MediaLibraryFilesEnvelope, response_model_exclude_none=True)
    async def media_library_files_v2(category: str | None = None, limit: int = 500) -> dict[str, Any]:
        return await service.list_files(category=category, limit=limit)

    @router.post("/api/v2/media/library/captures", response_model=MediaLibraryCaptureEnvelope, response_model_exclude_none=True)
    async def media_library_capture_v2(request: MediaCaptureRequest) -> dict[str, Any]:
        return await service.save_capture(request)

    @router.get("/api/v2/media/library/files/{file_id}/thumbnail", response_model=None)
    async def media_library_thumbnail_v2(file_id: str) -> Any:
        return service.thumbnail_response(file_id)

    @router.get("/api/v2/media/library/files/{file_id}/download", response_model=None)
    async def media_library_download_v2(file_id: str) -> Any:
        return service.download_response(file_id)

    @router.post("/api/v2/media/library/files/{file_id}/archive", response_model=MediaLibraryArchiveEnvelope, response_model_exclude_none=True)
    async def media_library_archive_v2(file_id: str) -> dict[str, Any]:
        return service.archive_file(file_id)

    @router.delete("/api/v2/media/library/files/{file_id}", response_model=MediaLibraryDeleteEnvelope, response_model_exclude_none=True)
    async def media_library_delete_v2(file_id: str) -> dict[str, Any]:
        return service.delete_file(file_id)

    return router
