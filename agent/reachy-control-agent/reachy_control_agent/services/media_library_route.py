from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from ..schemas.envelope import envelope_ok
from ..schemas.media_library import (
    MediaCaptureRequest,
    MediaLibraryConfigRequest,
    media_library_archive_payload,
    media_library_capture_payload,
    media_library_config_payload,
    media_library_delete_payload,
    media_library_files_payload,
    media_library_status_payload,
)
from .media_library import MediaLibraryService

DeepStandbyGuard = Callable[[str], Awaitable[None]]
MediaLibraryProvider = Callable[[], MediaLibraryService]


class MediaLibraryRouteService:
    def __init__(
        self,
        media_library_provider: MediaLibraryProvider,
        reject_deep_standby: DeepStandbyGuard,
    ) -> None:
        self._media_library_provider = media_library_provider
        self._reject_deep_standby = reject_deep_standby

    def config(self) -> dict[str, Any]:
        return envelope_ok(media_library_config_payload(self._service().get_config()), "media")

    def update_config(self, request: MediaLibraryConfigRequest) -> dict[str, Any]:
        return envelope_ok(media_library_config_payload(self._service().update_config(request)), "media")

    def status(self) -> dict[str, Any]:
        return envelope_ok(media_library_status_payload(self._service().status()), "media")

    def list_files(self, category: str | None = None, limit: int = 500) -> dict[str, Any]:
        return envelope_ok(media_library_files_payload(self._service().list_files(category=category, limit=limit)), "media")

    async def save_capture(self, request: MediaCaptureRequest) -> dict[str, Any]:
        await self._reject_deep_standby("Media capture is disabled during deep standby")
        return envelope_ok(media_library_capture_payload(self._service().save_capture(request)), "media")

    def thumbnail_response(self, file_id: str) -> Any:
        return self._service().thumbnail_response(file_id)

    def download_response(self, file_id: str) -> Any:
        return self._service().download_response(file_id)

    def archive_file(self, file_id: str) -> dict[str, Any]:
        return envelope_ok(media_library_archive_payload(self._service().archive_file(file_id)), "media")

    def delete_file(self, file_id: str) -> dict[str, Any]:
        return envelope_ok(media_library_delete_payload(self._service().delete_file(file_id)), "media")

    def _service(self) -> MediaLibraryService:
        return self._media_library_provider()
