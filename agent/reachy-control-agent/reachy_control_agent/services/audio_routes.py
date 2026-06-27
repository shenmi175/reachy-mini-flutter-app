from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from .audio import (
    BLUEALSA_OUTPUT_PCM,
    BLUEALSA_REACHY_ROUTE_ID,
    audio_path_ready,
    command_errors,
    detect_alsa_summary,
    first_active_audio_stream,
    parse_wpctl_status,
    resolve_audio_route,
    status_error,
)
from .controlled_commands import ControlledCommandRunner

PlaybackStatusProvider = Callable[[], Awaitable[dict[str, Any]]]


async def audio_routes(
    *,
    runner: ControlledCommandRunner,
    mixer: Any,
    backend: dict[str, Any],
    playback_status: PlaybackStatusProvider,
    timestamp_ms: Callable[[], int],
) -> dict[str, Any]:
    playback = await playback_status() if backend.get("tools", {}).get("bluealsa") else None
    mixer_status = await mixer.status()
    active_stream = first_active_audio_stream(playback)
    audible_path_ready = audio_path_ready(backend, playback, mixer_status)
    if backend.get("mode") == "bluealsa":
        return bluealsa_route_payload(
            backend=backend,
            playback=playback,
            mixer=mixer_status,
            active_stream=active_stream,
            audible_path_ready=audible_path_ready,
            timestamp_ms=timestamp_ms,
        )
    if not runner.exists("wpctl"):
        return {
            "backend": backend,
            "routes": [],
            "defaultRouteId": None,
            "playback": playback,
            "mixer": mixer_status,
            "activeStream": active_stream,
            "audiblePathReady": audible_path_ready,
            "errors": [status_error("wpctl_missing", "wpctl is not installed or not on PATH"), *backend.get("errors", [])],
            "repairActions": backend.get("repairActions", []),
            "timestamp": timestamp_ms(),
        }
    output = await runner.run(["wpctl", "status"], timeout=5)
    routes = parse_wpctl_status(output.stdout)
    reachy_route = next((route for route in routes if route.get("isReachySpeaker")), None)
    errors = command_errors([output])
    if output.ok and not reachy_route:
        errors.append(status_error("reachy_speaker_route_missing", "Reachy speaker is not exposed as a PipeWire sink"))
    default_route = next((route for route in routes if route.get("default")), None)
    return {
        "backend": backend,
        "routes": routes,
        "defaultRouteId": default_route.get("id") if default_route else None,
        "reachySpeakerRouteId": reachy_route.get("id") if reachy_route else None,
        "playback": playback,
        "mixer": mixer_status,
        "activeStream": active_stream,
        "audiblePathReady": audible_path_ready,
        "errors": [*errors, *backend.get("errors", [])],
        "repairActions": backend.get("repairActions", []),
        "timestamp": timestamp_ms(),
    }


def bluealsa_route_payload(
    *,
    backend: dict[str, Any],
    playback: dict[str, Any] | None,
    mixer: dict[str, Any],
    active_stream: dict[str, Any] | None,
    audible_path_ready: bool,
    timestamp_ms: Callable[[], int],
) -> dict[str, Any]:
    route = {
        "id": BLUEALSA_REACHY_ROUTE_ID,
        "name": "BlueALSA -> Reachy Mini speaker",
        "kind": "bluealsa-aplay",
        "default": True,
        "available": bool(playback and playback.get("serviceActive") and playback.get("playerActive") and backend.get("reachySpeaker", {}).get("alsaDevicePresent")),
        "volume": None,
        "isReachySpeaker": bool(backend.get("reachySpeaker", {}).get("alsaDevicePresent")),
        "outputPcm": BLUEALSA_OUTPUT_PCM,
    }
    playback_errors = playback.get("errors", []) if playback else []
    errors = [*backend.get("errors", []), *playback_errors]
    if not route["available"]:
        errors.append(status_error("bluealsa_playback_service_inactive", "BlueALSA playback service is not active", "warn"))
    if active_stream and not audible_path_ready:
        errors.append(status_error("audio_stream_not_audible", "Bluetooth A2DP stream is active but no audible Reachy speaker path is ready", "warn"))
    return {
        "backend": backend,
        "routes": [route],
        "defaultRouteId": BLUEALSA_REACHY_ROUTE_ID,
        "reachySpeakerRouteId": BLUEALSA_REACHY_ROUTE_ID if route["isReachySpeaker"] else None,
        "playback": playback,
        "mixer": mixer,
        "activeStream": active_stream,
        "audiblePathReady": audible_path_ready,
        "errors": errors,
        "repairActions": backend.get("repairActions", []),
        "timestamp": timestamp_ms(),
    }


async def audio_diagnostics(
    *,
    mixer: Any,
    backend: dict[str, Any],
    connected_devices: list[dict[str, Any]],
    playback_status: PlaybackStatusProvider,
    timestamp_ms: Callable[[], int],
) -> dict[str, Any]:
    playback = await playback_status() if backend.get("tools", {}).get("bluealsa") else None
    mixer_status = await mixer.status()
    active_stream = first_active_audio_stream(playback)
    audible_ready = audio_path_ready(backend, playback, mixer_status)
    speaker = backend.get("reachySpeaker", {})
    errors = [
        *backend.get("errors", []),
        *(playback.get("errors", []) if playback else []),
        *mixer_status.get("errors", []),
    ]
    if active_stream and not audible_ready:
        errors.append(status_error("audio_stream_not_audible", "Bluetooth audio is streaming, but the Reachy speaker path is not ready", "warn"))
    if not active_stream and connected_devices:
        errors.append(status_error("bluetooth_connected_no_audio_stream", "Bluetooth device is connected, but no active A2DP stream is visible yet", "info"))
    return {
        "ok": bool(audible_ready),
        "backend": backend,
        "playback": playback,
        "mixer": mixer_status,
        "connectedDevices": connected_devices,
        "activeStream": active_stream,
        "audiblePathReady": audible_ready,
        "reachySpeaker": speaker,
        "alsa": detect_alsa_summary(),
        "errors": errors,
        "repairActions": backend.get("repairActions", []),
        "timestamp": timestamp_ms(),
    }


async def set_default_audio_route(
    *,
    runner: ControlledCommandRunner,
    route_id: str,
    routes: dict[str, Any],
    timestamp_ms: Callable[[], int],
) -> dict[str, Any]:
    route = resolve_audio_route(route_id, routes.get("routes", []))
    if not route:
        return {
            "ok": False,
            "routeId": route_id,
            "message": "audio route not found",
            "routes": routes.get("routes", []),
            "timestamp": timestamp_ms(),
        }
    if route.get("kind") == "bluealsa-aplay":
        return {
            "ok": True,
            "routeId": route["id"],
            "route": route,
            "message": "BlueALSA playback route is selected by bluealsa-aplay service configuration",
            "timestamp": timestamp_ms(),
        }
    result = await runner.run(["wpctl", "set-default", str(route["id"])], timeout=5)
    return {
        "ok": result.ok,
        "routeId": route["id"],
        "route": route,
        "command": result.as_dict(),
        "message": "ok" if result.ok else result.stderr or result.stdout or "failed to set default audio route",
        "timestamp": timestamp_ms(),
    }
