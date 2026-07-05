from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from typing import Any

import httpx

from ..clients.daemon import camera_specs as daemon_camera_specs
from ..clients.daemon import media_status as daemon_media_status
from ..clients.daemon import recording_status as daemon_recording_status
from ..clients.daemon import stream_quality as daemon_stream_quality

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]


def first_resolution(specs: Any) -> dict[str, Any]:
    if not isinstance(specs, dict):
        return {}
    resolutions = specs.get("available_resolutions") or []
    if not resolutions or not isinstance(resolutions[0], dict):
        return {}
    first = resolutions[0]
    return {"width": first.get("width"), "height": first.get("height"), "fps": first.get("fps")}


async def build_camera_catalog(
    client: httpx.AsyncClient,
    daemon_url: str,
    get_json: JsonGetter,
) -> dict[str, Any]:
    specs_task = asyncio.create_task(daemon_camera_specs(client, daemon_url, get_json))
    media_task = asyncio.create_task(daemon_media_status(client, daemon_url, get_json))
    recording_task = asyncio.create_task(daemon_recording_status(client, daemon_url, get_json))
    quality_task = asyncio.create_task(daemon_stream_quality(client, daemon_url, get_json))
    (
        (daemon_ok, specs),
        (media_ok, media),
        (recording_ok, recording),
        (quality_ok, quality),
    ) = await asyncio.gather(
        specs_task,
        media_task,
        recording_task,
        quality_task,
    )
    return camera_catalog_from_specs(
        daemon_ok,
        specs,
        media_ok=media_ok,
        media=media,
        recording_ok=recording_ok,
        recording=recording,
        quality_ok=quality_ok,
        quality=quality,
    )


def camera_catalog_from_specs(
    daemon_ok: bool,
    specs: Any,
    *,
    media_ok: bool = True,
    media: Any = None,
    recording_ok: bool = True,
    recording: Any = None,
    quality_ok: bool = False,
    quality: Any = None,
) -> dict[str, Any]:
    sources: list[dict[str, Any]] = []
    if daemon_ok:
        resolution = first_resolution(specs)
        health = _camera_health(
            media_ok,
            media,
            recording_ok,
            recording,
            quality_ok,
            quality,
        )
        sources.append(
            {
                "id": "daemon-webrtc",
                "label": "Daemon WebRTC",
                "kind": "daemon-webrtc",
                "active": True,
                "realtime": True,
                "ready": health["ready"],
                "available": health["ready"],
                "status": health["status"],
                "detail": health["detail"],
                **resolution,
                "videoBuffers": health["videoBuffers"],
                "audioBuffers": health["audioBuffers"],
                "errors": health["errors"],
                "raw": {
                    "specs": specs,
                    "mediaStatus": media,
                    "recordingStatus": recording,
                    "streamQuality": quality,
                },
            },
        )
    raw = (
        specs
        if not daemon_ok
        else {
            "specs": specs,
            "mediaStatus": media,
            "recordingStatus": recording,
            "streamQuality": quality,
        }
    )
    return {"activeCameraId": sources[0]["id"] if sources else None, "sources": sources, "raw": raw}


def _camera_health(
    media_ok: bool,
    media: Any,
    recording_ok: bool,
    recording: Any,
    quality_ok: bool,
    quality: Any,
) -> dict[str, Any]:
    media_record = media if isinstance(media, dict) else {}
    recording_record = recording if isinstance(recording, dict) else {}
    quality_record = quality if isinstance(quality, dict) else {}
    errors: list[dict[str, Any]] = []
    if not media_ok:
        errors.append({"code": "daemon_media_status_unavailable", "message": _error_message(media)})
    if not recording_ok:
        errors.append({"code": "daemon_recording_status_unavailable", "message": _error_message(recording)})
    if quality_ok and not _stream_quality_has_metrics(quality_record):
        errors.append(
            {
                "code": "daemon_stream_quality_incomplete",
                "message": "Stream quality metrics are incomplete",
            },
        )
    elif not quality_ok and quality:
        errors.append({"code": "daemon_stream_quality_unavailable", "message": _error_message(quality)})

    if media_record.get("released") is True:
        return _health(
            False,
            "unavailable",
            "daemon_media_released",
            recording_record,
            [*errors, {"code": "daemon_media_released", "message": "Daemon media is released"}],
        )
    if media_record.get("no_media") is True or media_record.get("available") is False:
        return _health(
            False,
            "unavailable",
            "daemon_media_unavailable",
            recording_record,
            [*errors, {"code": "daemon_media_unavailable", "message": "Daemon media is unavailable"}],
        )

    if quality_ok and _stream_quality_has_metrics(quality_record):
        return _health(True, "ready", "daemon_stream_quality_ready", recording_record, errors)

    return _health(True, "ready", "daemon_media_available", recording_record, errors)


def _health(
    ready: bool,
    status: str,
    detail: str,
    recording: dict[str, Any],
    errors: list[dict[str, Any]],
) -> dict[str, Any]:
    return {
        "ready": ready,
        "status": status,
        "detail": detail,
        "videoBuffers": _int_value(recording.get("videoBuffers")) or 0,
        "audioBuffers": _int_value(recording.get("audioBuffers")) or 0,
        "errors": errors,
    }


def _stream_quality_has_metrics(quality: dict[str, Any]) -> bool:
    if quality.get("ok") is False:
        return False
    if quality.get("metricsComplete") is False or quality.get("complete") is False:
        return False
    if quality.get("metricsComplete") is True or quality.get("complete") is True:
        return True
    for key in (
        "bitrateKbps",
        "bitrate",
        "packetLossPercent",
        "droppedFrames",
        "qualityScore",
    ):
        if quality.get(key) is not None:
            return True
    return bool(
        _int_value(quality.get("width"))
        and _int_value(quality.get("height"))
        and _int_value(quality.get("fps"))
    )


def _int_value(value: Any) -> int | None:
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


def _error_message(value: Any) -> str:
    if isinstance(value, dict):
        detail = value.get("detail")
        if isinstance(detail, dict):
            return str(detail.get("message") or detail.get("code") or "unavailable")
        if isinstance(detail, str) and detail:
            return detail
        error = value.get("error")
        if error:
            return str(error)
    return str(value) if value else "unavailable"
