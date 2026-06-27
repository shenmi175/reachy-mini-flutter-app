from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

import httpx

from ..clients.daemon import camera_specs as daemon_camera_specs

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
    daemon_ok, specs = await daemon_camera_specs(client, daemon_url, get_json)
    return camera_catalog_from_specs(daemon_ok, specs)


def camera_catalog_from_specs(daemon_ok: bool, specs: Any) -> dict[str, Any]:
    sources: list[dict[str, Any]] = []
    if daemon_ok:
        resolution = first_resolution(specs)
        sources.append({
            "id": "daemon-webrtc",
            "label": "Daemon WebRTC",
            "kind": "daemon-webrtc",
            "active": True,
            "realtime": True,
            "status": "ready",
            **resolution,
            "raw": specs,
        })
    return {"activeCameraId": sources[0]["id"] if sources else None, "sources": sources, "raw": specs}
