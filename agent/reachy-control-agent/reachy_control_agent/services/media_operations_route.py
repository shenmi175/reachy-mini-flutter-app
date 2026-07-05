from __future__ import annotations

import asyncio
import logging
from collections.abc import Awaitable, Callable, Mapping
from contextlib import AbstractAsyncContextManager
from datetime import datetime
from pathlib import Path
from typing import Any

import httpx
from fastapi import HTTPException

from ..clients import daemon as daemon_client
from ..schemas.envelope import envelope_error, envelope_ok
from ..schemas.media_library import MediaCaptureRequest, media_library_capture_payload
from ..schemas.media_operations import MediaRecordingStartRequest
from .concurrency import OperationFailed, OperationManager, ResourceLockRegistry, media_root_key, recording_key
from .media_library import MediaLibraryService
from .media_library_files import resolve_within

DeepStandbyGuard = Callable[[str], Awaitable[None]]
MediaLibraryProvider = Callable[[], MediaLibraryService]
DaemonUrlProvider = Callable[[], str]
OperationManagerProvider = Callable[[], Any]
ResourceLockProvider = Callable[[], Any]
AsyncClientContext = AbstractAsyncContextManager[httpx.AsyncClient]
ClientFactory = Callable[[], AsyncClientContext]

LOGGER = logging.getLogger(__name__)


