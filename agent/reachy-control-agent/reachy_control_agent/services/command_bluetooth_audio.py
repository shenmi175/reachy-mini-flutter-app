from __future__ import annotations

from typing import Any

import httpx

from ..clients.daemon import (
    acquire_media,
    clear_incoming_audio,
    media_status,
    output_volume,
    set_microphone_volume,
    set_output_volume,
)
from .command_helpers import duration_seconds, reject_deep_standby, service_payload_ok, service_result, string_param
from .command_model import CommandDependencies, CommandResult
from .official_capabilities import official_daemon_audio_mixer_gap, official_daemon_gap


def _volume_param(params: dict[str, Any]) -> tuple[int | None, dict[str, Any] | None]:
    value = params.get("volume")
    try:
        volume = int(value)
    except (TypeError, ValueError):
        return None, {"error": "volume must be an integer between 0 and 100", "statusCode": 422}
    return max(0, min(100, volume)), None


async def dispatch_bluetooth_audio_command(
    client: httpx.AsyncClient,
    command_id: str,
    params: dict[str, Any],
    deps: CommandDependencies,
) -> CommandResult | None:
    if command_id == "media.clear_incoming_audio":
        return await clear_incoming_audio(client, deps.daemon_url, deps.post_json)
    if command_id == "media.audio_mixer.clear":
        ok, payload = await clear_incoming_audio(client, deps.daemon_url, deps.post_json)
        return ok and service_payload_ok(payload), {
            "ok": ok and service_payload_ok(payload),
            "message": "Official daemon has no audio mixer clear API; cleared queued incoming WebRTC audio only.",
            "clearIncomingAudio": payload,
            "limitation": official_daemon_audio_mixer_gap(),
        }
    if command_id == "media.webrtc_ptt.start":
        blocked = await reject_deep_standby(deps, "WebRTC voice is disabled during deep standby")
        if blocked:
            return blocked
        return True, {
            "ok": True,
            "degraded": True,
            "message": "PTT is controlled by the Flutter WebRTC audio track; the official daemon has no PTT gate API.",
            "limitation": official_daemon_gap(
                "media.webrtc_ptt",
                "The official Reachy Mini daemon does not expose a PTT mixer gate.",
                alternatives=(
                    "Toggle the already-negotiated local WebRTC audio track in Flutter.",
                    "Call /api/media/clear_incoming_audio on PTT release or session stop.",
                ),
            ),
        }
    if command_id == "media.webrtc_ptt.stop":
        ok, payload = await clear_incoming_audio(client, deps.daemon_url, deps.post_json)
        return ok and service_payload_ok(payload), {
            "ok": ok and service_payload_ok(payload),
            "message": "PTT stopped locally; queued incoming WebRTC audio was cleared through the official daemon.",
            "clearIncomingAudio": payload,
            "limitation": official_daemon_gap(
                "media.webrtc_ptt",
                "The official Reachy Mini daemon does not expose a PTT gate API.",
                alternatives=("Flutter local track mute/unmute is the supported control path.",),
            ),
        }
    if command_id == "media.camera_runtime.status":
        if deps.camera_runtime_status is not None:
            payload = await deps.camera_runtime_status()
            return bool(payload.get("ok", True)), payload
        return await media_status(client, deps.daemon_url, deps.get_json)
    if command_id == "media.camera_runtime.start":
        blocked = await reject_deep_standby(deps, "Camera runtime is disabled during deep standby")
        if blocked:
            return blocked
        if deps.start_camera_runtime is not None:
            try:
                payload = await deps.start_camera_runtime(deps.daemon_url)
            except Exception as exc:  # noqa: BLE001
                return False, {
                    "ok": False,
                    "code": "media_camera_runtime_start_failed",
                    "message": str(exc) or exc.__class__.__name__,
                }
            return bool(payload.get("ok", True)) and bool(payload.get("frameFresh", payload.get("metricsComplete", True))), payload
        status_ok, status_payload = await media_status(client, deps.daemon_url, deps.get_json)
        if status_ok and isinstance(status_payload, dict) and status_payload.get("released") is True:
            ok, payload = await acquire_media(client, deps.daemon_url, deps.post_json)
            return ok and service_payload_ok(payload), {
                "ok": ok and service_payload_ok(payload),
                "mediaStatus": status_payload,
                "acquireMedia": payload,
                "message": "Official daemon media was re-acquired for WebRTC streaming.",
            }
        return status_ok, status_payload
    if command_id == "media.camera_runtime.stop":
        if deps.stop_camera_runtime is not None:
            payload = await deps.stop_camera_runtime()
            return bool(payload.get("ok", True)), {
                **payload,
                "message": "Agent official local camera worker camera runtime stopped.",
            }
        status_ok, status_payload = await media_status(client, deps.daemon_url, deps.get_json)
        return status_ok, {
            "ok": status_ok,
            "mediaStatus": status_payload,
            "message": "Official daemon has no per-client camera runtime stop; Flutter closes the WebRTC session.",
        }
    if command_id == "media.bluetooth_audio.status":
        if deps.bluetooth_audio_status is None:
            return False, official_daemon_gap(
                "media.bluetooth_audio.status",
                "Agent WebRTC Bluetooth audio bridge status is not wired in this runtime.",
                alternatives=("Deploy the current Control Agent runtime with the official WebRTC media worker.",),
            )
        payload = await deps.bluetooth_audio_status()
        return bool(payload.get("ok", True)), payload
    if command_id == "media.bluetooth_audio.stop":
        if deps.stop_bluetooth_audio is None:
            return False, official_daemon_gap(
                "media.bluetooth_audio.stop",
                "Agent WebRTC Bluetooth audio bridge stop is not wired in this runtime.",
                alternatives=("Deploy the current Control Agent runtime with the official WebRTC media worker.",),
            )
        payload = await deps.stop_bluetooth_audio()
        return bool(payload.get("ok", True)), payload
    if command_id == "media.bluetooth_audio.start":
        blocked = await reject_deep_standby(deps, "Bluetooth audio is disabled during deep standby")
        if blocked:
            return blocked
        address = string_param(params, "address", "mac", "macAddress")
        if deps.start_bluetooth_audio is None:
            return False, official_daemon_gap(
                "media.bluetooth_audio.start",
                "Agent WebRTC Bluetooth audio bridge start is not wired in this runtime.",
                alternatives=("Deploy the current Control Agent runtime with the official WebRTC media worker.",),
                detail={"address": address or None},
            )
        payload = await deps.start_bluetooth_audio(address, deps.daemon_url)
        return bool(payload.get("ok")), payload
    if command_id == "audio.read_output_volume":
        return await output_volume(client, deps.daemon_url, deps.get_json)
    if command_id in {"audio.set_output_volume", "audio.set_microphone_volume"}:
        blocked = await reject_deep_standby(deps, "Audio volume changes are disabled during deep standby")
        if blocked:
            return blocked
        volume, error = _volume_param(params)
        if error is not None or volume is None:
            return False, error
        if command_id == "audio.set_output_volume":
            ok, payload = await set_output_volume(client, deps.daemon_url, volume, deps.post_json)
        else:
            ok, payload = await set_microphone_volume(client, deps.daemon_url, volume, deps.post_json)
        return ok and service_payload_ok(payload), payload
    if command_id == "bluetooth.pairing_start":
        blocked = await reject_deep_standby(deps, "Bluetooth pairing is disabled during deep standby")
        if blocked:
            return blocked
        duration, error = duration_seconds(params)
        if error is not None:
            return False, error
        return service_result(await deps.start_bluetooth_pairing(duration or 120))
    if command_id == "bluetooth.pairing_stop":
        return service_result(await deps.stop_bluetooth_pairing())
    if command_id in {
        "bluetooth.device_trust",
        "bluetooth.device_connect",
        "bluetooth.device_disconnect",
        "bluetooth.device_forget",
    }:
        action = command_id.removeprefix("bluetooth.device_")
        address = string_param(params, "address", "mac", "macAddress")
        if not address:
            return False, {"error": "missing bluetooth device address", "statusCode": 422}
        if action != "disconnect":
            messages = {
                "trust": "Bluetooth trust is disabled during deep standby",
                "connect": "Bluetooth connect is disabled during deep standby",
                "forget": "Bluetooth forget is disabled during deep standby",
            }
            blocked = await reject_deep_standby(deps, messages[action])
            if blocked:
                return blocked
        return service_result(await deps.bluetooth_device_action(action, address))
    if command_id == "audio.route_default":
        blocked = await reject_deep_standby(deps, "Audio route changes are disabled during deep standby")
        if blocked:
            return blocked
        route_id = string_param(params, "routeId", "route_id", "id")
        if not route_id:
            return False, {"error": "missing audio route id", "statusCode": 422}
        if len(route_id) > 96:
            return False, {"error": "audio route id is too long", "statusCode": 422}
        return service_result(await deps.set_default_audio_route(route_id))
    return None
