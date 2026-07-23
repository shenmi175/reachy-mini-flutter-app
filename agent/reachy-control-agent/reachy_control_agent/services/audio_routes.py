from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from typing import Any

from .audio import (
    BLUEALSA_OUTPUT_PCM,
    BLUEALSA_REACHY_ROUTE_ID,
    audio_path_ready,
    detect_alsa_summary,
    detect_reachy_output_users,
    first_active_audio_stream,
    status_error,
)
from .controlled_commands import ControlledCommandRunner
from .official_capabilities import official_daemon_audio_mixer_gap
from .system_metrics_process import top_processes

PlaybackStatusProvider = Callable[[], Awaitable[dict[str, Any]]]

AUDIO_STUTTER_GAP_RISK_MS = 120


async def audio_routes(
    *,
    runner: ControlledCommandRunner,
    mixer: Any,
    backend: dict[str, Any],
    playback_status: PlaybackStatusProvider,
    timestamp_ms: Callable[[], int],
) -> dict[str, Any]:
    playback_task = asyncio.create_task(playback_status()) if backend.get("tools", {}).get("bluealsa") else None
    mixer_task = asyncio.create_task(mixer.status())
    playback = await playback_task if playback_task is not None else None
    mixer_status = await mixer_task
    active_stream = first_active_audio_stream(playback)
    output_users = detect_reachy_output_users()
    audible_path_ready = audio_path_ready(backend, playback, mixer_status, output_users)
    if backend.get("mode") == "bluealsa":
        return bluealsa_route_payload(
            backend=backend,
            playback=playback,
            mixer=mixer_status,
            active_stream=active_stream,
            audible_path_ready=audible_path_ready,
            output_users=output_users,
            timestamp_ms=timestamp_ms,
        )
    return {
        "ok": False,
        "backend": backend,
        "routes": [],
        "defaultRouteId": None,
        "reachySpeakerRouteId": None,
        "playback": playback,
        "mixer": mixer_status,
        "activeStream": active_stream,
        "outputUsers": output_users,
        "outputBusy": _output_busy(output_users),
        "audiblePathReady": audible_path_ready,
        "errors": [
            status_error("unsupported_audio_backend", "Audio routing to the Reachy speaker is not available through the official daemon"),
            *_output_busy_errors(output_users),
            *backend.get("errors", []),
        ],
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
    output_users: list[dict[str, Any]],
    timestamp_ms: Callable[[], int],
) -> dict[str, Any]:
    route = {
        "id": BLUEALSA_REACHY_ROUTE_ID,
        "name": "Bluetooth A2DP diagnostics",
        "kind": "diagnostic-only",
        "default": False,
        "available": False,
        "volume": None,
        "isReachySpeaker": bool(backend.get("reachySpeaker", {}).get("alsaDevicePresent")),
        "outputPcm": BLUEALSA_OUTPUT_PCM,
    }
    playback_errors = playback.get("errors", []) if playback else []
    errors = [*backend.get("errors", []), *playback_errors]
    errors.append(
        status_error(
            "unsupported_official_daemon_capability",
            "The official Reachy Mini daemon does not expose a Bluetooth A2DP-to-speaker route.",
            "warn",
        )
    )
    errors.extend(_output_busy_errors(output_users))
    route_ok = not active_stream
    if active_stream and not audible_path_ready:
        errors.append(status_error("audio_stream_not_audible", "Bluetooth A2DP stream is active, but no official daemon speaker route is available"))
    mixer_payload = dict(mixer)
    mixer_payload.setdefault("limitation", official_daemon_audio_mixer_gap())
    return {
        "ok": route_ok,
        "backend": backend,
        "routes": [route],
        "defaultRouteId": None,
        "reachySpeakerRouteId": None,
        "playback": playback,
        "mixer": mixer_payload,
        "activeStream": active_stream,
        "outputUsers": output_users,
        "outputBusy": _output_busy(output_users),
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
    playback_task = asyncio.create_task(playback_status()) if backend.get("tools", {}).get("bluealsa") else None
    mixer_task = asyncio.create_task(mixer.status())
    playback = await playback_task if playback_task is not None else None
    mixer_status = await mixer_task
    active_stream = first_active_audio_stream(playback)
    output_users = detect_reachy_output_users()
    audible_ready = audio_path_ready(backend, playback, mixer_status, output_users)
    speaker = backend.get("reachySpeaker", {})
    errors = [
        *backend.get("errors", []),
        *(playback.get("errors", []) if playback else []),
        *mixer_status.get("errors", []),
        *_output_busy_errors(output_users),
    ]
    if active_stream and not audible_ready:
        errors.append(status_error("audio_stream_not_audible", "Bluetooth audio is streaming, but the Reachy speaker path is not ready"))
    if not active_stream and connected_devices:
        errors.append(status_error("bluetooth_connected_no_audio_stream", "Bluetooth device is connected, but no active A2DP stream is visible yet", "info"))
    audio_load_risk = _audio_load_risk(mixer_status)
    if audio_load_risk.get("hard"):
        errors.append(
            status_error(
                "audio_load_risk",
                str(audio_load_risk.get("message") or "Bluetooth audio is at risk of stutter under current daemon load"),
            )
        )
    return {
        "ok": bool(audible_ready) and not bool(audio_load_risk.get("hard")),
        "backend": backend,
        "playback": playback,
        "mixer": mixer_status,
        "connectedDevices": connected_devices,
        "activeStream": active_stream,
        "outputUsers": output_users,
        "outputBusy": _output_busy(output_users),
        "audiblePathReady": audible_ready,
        "reachySpeaker": speaker,
        "alsa": detect_alsa_summary(),
        "audioLoadRisk": audio_load_risk,
        "errors": errors,
        "repairActions": backend.get("repairActions", []),
        "timestamp": timestamp_ms(),
    }


def _output_busy(output_users: list[dict[str, Any]]) -> bool:
    return any(
        str(user.get("ownerKind") or "") not in {"daemon-media", "bluetooth-player"}
        for user in output_users
    )


def _output_busy_errors(output_users: list[dict[str, Any]]) -> list[dict[str, Any]]:
    blocking = [
        user
        for user in output_users
        if str(user.get("ownerKind") or "") not in {"daemon-media", "bluetooth-player"}
    ]
    if not blocking:
        return []
    holders = ", ".join(
        f"{user.get('ownerKind') or 'unknown'} pid={user.get('pid')}" for user in blocking[:4]
    )
    return [
        status_error(
            "reachy_speaker_output_busy",
            (
                "Reachy speaker ALSA output is already held by "
                f"{holders}. Keep all Bluetooth, WebRTC, and sound playback routed through daemon GstMediaServer."
            ),
            "warn",
        )
    ]


def _audio_load_risk(mixer: dict[str, Any]) -> dict[str, Any]:
    bluetooth = _record(mixer.get("bluetooth"))
    webrtc_sources = [source for source in mixer.get("webrtc", []) if isinstance(source, dict)]
    daemon_process = _daemon_process()
    daemon_cpu = float(daemon_process.get("cpu_percent") or 0) if daemon_process else 0.0
    bluetooth_last_gap_ms = _bluetooth_or_mixer_int(bluetooth, mixer, "lastBufferGapMs")
    bluetooth_gap_count = _bluetooth_or_mixer_int(bluetooth, mixer, "bufferGapCount")
    bluetooth_max_gap_ms = _bluetooth_or_mixer_int(bluetooth, mixer, "maxBufferGapMs")
    bluetooth_event_counts = _record(bluetooth.get("eventCounts") if bluetooth else None) or {}
    mixer_event_counts = _record(mixer.get("eventCounts")) or {}
    risk_event_counts = bluetooth_event_counts or mixer_event_counts
    queue_underrun_count = max(
        _bluetooth_or_mixer_int(bluetooth, mixer, "queueUnderrunCount"),
        _int_value(risk_event_counts, "queue_underrun"),
    )
    queue_overrun_count = max(
        _bluetooth_or_mixer_int(bluetooth, mixer, "queueOverrunCount"),
        _int_value(risk_event_counts, "queue_overrun"),
    )
    xrun_count = (
        queue_overrun_count
        + _int_value(risk_event_counts, "gstreamer_qos")
        + _int_value(risk_event_counts, "gstreamer_warning")
        + _int_value(risk_event_counts, "gstreamer_error")
    )
    daemon_stutter_risk = bool(
        (bluetooth and bluetooth.get("stutterRisk") is True)
        or mixer.get("stutterRisk") is True
    )
    daemon_stutter_level = str(
        (bluetooth or {}).get("stutterLevel")
        or mixer.get("stutterLevel")
        or "none"
    )
    daemon_stutter_reasons = [
        str(reason)
        for reason in [
            *((bluetooth or {}).get("stutterReasons") or []),
            *(mixer.get("stutterReasons") or []),
        ]
        if str(reason)
    ]
    bluetooth_active = bool(bluetooth and (bluetooth.get("active") is True or bluetooth.get("running") is True))
    webrtc_active = any(source.get("active") is True or source.get("running") is True for source in webrtc_sources)
    high_cpu = daemon_cpu >= 100.0 or (bluetooth_active and webrtc_active and daemon_cpu >= 75.0)
    current_gap_risk = (
        bluetooth_gap_count > 0
        or bluetooth_last_gap_ms >= AUDIO_STUTTER_GAP_RISK_MS
        or xrun_count > 0
        or daemon_stutter_risk
    )
    hard = bool(bluetooth_active and (high_cpu or current_gap_risk))
    reasons: list[str] = []
    if high_cpu:
        reasons.append(f"daemon cpu {daemon_cpu:.1f}%")
    if webrtc_active:
        reasons.append("WebRTC audio source active")
    for reason in daemon_stutter_reasons:
        if reason not in reasons:
            reasons.append(reason)
    if bluetooth_gap_count:
        reasons.append(f"bluetooth buffer gaps {bluetooth_gap_count}")
    if bluetooth_last_gap_ms:
        reasons.append(f"last bluetooth gap {bluetooth_last_gap_ms}ms")
    if bluetooth_max_gap_ms:
        reasons.append(f"max bluetooth gap {bluetooth_max_gap_ms}ms")
    if xrun_count:
        reasons.append(f"queue/qos events {xrun_count}")
    if queue_underrun_count:
        reasons.append(f"queue underruns observed {queue_underrun_count}")
    message = "; ".join(reasons) if reasons else "no current audio load risk"
    return {
        "hard": hard,
        "message": message,
        "daemonCpuPercent": daemon_cpu,
        "daemonProcess": daemon_process,
        "webrtcActive": webrtc_active,
        "bluetoothActive": bluetooth_active,
        "bluetoothBufferGapCount": bluetooth_gap_count,
        "bluetoothLastGapMs": bluetooth_last_gap_ms,
        "bluetoothMaxGapMs": bluetooth_max_gap_ms,
        "bluetoothXrunCount": xrun_count,
        "bluetoothQueueUnderrunCount": queue_underrun_count,
        "bluetoothQueueOverrunCount": queue_overrun_count,
        "bluetoothStutterRisk": bool(daemon_stutter_risk or current_gap_risk),
        "bluetoothStutterLevel": daemon_stutter_level,
        "bluetoothStutterReasons": daemon_stutter_reasons,
        "bluetoothEventCounts": bluetooth_event_counts,
    }


def _daemon_process() -> dict[str, Any] | None:
    try:
        processes = top_processes(120)
    except Exception:  # noqa: BLE001
        return None
    for process in processes:
        cmdline = " ".join(str(part) for part in process.get("cmdline") or [])
        name = str(process.get("name") or "")
        haystack = f"{name} {cmdline}".lower()
        if "reachy_mini.daemon" in haystack or "gstmediaserver" in haystack:
            return process
    return None


def _record(value: Any) -> dict[str, Any] | None:
    return value if isinstance(value, dict) else None


def _int_value(record: dict[str, Any] | None, key: str) -> int:
    if not isinstance(record, dict):
        return 0
    try:
        return int(record.get(key) or 0)
    except (TypeError, ValueError):
        return 0


def _bluetooth_or_mixer_int(
    bluetooth: dict[str, Any] | None,
    mixer: dict[str, Any],
    key: str,
) -> int:
    if isinstance(bluetooth, dict) and key in bluetooth:
        return _int_value(bluetooth, key)
    return _int_value(mixer, key)


async def set_default_audio_route(
    *,
    runner: ControlledCommandRunner,
    route_id: str,
    routes: dict[str, Any],
    timestamp_ms: Callable[[], int],
) -> dict[str, Any]:
    route = next((candidate for candidate in routes.get("routes", []) if candidate.get("id") == route_id), None)
    if not route:
        return {
            "ok": False,
            "routeId": route_id,
            "message": "audio route not found",
            "routes": routes.get("routes", []),
            "timestamp": timestamp_ms(),
        }
    return {
        "ok": False,
        "routeId": route["id"],
        "route": route,
        "error": "unsupported_route",
        "message": "The official daemon does not expose a settable Bluetooth speaker route",
        "timestamp": timestamp_ms(),
    }