class MediaOperationsRouteService:
    def __init__(
        self,
        media_library_provider: MediaLibraryProvider,
        reject_deep_standby: DeepStandbyGuard,
        daemon_url_provider: DaemonUrlProvider,
        operation_manager_provider: OperationManagerProvider | None = None,
        resource_locks_provider: ResourceLockProvider | None = None,
        client_factory: ClientFactory | None = None,
    ) -> None:
        self._media_library_provider = media_library_provider
        self._reject_deep_standby = reject_deep_standby
        self._daemon_url_provider = daemon_url_provider
        self._local_operation_manager = OperationManager()
        self._operation_manager_provider = operation_manager_provider
        self._local_resource_locks = ResourceLockRegistry()
        self._resource_locks_provider = resource_locks_provider
        self._client_factory = client_factory or (lambda: httpx.AsyncClient(timeout=httpx.Timeout(8.0, connect=1.0)))

    async def capture(self) -> dict[str, Any]:
        await self._reject_deep_standby("Media capture is disabled during deep standby")
        ready_error = self._require_media_root_ready(require_write=True, operation="capture")
        if ready_error is not None:
            return ready_error
        resource_key = self._media_root_key()

        async def work() -> dict[str, Any]:
            return await self._capture_now(resource_key)

        operation = await self._operations().submit(
            module="media",
            kind="media.capture",
            resource_key=resource_key,
            work=work,
            dedupe=False,
        )
        return envelope_ok(operation, "media")

    async def start_recording(self, request: MediaRecordingStartRequest) -> dict[str, Any]:
        await self._reject_deep_standby("Media recording is disabled during deep standby")
        ready_error = self._require_media_root_ready(require_write=True, operation="recording start")
        if ready_error is not None:
            return ready_error
        daemon_url = self._daemon_url_provider()
        resource_key = recording_key(daemon_url)
        media_key = self._media_root_key()

        async def work() -> dict[str, Any]:
            return await self._start_recording_now(request, resource_key, media_key)

        operation = await self._operations().submit(
            module="media",
            kind="media.recording.start",
            resource_key=resource_key,
            work=work,
            dedupe=True,
        )
        return envelope_ok(operation, "media")

    async def stop_recording(self) -> dict[str, Any]:
        daemon_url = self._daemon_url_provider()
        resource_key = recording_key(daemon_url)
        media_key = self._media_root_key()

        async def work() -> dict[str, Any]:
            return await self._stop_recording_now(resource_key, media_key)

        operation = await self._operations().submit(
            module="media",
            kind="media.recording.stop",
            resource_key=resource_key,
            work=work,
            dedupe=True,
        )
        return envelope_ok(operation, "media")

    async def _capture_now(self, media_key: str) -> dict[str, Any]:
        async with self._client_factory() as client:
            ok, data = await daemon_client.camera_capture(client, self._daemon_url_provider())
        if not ok or not _daemon_payload_ok(data):
            code, message, detail = _daemon_error(data, "daemon_camera_capture_failed")
            LOGGER.warning("media camera capture failed: %s %s", code, message)
            raise OperationFailed(code, message, detail)
        capture = dict(data)
        request = MediaCaptureRequest(
            imageBase64=str(capture.get("imageBase64") or ""),
            mediaType=str(capture.get("mediaType") or "image/jpeg"),
            filename=_capture_filename(capture.get("capturedAt")),
            capturedAt=_string_or_none(capture.get("capturedAt")),
        )
        try:
            async with self._locks().acquire(media_key):
                saved = await asyncio.to_thread(self._media_library_provider().save_capture, request)
        except HTTPException as exc:
            raise _operation_failed_from_http(exc, "media_capture_save_failed", "Capture save failed") from exc
        except Exception as exc:  # noqa: BLE001
            LOGGER.exception("media camera capture save failed")
            raise OperationFailed("media_capture_save_failed", str(exc) or exc.__class__.__name__) from exc
        LOGGER.info("media camera capture saved")
        payload = media_library_capture_payload(saved)
        payload["capture"] = _capture_metadata(capture)
        return payload

    async def _start_recording_now(self, request: MediaRecordingStartRequest, recording_resource_key: str, media_key: str) -> dict[str, Any]:
        async with self._locks().acquire(recording_resource_key):
            async with self._client_factory() as client:
                frame_ok, frame_data = await daemon_client.camera_capture(client, self._daemon_url_provider())
            if not frame_ok or not _daemon_payload_ok(frame_data) or not _capture_has_video_frame(frame_data):
                code, message, detail = _daemon_error(frame_data, "media_recording_no_video_frame")
                detail = detail if isinstance(detail, Mapping) else {"capture": detail}
                detail = {
                    "capture": dict(detail),
                    "captureErrorCode": code,
                    "captureErrorMessage": message,
                }
                detail["recordingBlocked"] = True
                LOGGER.warning("media recording start blocked by missing video frame: %s %s", code, message)
                raise OperationFailed(
                    "media_recording_no_video_frame",
                    "No valid camera frame is available for recording",
                    detail,
                )
            try:
                async with self._locks().acquire(media_key):
                    output_path = await asyncio.to_thread(
                        self._media_library_provider().allocate_recording_path,
                        request.filename,
                        request.capturedAt,
                    )
            except HTTPException as exc:
                raise _operation_failed_from_http(exc, "media_recording_root_not_ready", "Recording root is not ready") from exc
            except Exception as exc:  # noqa: BLE001
                LOGGER.exception("media recording path allocation failed")
                raise OperationFailed("media_recording_path_allocation_failed", str(exc) or exc.__class__.__name__) from exc
            async with self._client_factory() as client:
                ok, data = await daemon_client.recording_start(client, self._daemon_url_provider(), str(output_path))
        if not ok or not _daemon_payload_ok(data):
            code, message, detail = _daemon_error(data, "daemon_recording_start_failed")
            LOGGER.warning("media recording start failed: %s %s", code, message)
            raise OperationFailed(code, message, detail)
        payload = dict(data) if isinstance(data, Mapping) else {"daemon": data}
        payload["outputPath"] = str(output_path)
        LOGGER.info("media recording started: %s", output_path)
        return payload

    async def _stop_recording_now(self, recording_resource_key: str, media_key: str) -> dict[str, Any]:
        async with self._locks().acquire(recording_resource_key):
            async with self._client_factory() as client:
                ok, data = await daemon_client.recording_stop(client, self._daemon_url_provider())
            if not ok or not _daemon_payload_ok(data):
                code, message, detail = _daemon_error(data, "daemon_recording_stop_failed")
                LOGGER.warning("media recording stop failed: %s %s", code, message)
                raise OperationFailed(code, message, detail)
            payload = dict(data) if isinstance(data, Mapping) else {"daemon": data}
            path = payload.get("path") or payload.get("outputPath")
            async with self._locks().acquire(media_key):
                validation_error = await asyncio.to_thread(self._validate_recording_stop_payload, payload)
                if validation_error is not None:
                    code, message, detail = validation_error
                    LOGGER.warning("media recording stop returned invalid output: %s %s", code, message)
                    await asyncio.to_thread(self._cleanup_failed_recording, path)
                    raise OperationFailed(code, message, detail)
                try:
                    item = await asyncio.to_thread(self._media_library_provider().item_for_recording_path, str(path))
                except HTTPException as exc:
                    LOGGER.warning("media recording path rejected: %s", exc.detail)
                    await asyncio.to_thread(self._cleanup_failed_recording, path)
                    raise _operation_failed_from_http(exc, "media_recording_path_invalid", "Recording path is invalid") from exc
                except Exception as exc:  # noqa: BLE001
                    LOGGER.exception("media recording item lookup failed")
                    await asyncio.to_thread(self._cleanup_failed_recording, path)
                    raise OperationFailed("media_recording_item_failed", str(exc) or exc.__class__.__name__) from exc
                if item is None:
                    await asyncio.to_thread(self._cleanup_failed_recording, path)
                    raise OperationFailed(
                        "media_recording_item_missing",
                        "Recording file was not found in the media library",
                        {"path": str(path)},
                    )
        payload["item"] = item
        diagnostics = _recording_metadata_diagnostics(payload)
        if diagnostics:
            payload["diagnostics"] = diagnostics
            LOGGER.info("media recording stopped with diagnostics: %s", diagnostics)
        LOGGER.info("media recording stopped")
        return payload

    async def recording_status(self) -> dict[str, Any]:
        async with self._client_factory() as client:
            ok, data = await daemon_client.recording_status(client, self._daemon_url_provider())
        if not ok or not _daemon_payload_ok(data):
            code, message, detail = _daemon_error(data, "daemon_recording_status_failed")
            return envelope_error(code, message, "media", detail=detail)
        return envelope_ok(data, "media")

    async def stream_quality(self) -> dict[str, Any]:
        async with self._client_factory() as client:
            ok, data = await daemon_client.stream_quality(client, self._daemon_url_provider())
        if not ok or not _daemon_payload_ok(data):
            code, message, detail = _daemon_error(data, "media_stream_quality_unavailable")
            LOGGER.warning("media stream quality unavailable: %s %s", code, message)
            return envelope_error(code, message, "media", detail=detail)
        return envelope_ok(data, "media")

    def _require_media_root_ready(
        self,
        *,
        require_write: bool,
        operation: str,
    ) -> dict[str, Any] | None:
        try:
            self._media_library_provider().require_media_root_ready(require_write=require_write)
        except HTTPException as exc:
            LOGGER.warning("media %s blocked by media root state: %s", operation, exc.detail)
            return _http_exception_envelope(exc, "media_root_not_ready", "Media root is not ready")
        except Exception as exc:  # noqa: BLE001
            LOGGER.exception("media %s root readiness check failed", operation)
            return envelope_error("media_root_status_failed", str(exc) or exc.__class__.__name__, "media")
        return None

    def _validate_recording_stop_payload(self, payload: Mapping[str, Any]) -> tuple[str, str, dict[str, Any]] | None:
        path = payload.get("path") or payload.get("outputPath")
        detail = {"recording": dict(payload)}
        if not isinstance(path, str) or not path:
            return "media_recording_path_missing", "Daemon did not return a recording path", detail
        file_path = Path(path)
        if not file_path.exists() or not file_path.is_file():
            return "media_recording_file_missing", "Recording file does not exist after daemon stop", detail
        actual_size = file_path.stat().st_size
        detail["actualSizeBytes"] = actual_size
        if actual_size <= 4096:
            return "media_recording_empty_file", "Recording file is empty or too small after daemon stop", detail
        reported_size = _int_or_none(payload.get("sizeBytes"))
        if reported_size is not None and reported_size <= 4096:
            return "media_recording_empty_file", "Daemon returned an empty or too-small recording file", detail
        if not _looks_like_mp4(file_path):
            return "media_recording_invalid_mp4", "Recording file is not a valid MP4 container", detail
        if _string_lower(payload.get("mediaType")) != "video/mp4":
            return "media_recording_mediaType_missing", "Daemon recording payload did not confirm video/mp4 output", detail
        if _string_lower(payload.get("videoCodec")) not in {"h264", "h.264", "avc"}:
            return "media_recording_missing_video", "Daemon recording payload did not confirm an H.264 video track", detail
        if payload.get("hasAudio") is not True:
            return "media_recording_missing_audio", "Daemon recording payload did not confirm an audio track", detail
        if _string_lower(payload.get("audioCodec")) not in {"aac", "mpeg-4 aac"}:
            return "media_recording_missing_audio", "Daemon recording payload did not confirm an AAC audio track", detail
        audio_buffers = _int_or_none(payload.get("audioBuffers"))
        if audio_buffers is not None and audio_buffers <= 0:
            return "media_recording_missing_audio", "Daemon recording did not receive robot microphone audio", detail
        video_buffers = _int_or_none(payload.get("videoBuffers"))
        if video_buffers is not None and video_buffers <= 0:
            return "media_recording_missing_video", "Daemon recording did not receive video frames", detail
        return None

    def _cleanup_failed_recording(self, path: Any) -> None:
        if not isinstance(path, str) or not path:
            return
        try:
            root = self._media_library_provider().require_media_root_ready(require_write=False)
            resolved = resolve_within(root, Path(path))
            for candidate in _recording_cleanup_candidates(resolved):
                candidate.unlink(missing_ok=True)
            LOGGER.info("removed failed media recording output(s): %s", path)
        except Exception as exc:  # noqa: BLE001
            LOGGER.warning("failed recording cleanup skipped for %s: %s", path, exc)

    def _operations(self) -> OperationManager:
        manager = self._operation_manager_provider() if self._operation_manager_provider else None
        return manager if isinstance(manager, OperationManager) else self._local_operation_manager

    def _locks(self) -> ResourceLockRegistry:
        locks = self._resource_locks_provider() if self._resource_locks_provider else None
        return locks if isinstance(locks, ResourceLockRegistry) else self._local_resource_locks

    def _media_root_key(self) -> str:
        try:
            config = self._media_library_provider().get_config()
            root = config.get("mediaRoot") or "default"
        except Exception:  # noqa: BLE001
            root = "default"
        return media_root_key(str(root))


