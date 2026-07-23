from __future__ import annotations

import time
from typing import Any

from .snapshot_model import SnapshotCollectedData, SnapshotDependencies


def merge_bluetooth_devices(bluetooth: Any, bluetooth_devices_payload: Any) -> Any:
    if isinstance(bluetooth, dict) and bluetooth.get("ok") is False and bluetooth.get("error"):
        return bluetooth
    if isinstance(bluetooth, dict) and isinstance(bluetooth_devices_payload, dict):
        bluetooth["devices"] = bluetooth_devices_payload.get("devices", [])
    return bluetooth


def daemon_diagnostics(data: SnapshotCollectedData, deps: SnapshotDependencies) -> dict[str, Any]:
    return {
        "motors": deps.diagnostic_payload(data.daemon_motors_ok, data.daemon_motors),
        "app_lock": deps.diagnostic_payload(data.daemon_app_lock_ok, data.daemon_app_lock),
        "output_volume": deps.diagnostic_payload(data.daemon_output_volume_ok, data.daemon_output_volume),
        "microphone_volume": deps.diagnostic_payload(data.daemon_microphone_volume_ok, data.daemon_microphone_volume),
    }


def _format_error(value: BaseException) -> str:
    return str(value) or value.__class__.__name__


def diagnostics_payload(
    data: SnapshotCollectedData,
    deps: SnapshotDependencies,
    collector_diagnostics: dict[str, dict[str, Any]] | None = None,
) -> dict[str, Any]:
    return {
        "daemon": daemon_diagnostics(data, deps),
        "collectors": collector_diagnostics or data.collector_diagnostics,
    }


def compose_snapshot_payload(data: SnapshotCollectedData, deps: SnapshotDependencies) -> dict[str, Any]:
    robot = deps.normalize_robot(data.daemon_status_payload if data.daemon_ok else {}, data.daemon_state)
    bluetooth = merge_bluetooth_devices(data.bluetooth, data.bluetooth_devices_payload)
    collector_diagnostics = dict(data.collector_diagnostics)
    return {
        "timestamp": int(time.time() * 1000),
        "agent": data.agent,
        "robot": robot,
        "media": data.media,
        "moves": data.moves,
        "look": data.look,
        "apps": data.apps,
        "bluetooth": bluetooth,
        "audio": data.audio,
        "audioMixer": data.audio_mixer,
        "diagnostics": diagnostics_payload(data, deps, collector_diagnostics),
    }
