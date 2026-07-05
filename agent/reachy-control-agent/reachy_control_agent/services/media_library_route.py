from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from typing import Any

from fastapi import HTTPException

from ..schemas.envelope import envelope_error, envelope_ok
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
from .concurrency import ResourceLockRegistry, media_root_key
from .media_library import MediaLibraryService

DeepStandbyGuard = Callable[[str], Awaitable[None]]
MediaLibraryProvider = Callable[[], MediaLibraryService]
ResourceLockProvider = Callable[[], Any]


class MediaLibraryRouteService:
    def __init__(
        self,
        media_library_provider: MediaLibraryProvider,
        reject_deep_standby: DeepStandbyGuard,
        resource_locks_provider: ResourceLockProvider | None = None,
        route_timeout_seconds: float = 3.0,
    ) -> None:
        self._media_library_provider = media_library_provider
        self._reject_deep_standby = reject_deep_standby
        self._local_resource_locks = ResourceLockRegistry()
        self._resource_locks_provider = resource_locks_provider
        self._route_timeout_seconds = route_timeout_seconds

    def config(self) -> dict[str, Any]:
        return envelope_ok(media_library_config_payload(self._service().get_config()), "media")

    def update_config(self, request: MediaLibraryConfigRequest) -> dict[str, Any]:
        return envelope_ok(media_library_config_payload(self._service().update_config(request)), "media")

    async def status(self) -> dict[str, Any]:
        try:
            data = await asyncio.wait_for(
                asyncio.to_thread(self._service().status),
                timeout=self._route_timeout_seconds,
            )
        except TimeoutError:
            return envelope_error(
                "media_library_status_timeout",
                "Media library status timed out",
                "media",
            )
        except Exception as exc:  # noqa: BLE001
            return envelope_error(
                "media_library_status_error",
                str(exc) or exc.__class__.__name__,
                "media",
            )
        return envelope_ok(media_library_status_payload(data), "media")

    async def list_files(self, category: str | None = None, limit: int = 500) -> dict[str, Any]:
        try:
            data = await asyncio.wait_for(
                asyncio.to_thread(
                    self._service().list_files,
                    category=category,
                    limit=limit,
                ),
                timeout=self._route_timeout_seconds,
            )
        except TimeoutError:
            return envelope_error(
                "media_library_files_timeout",
                "Media library file listing timed out",
                "media",
            )
        except Exception as exc:  # noqa: BLE001
            return envelope_error(
                "media_library_files_error",
                str(exc) or exc.__class__.__name__,
                "media",
            )
        return envelope_ok(media_library_files_payload(data), "media")

    async def summary(
        self,
        category: str | None = None,
        limit: int = 500,
        prefetch_thumbnails: bool = True,
        thumbnail_limit: int = 24,
    ) -> dict[str, Any]:
        status_task = asyncio.create_task(self._status_data())
        files_task = asyncio.create_task(self._files_data(category=category, limit=limit))
        status_result, files_result = await asyncio.gather(status_task, files_task, return_exceptions=True)
        errors: list[dict[str, Any]] = []
        status_payload: dict[str, Any] | None = None
        files_payload: dict[str, Any] | None = None
        if isinstance(status_result, Exception):
            errors.append(_exception_error("media_library_status_error", status_result))
        else:
            status_payload = media_library_status_payload(status_result)
        if isinstance(files_result, Exception):
            errors.append(_exception_error("media_library_files_error", files_result))
        else:
            files_payload = media_library_files_payload(files_result)
        prefetch = await self._prefetch_thumbnails(
            files_payload.get("items", []) if files_payload else [],
            enabled=prefetch_thumbnails,
            limit=thumbnail_limit,
        )
        ok = bool(status_payload and status_payload.get("ok")) and bool(files_payload and files_payload.get("ok")) and not errors
        return envelope_ok(
            {
                "ok": ok,
                "mode": "direct-nas",
                "status": status_payload,
                "files": files_payload,
                "thumbnailPrefetch": prefetch,
                "errors": errors,
            },
            "media",
        )

    async def save_capture(self, request: MediaCaptureRequest) -> dict[str, Any]:
        await self._reject_deep_standby("Media capture is disabled during deep standby")
        try:
            async with self._locks().acquire(self._media_root_key()):
                data = await asyncio.to_thread(self._service().save_capture, request)
        except HTTPException as exc:
            return _http_exception_envelope(exc, "media_capture_save_failed", "Capture save failed")
        except Exception as exc:  # noqa: BLE001
            return envelope_error("media_capture_save_failed", str(exc) or exc.__class__.__name__, "media")
        return envelope_ok(media_library_capture_payload(data), "media")

    def thumbnail_response(self, file_id: str) -> Any:
        return self._service().thumbnail_response(file_id)

    def download_response(self, file_id: str) -> Any:
        return self._service().download_response(file_id)

    async def archive_file(self, file_id: str) -> dict[str, Any]:
        try:
            async with self._locks().acquire(self._media_root_key()):
                data = await asyncio.to_thread(self._service().archive_file, file_id)
        except HTTPException as exc:
            return _http_exception_envelope(exc, "media_library_archive_failed", "Archive failed")
        except Exception as exc:  # noqa: BLE001
            return envelope_error("media_library_archive_failed", str(exc) or exc.__class__.__name__, "media")
        return envelope_ok(media_library_archive_payload(data), "media")

    async def delete_file(self, file_id: str) -> dict[str, Any]:
        try:
            async with self._locks().acquire(self._media_root_key()):
                data = await asyncio.to_thread(self._service().delete_file, file_id)
        except HTTPException as exc:
            return _http_exception_envelope(exc, "media_library_delete_failed", "Delete failed")
        except Exception as exc:  # noqa: BLE001
            return envelope_error("media_library_delete_failed", str(exc) or exc.__class__.__name__, "media")
        return envelope_ok(media_library_delete_payload(data), "media")

    def _service(self) -> MediaLibraryService:
        return self._media_library_provider()

    async def _status_data(self) -> dict[str, Any]:
        return await asyncio.wait_for(
            asyncio.to_thread(self._service().status),
            timeout=self._route_timeout_seconds,
        )

    async def _files_data(self, category: str | None, limit: int) -> dict[str, Any]:
        return await asyncio.wait_for(
            asyncio.to_thread(
                self._service().list_files,
                category=category,
                limit=limit,
            ),
            timeout=self._route_timeout_seconds,
        )

    async def _prefetch_thumbnails(self, items: list[Any], *, enabled: bool, limit: int) -> dict[str, Any]:
        if not enabled:
            return {"requested": 0, "completed": 0, "items": [], "errors": []}
        selected = [item for item in items if isinstance(item, dict) and item.get("id")][: max(0, min(limit, 50))]
        semaphore = asyncio.Semaphore(6)

        async def prefetch(item: dict[str, Any]) -> dict[str, Any]:
            file_id = str(item["id"])
            async with semaphore:
                try:
                    response = await asyncio.to_thread(self._service().thumbnail_response, file_id)
                except Exception as exc:  # noqa: BLE001
                    return {"id": file_id, "ok": False, "error": str(exc) or exc.__class__.__name__}
                return {
                    "id": file_id,
                    "ok": True,
                    "mediaType": getattr(response, "media_type", None),
                }

        results = await asyncio.gather(*(prefetch(item) for item in selected))
        errors = [result for result in results if not result.get("ok")]
        return {
            "requested": len(selected),
            "completed": len(results) - len(errors),
            "items": results,
            "errors": errors,
        }

    def _locks(self) -> ResourceLockRegistry:
        locks = self._resource_locks_provider() if self._resource_locks_provider else None
        return locks if isinstance(locks, ResourceLockRegistry) else self._local_resource_locks

    def _media_root_key(self) -> str:
        try:
            config = self._service().get_config()
            root = config.get("mediaRoot") or "default"
        except Exception:  # noqa: BLE001
            root = "default"
        return media_root_key(str(root))


def _http_exception_envelope(exc: HTTPException, fallback_code: str, fallback_message: str) -> dict[str, Any]:
    detail = exc.detail
    if isinstance(detail, dict):
        return envelope_error(
            str(detail.get("code") or fallback_code),
            str(detail.get("message") or fallback_message),
            "media",
            detail=dict(detail),
        )
    return envelope_error(fallback_code, str(detail or fallback_message), "media", detail={"statusCode": exc.status_code, "detail": detail})


def _exception_error(code: str, exc: Exception) -> dict[str, Any]:
    if isinstance(exc, TimeoutError):
        return {"code": f"{code}_timeout", "message": "Media library aggregate component timed out"}
    return {"code": code, "message": str(exc) or exc.__class__.__name__}