def _daemon_payload_ok(data: Any) -> bool:
    if isinstance(data, Mapping):
        ok = data.get("ok")
        return ok is not False
    return True


def _daemon_error(data: Any, fallback_code: str) -> tuple[str, str, Any]:
    if isinstance(data, Mapping):
        detail = data.get("detail")
        if isinstance(detail, Mapping):
            code = str(detail.get("code") or fallback_code)
            message = str(detail.get("message") or detail.get("error") or code)
            return code, message, dict(detail)
        if isinstance(detail, str) and detail:
            return fallback_code, detail, dict(data)
        error = data.get("error")
        if isinstance(error, Mapping):
            code = str(error.get("code") or fallback_code)
            message = str(error.get("message") or code)
            return code, message, dict(data)
        if data.get("message"):
            return fallback_code, str(data["message"]), dict(data)
    return fallback_code, str(data) if data else fallback_code, data


def _capture_has_video_frame(data: Any) -> bool:
    if not isinstance(data, Mapping):
        return False
    if data.get("ok") is False:
        return False
    media_type = _string_lower(data.get("mediaType"))
    if media_type and media_type not in {"image/jpeg", "image/jpg", "image/png"}:
        return False
    if _int_or_none(data.get("sizeBytes")) is not None:
        return (_int_or_none(data.get("sizeBytes")) or 0) > 0
    image_base64 = data.get("imageBase64")
    return isinstance(image_base64, str) and bool(image_base64.strip())


