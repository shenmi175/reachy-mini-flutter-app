from __future__ import annotations

import base64
from collections.abc import Awaitable, Callable
from contextlib import AbstractAsyncContextManager
from datetime import datetime
from pathlib import Path
from typing import Any

import httpx

from ..schemas.envelope import envelope_error, envelope_ok
from ..schemas.media_library import MediaCaptureRequest
from ..schemas.media_operations import MediaRecordingStartRequest
from .concurrency import OperationFailed, OperationManager, media_root_key, recording_key
from .media_library import MediaLibraryService
from .media_library_files import MIN_VALID_RECORDING_BYTES
from .official_webrtc_worker_client import (
    OfficialWebRtcMediaWorkerClient,
    OfficialWebRtcWorkerError,
    default_official_media_worker,
)
from ..workers.official_webrtc_media_worker import read_cached_preview_frame

DeepStandbyGuard = Callable[[str], Awaitable[None]]
MediaLibraryProvider = Callable[[], MediaLibraryService]
DaemonUrlProvider = Callable[[], str]
OperationManagerProvider = Callable[[], Any]
ResourceLockProvider = Callable[[], Any]
AsyncClientContext = AbstractAsyncContextManager[httpx.AsyncClient]
ClientFactory = Callable[[], AsyncClientContext]
MediaWorkerProvider = Callable[[], OfficialWebRtcMediaWorkerClient]


