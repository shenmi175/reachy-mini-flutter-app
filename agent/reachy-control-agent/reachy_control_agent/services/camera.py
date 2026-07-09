from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from typing import Any

import httpx

from ..clients.daemon import camera_specs as daemon_camera_specs
from ..clients.daemon import media_status as daemon_media_status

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
    (
        (daemon_ok, specs),
        (media_ok, media),
    ) = await asyncio.gather(
        specs_task,
        media_task,
    )
    return camera_catalog_from_specs(
        daemon_ok,
        specs,
        media_ok=media_ok,
        media=media,
    )


def camera_catalog_from_specs(
    daemon_ok: bool,
    specs: Any,
    *,
    media_ok: bool = True,
    media: Any = None,
) -> dict[str, Any]:
    sources: list[dict[str, Any]] = []
    if daemon_ok:
        resolution = first_resolution(specs)
        health = _camera_health(media_ok, media)
        sources.append(
            {
                "id": "agent-local-camera",
                "label": "Agent Local Camera",
                "kind": "agent-local-camera",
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
                },
            },
        )
    raw = (
        specs
        if not daemon_ok
        else {
            "specs": specs,
            "mediaStatus": media,
        }
    )
    return {"activeCameraId": sources[0]["id"] if sources else None, "sources": sources, "raw": raw}


def _camera_health(
    media_ok: bool,
    media: Any,
) -> dict[str, Any]:
    media_record = media if isinstance(media, dict) else {}
    errors: list[dict[str, Any]] = []
    if not media_ok:
        errors.append({"code": "daemon_media_status_unavailable", "message": _error_message(media)})

    if media_record.get("released") is True:
        return _health(
            False,
            "unavailable",
            "daemon_media_released",
            [*errors, {"code": "daemon_media_released", "message": "Daemon media is released"}],
        )
    if media_record.get("no_media") is True or media_record.get("available") is False:
        return _health(
            False,
            "unavailable",
            "daemon_media_unavailable",
            [*errors, {"code": "daemon_media_unavailable", "message": "Daemon media is unavailable"}],
        )

    return _health(True, "ready", "daemon_media_available", errors)


def _health(
    ready: bool,
    status: str,
    detail: str,
    errors: list[dict[str, Any]],
) -> dict[str, Any]:
    return {
        "ready": ready,
        "status": status,
        "detail": detail,
        "videoBuffers": 0,
        "audioBuffers": 0,
        "errors": errors,
    }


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