def _http_exception_envelope(exc: HTTPException, fallback_code: str, fallback_message: str) -> dict[str, Any]:
    detail = exc.detail
    if isinstance(detail, Mapping):
        code = str(detail.get("code") or fallback_code)
        message = str(detail.get("message") or fallback_message)
        return envelope_error(code, message, "media", detail=dict(detail))
    message = str(detail or fallback_message)
    return envelope_error(fallback_code, message, "media", detail={"statusCode": exc.status_code, "detail": detail})


def _operation_failed_from_http(exc: HTTPException, fallback_code: str, fallback_message: str) -> OperationFailed:
    detail = exc.detail
    if isinstance(detail, Mapping):
        return OperationFailed(
            str(detail.get("code") or fallback_code),
            str(detail.get("message") or fallback_message),
            dict(detail),
        )
    return OperationFailed(
        fallback_code,
        str(detail or fallback_message),
        {"statusCode": exc.status_code, "detail": detail},
    )


def _capture_filename(captured_at: Any) -> str:
    stamp = _parse_timestamp(captured_at) or datetime.now()
    return f"reachy-capture-{stamp:%Y%m%d-%H%M%S}.jpg"


def _parse_timestamp(value: Any) -> datetime | None:
    if not isinstance(value, str) or not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone().replace(tzinfo=None)
    except ValueError:
        return None


