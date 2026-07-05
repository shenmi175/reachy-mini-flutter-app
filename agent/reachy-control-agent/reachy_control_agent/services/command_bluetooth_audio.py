from __future__ import annotations

from typing import Any

import httpx

from ..clients.daemon import (
    audio_mixer_status,
    clear_audio_mixer,
    clear_incoming_audio,
    media_runtime_status,
    output_volume,
    set_microphone_volume,
    set_media_runtime,
    set_output_volume,
    start_bluetooth_audio,
    start_webrtc_ptt,
    stop_bluetooth_audio,
    stop_webrtc_ptt,
)
from .command_helpers import duration_seconds, reject_deep_standby, service_payload_ok, service_result, string_param
from .command_model import CommandDependencies, CommandResult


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
        ok, payload = await clear_audio_mixer(client, deps.daemon_url, deps.post_json)
        return ok and service_payload_ok(payload), payload
    if command_id == "media.webrtc_ptt.start":
        blocked = await reject_deep_standby(deps, "WebRTC voice is disabled during deep standby")
        if blocked:
            return blocked
        ok, payload = await start_webrtc_ptt(client, deps.daemon_url, deps.post_json)
        return ok and service_payload_ok(payload), payload
    if command_id == "media.webrtc_ptt.stop":
        ok, payload = await stop_webrtc_ptt(client, deps.daemon_url, deps.post_json)
        return ok and service_payload_ok(payload), payload
    if command_id == "media.camera_runtime.status":
        return await media_runtime_status(client, deps.daemon_url, deps.get_json)
    if command_id == "media.camera_runtime.start":
        blocked = await reject_deep_standby(deps, "Camera runtime is disabled during deep standby")
        if blocked:
            return blocked
        ok, payload = await set_media_runtime(
            client,
            deps.daemon_url,
            {"camera": True, "reason": "agent_command"},
            deps.post_json,
        )
        return ok and service_payload_ok(payload), payload
    if command_id == "media.camera_runtime.stop":
        ok, payload = await set_media_runtime(
            client,
            deps.daemon_url,
            {"camera": False, "reason": "agent_command"},
            deps.post_json,
        )
        return ok and service_payload_ok(payload), payload
    if command_id == "media.bluetooth_audio.status":
        return await audio_mixer_status(client, deps.daemon_url, deps.get_json)
    if command_id == "media.bluetooth_audio.stop":
        ok, payload = await stop_bluetooth_audio(client, deps.daemon_url, deps.post_json)
        return ok and service_payload_ok(payload), payload
    if command_id == "media.bluetooth_audio.start":
        blocked = await reject_deep_standby(deps, "Bluetooth audio is disabled during deep standby")
        if blocked:
            return blocked
        address = string_param(params, "address", "mac", "macAddress")
        ok, payload = await start_bluetooth_audio(client, deps.daemon_url, address, deps.post_json)
        return _bluetooth_audio_start_ok(ok, payload)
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
    if command_id == "audio.repair_restart_user_audio":
        blocked = await reject_deep_standby(deps, "Audio repair is disabled during deep standby")
        if blocked:
            return blocked
        return service_result(await deps.restart_user_audio())
    return None


def _bluetooth_audio_start_ok(http_ok: bool, payload: Any) -> CommandResult:
    if not http_ok:
        return False, payload
    if not service_payload_ok(payload):
        return False, payload
    audio_mixer = _audio_mixer_from_payload(payload)
    bluetooth = _bluetooth_source_from_mixer(audio_mixer)
    bluetooth_running = _bool(bluetooth, "running")
    bluetooth_active = _bool(bluetooth, "active")
    waiting_for_audio = (
        _bool(bluetooth, "waitingForAudio")
        or _bool(audio_mixer, "bluetoothWaitingForAudio")
        or _bool(payload if isinstance(payload, dict) else None, "waitingForAudio")
    )
    waiting_for_device = (
        _bool(bluetooth, "waitingForDevice")
        or _bool(audio_mixer, "bluetoothWaitingForDevice")
        or _bool(audio_mixer, "bluetoothReconnectPending")
    )
    recovering = (
        _bool(bluetooth, "recovering")
        or _bool(audio_mixer, "bluetoothRecovering")
        or _bool(audio_mixer, "bluetoothReconnectPending")
    )
    warming_up = (
        _bool(bluetooth, "warmupMuted")
        or _bool(audio_mixer, "bluetoothWarmingUp")
    )
    if recovering or warming_up:
        return True, payload
    if not bluetooth_active:
        if (bluetooth_running and waiting_for_audio) or waiting_for_device:
            return True, payload
        return False, _start_failure_payload(
            payload,
            "bluetooth_audio_source_inactive",
            "Daemon Bluetooth audio source did not become active",
        )
    if _explicit_false(payload, "audiblePathReady") or _explicit_false(
        audio_mixer,
        "audiblePathReady",
    ):
        return False, _start_failure_payload(
            payload,
            "bluetooth_audio_not_audible",
            "Bluetooth audio source is active but the Reachy speaker path is not audible",
        )
    return True, payload


def _start_failure_payload(payload: Any, code: str, message: str) -> dict[str, Any]:
    result = dict(payload) if isinstance(payload, dict) else {"payload": payload}
    audio_mixer = _audio_mixer_from_payload(result)
    last_error = _string(audio_mixer, "lastError") or _string(result, "lastError")
    result["ok"] = False
    result["error"] = code
    result["message"] = last_error or _string(result, "message") or message
    result["statusCode"] = result.get("statusCode") or 502
    return result


def _audio_mixer_from_payload(payload: Any) -> dict[str, Any] | None:
    if not isinstance(payload, dict):
        return None
    mixer = payload.get("audioMixer") or payload.get("mixer")
    return mixer if isinstance(mixer, dict) else None


def _bluetooth_source_from_mixer(mixer: dict[str, Any] | None) -> dict[str, Any] | None:
    if not mixer:
        return None
    bluetooth = mixer.get("bluetooth")
    if isinstance(bluetooth, dict):
        return bluetooth
    sources = mixer.get("sources")
    if isinstance(sources, list):
        for source in sources:
            if isinstance(source, dict) and source.get("kind") == "bluetooth":
                return source
    return None


def _bool(record: dict[str, Any] | None, key: str) -> bool:
    if not isinstance(record, dict):
        return False
    return record.get(key) is True


def _explicit_false(record: dict[str, Any] | None, key: str) -> bool:
    if not isinstance(record, dict):
        return False
    return record.get(key) is False


def _string(record: dict[str, Any] | None, key: str) -> str:
    if not isinstance(record, dict):
        return ""
    value = record.get(key)
    return value.strip() if isinstance(value, str) else ""