class MediaOperationsRouteService:
    def __init__(
        self,
        media_library_provider: MediaLibraryProvider,
        reject_deep_standby: DeepStandbyGuard,
        daemon_url_provider: DaemonUrlProvider,
        operation_manager_provider: OperationManagerProvider | None = None,
        resource_locks_provider: ResourceLockProvider | None = None,
        client_factory: ClientFactory | None = None,
        media_worker_provider: MediaWorkerProvider | None = None,
    ) -> None:
        self._media_library_provider = media_library_provider
        self._reject_deep_standby = reject_deep_standby
        self._daemon_url_provider = daemon_url_provider
        self._operation_manager_provider = operation_manager_provider
        self._resource_locks_provider = resource_locks_provider
        self._client_factory = client_factory or (lambda: httpx.AsyncClient(timeout=httpx.Timeout(8.0, connect=1.0)))
        self._media_worker_provider = media_worker_provider or default_official_media_worker

    async def capture(self) -> dict[str, Any]:
        await self._reject_deep_standby("Media capture is disabled during deep standby")
        return await self._submit_or_run(
            module="media",
            kind="capture",
            resource_key=media_root_key(self._media_library_provider().get_config()["mediaRoot"]),
            work=self._capture_now,
        )

    async def start_recording(self, request: MediaRecordingStartRequest) -> dict[str, Any]:
        await self._reject_deep_standby("Media recording is disabled during deep standby")
        return await self._submit_or_run(
            module="media",
            kind="recording-start",
            resource_key=recording_key("official-webrtc"),
            work=lambda: self._start_recording_now(request),
        )

    async def stop_recording(self) -> dict[str, Any]:
        return await self._submit_or_run(
            module="media",
            kind="recording-stop",
            resource_key=recording_key("official-webrtc"),
            work=self._stop_recording_now,
        )

    async def recording_status(self) -> dict[str, Any]:
        try:
            return envelope_ok(await self._media_worker_provider().recording_status(), "media")
        except OfficialWebRtcWorkerError as exc:
            return envelope_ok(_worker_error_status(exc), "media")

    async def stream_quality(self) -> dict[str, Any]:
        try:
            return envelope_ok(await self._media_worker_provider().stream_quality(), "media")
        except OfficialWebRtcWorkerError as exc:
            return envelope_error(exc.code, exc.message, "media", detail=exc.detail)

    async def latest_frame(
        self,
        *,
        quality: int = 70,
        max_width: int = 960,
        max_height: int = 540,
    ) -> tuple[bytes, dict[str, Any]]:
        await self._reject_deep_standby("Camera live preview is disabled during deep standby")
        cached = read_cached_preview_frame(max_width=max_width, max_height=max_height)
        if cached is not None:
            return cached
        try:
            frame = await self._media_worker_provider().latest_frame(
                daemon_url=self._daemon_url_provider(),
                media_type="image/jpeg",
                quality=quality,
                max_width=max_width,
                max_height=max_height,
                wait_seconds=0.15,
            )
        except OfficialWebRtcWorkerError as exc:
            raise OperationFailed(exc.code, exc.message, exc.detail) from exc
        data = base64.b64decode(str(frame.get("imageBase64") or ""))
        return data, {key: value for key, value in frame.items() if key != "imageBase64"}

    async def _capture_now(self) -> dict[str, Any]:
        try:
            capture = await self._media_worker_provider().capture(daemon_url=self._daemon_url_provider())
        except OfficialWebRtcWorkerError as exc:
            raise OperationFailed(exc.code, exc.message, exc.detail) from exc
        saved = self._media_library_provider().save_capture(
            MediaCaptureRequest(
                imageBase64=str(capture.get("imageBase64") or ""),
                mediaType=str(capture.get("mediaType") or "image/png"),
                capturedAt=datetime.now().isoformat(),
            )
        )
        return {
            "ok": True,
            "source": str(capture.get("source") or "official-local"),
            "capture": {key: value for key, value in capture.items() if key != "imageBase64"},
            "item": saved.get("item"),
        }

    async def _start_recording_now(self, request: MediaRecordingStartRequest) -> dict[str, Any]:
        path = self._media_library_provider().allocate_recording_path(
            filename=request.filename,
            captured_at=request.capturedAt,
        )
        try:
            return await self._media_worker_provider().start_recording(
                daemon_url=self._daemon_url_provider(),
                path=str(path),
            )
        except OfficialWebRtcWorkerError as exc:
            Path(path).unlink(missing_ok=True)
            raise OperationFailed(exc.code, exc.message, exc.detail) from exc

    async def _stop_recording_now(self) -> dict[str, Any]:
        try:
            status = await self._media_worker_provider().stop_recording()
        except OfficialWebRtcWorkerError as exc:
            raise OperationFailed(exc.code, exc.message, exc.detail) from exc
        path = Path(str(status.get("path") or ""))
        size = path.stat().st_size if path.exists() else int(status.get("sizeBytes") or 0)
        if size <= MIN_VALID_RECORDING_BYTES:
            path.unlink(missing_ok=True)
            raise OperationFailed(
                "media_recording_empty_file",
                "Recording file is empty; no valid video frame was captured",
                status,
            )
        item = self._media_library_provider().item_for_recording_path(path)
        return {**status, "ok": True, "item": item, "sizeBytes": size}

    async def _submit_or_run(
        self,
        *,
        module: str,
        kind: str,
        resource_key: str,
        work: Callable[[], Awaitable[dict[str, Any]]],
    ) -> dict[str, Any]:
        manager = self._operation_manager_provider() if self._operation_manager_provider else None
        if isinstance(manager, OperationManager):
            accepted = await manager.submit(
                module=module,
                kind=kind,
                resource_key=resource_key,
                work=work,
            )
            return envelope_ok(accepted, module)
        try:
            return envelope_ok(await work(), module)
        except OperationFailed as exc:
            return envelope_error(exc.code, exc.message, module, detail=exc.detail)


def _worker_error_status(exc: OfficialWebRtcWorkerError) -> dict[str, Any]:
    detail = exc.detail if isinstance(exc.detail, dict) else {}
    return {
        "ok": False,
        "supported": False,
        "state": "failed",
        "running": False,
        "path": None,
        "durationMs": 0,
        "sizeBytes": 0,
        "videoFrames": 0,
        "audioSamples": 0,
        "hasAudio": False,
        "audioReady": False,
        "audioRequired": False,
        "videoCodec": "h264",
        "audioCodec": "none",
        "mediaType": "video/mp4",
        "blockedReason": f"{exc.code}: {exc.message}",
        "lastError": exc.message,
        "workerDiagnostics": detail
        if detail.get("elements") is not None or detail.get("workerDiagnostics") is None
        else detail.get("workerDiagnostics"),
        "detail": {"code": exc.code, "message": exc.message, "detail": exc.detail},
    }