def _string_or_none(value: Any) -> str | None:
    return value if isinstance(value, str) and value else None


def _string_lower(value: Any) -> str:
    return str(value or "").strip().lower()


def _recording_cleanup_candidates(path: Path) -> list[Path]:
    candidates = [path]
    if path.suffix.lower() == ".mp4" and not path.name.endswith(".part.mp4"):
        candidates.append(path.with_name(f"{path.stem}.part.mp4"))
    elif path.name.endswith(".part.mp4"):
        final_name = path.name.removesuffix(".part.mp4") + ".mp4"
        candidates.append(path.with_name(final_name))
    return candidates


def _capture_metadata(capture: Mapping[str, Any]) -> dict[str, Any]:
    return {
        key: capture.get(key)
        for key in ("mediaType", "sizeBytes", "width", "height", "fps", "capturedAt", "source")
        if capture.get(key) is not None
    }


def _recording_metadata_diagnostics(payload: Mapping[str, Any]) -> list[dict[str, Any]]:
    diagnostics: list[dict[str, Any]] = []
    expected = {
        "mediaType": "video/mp4",
        "videoCodec": "h264",
        "audioCodec": "aac",
        "hasAudio": True,
    }
    for key, expected_value in expected.items():
        value = payload.get(key)
        if value is None:
            diagnostics.append(
                {
                    "code": f"media_recording_{key}_missing",
                    "message": f"Daemon recording payload did not include {key}",
                },
            )
            continue
        if isinstance(expected_value, str):
            if str(value).lower() != expected_value:
                diagnostics.append(
                    {
                        "code": f"media_recording_{key}_unexpected",
                        "message": f"Daemon recording payload reported unexpected {key}",
                        "expected": expected_value,
                        "actual": value,
                    },
                )
        elif value is not expected_value:
            diagnostics.append(
                {
                    "code": f"media_recording_{key}_unexpected",
                    "message": f"Daemon recording payload reported unexpected {key}",
                    "expected": expected_value,
                    "actual": value,
                },
            )
    return diagnostics


def _int_or_none(value: Any) -> int | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, float):
        return int(value)
    if isinstance(value, str):
        try:
            return int(value)
        except ValueError:
            return None
    return None


def _looks_like_mp4(path: Path) -> bool:
    try:
        with path.open("rb") as handle:
            header = handle.read(16)
        return len(header) >= 12 and header[4:8] == b"ftyp"
    except OSError:
        return False
