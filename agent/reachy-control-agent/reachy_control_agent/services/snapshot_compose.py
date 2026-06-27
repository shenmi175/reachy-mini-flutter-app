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


def testbench_diagnostics(data: SnapshotCollectedData, deps: SnapshotDependencies) -> dict[str, Any]:
    return {
        "reachable": data.testbench_ok,
        "payload": data.testbench,
        "daemon_status": deps.diagnostic_payload(data.testbench_daemon_ok, data.testbench_daemon),
        "status": deps.diagnostic_payload(data.testbench_status_ok, data.testbench_status_payload),
        "robot_info": deps.diagnostic_payload(data.testbench_robot_info_ok, data.testbench_robot_info),
        "camera_list": deps.diagnostic_payload(data.testbench_camera_list_ok, data.testbench_camera_list_payload),
        "audio_list": deps.diagnostic_payload(data.testbench_audio_list_ok, data.testbench_audio_list_payload),
        "rotation_result": deps.diagnostic_payload(data.testbench_rotation_ok, data.testbench_rotation),
        "motor_serial": deps.diagnostic_payload(data.testbench_motor_serial_ok, data.testbench_motor_serial),
        "motor_presets": deps.diagnostic_payload(data.testbench_motor_presets_ok, data.testbench_motor_presets),
    }


def _format_error(value: BaseException) -> str:
    return str(value) or value.__class__.__name__


def _safe_sync_collect(name: str, collector: Any) -> tuple[Any, dict[str, Any] | None]:
    started_at = time.monotonic()
    try:
        return collector(), None
    except Exception as exc:  # noqa: BLE001
        return (
            {"ok": False, "error": _format_error(exc), "source": name},
            {
                "ok": False,
                "source": name,
                "latencyMs": int((time.monotonic() - started_at) * 1000),
                "optional": True,
                "error": _format_error(exc),
            },
        )


def diagnostics_payload(
    data: SnapshotCollectedData,
    deps: SnapshotDependencies,
    collector_diagnostics: dict[str, dict[str, Any]] | None = None,
) -> dict[str, Any]:
    return {
        "daemon": daemon_diagnostics(data, deps),
        "testbench": testbench_diagnostics(data, deps),
        "continuous_move": deps.diagnostic_payload(data.continuous_ok, data.continuous),
        "motors": deps.diagnostic_payload(data.motors_ok, data.motors),
        "collectors": collector_diagnostics or data.collector_diagnostics,
    }


def compose_snapshot_payload(data: SnapshotCollectedData, deps: SnapshotDependencies) -> dict[str, Any]:
    robot = deps.normalize_robot(data.daemon_status_payload if data.daemon_ok else {}, data.daemon_state)
    bluetooth = merge_bluetooth_devices(data.bluetooth, data.bluetooth_devices_payload)
    system, system_diagnostic = _safe_sync_collect("system", deps.system_metrics)
    processes, processes_diagnostic = _safe_sync_collect("processes", deps.top_processes)
    collector_diagnostics = dict(data.collector_diagnostics)
    if system_diagnostic:
        collector_diagnostics["system"] = system_diagnostic
    if processes_diagnostic:
        collector_diagnostics["processes"] = processes_diagnostic
    return {
        "timestamp": int(time.time() * 1000),
        "agent": data.agent,
        "robot": robot,
        "system": system,
        "processes": {"processes": processes} if isinstance(processes, list) else processes,
        "media": data.media,
        "camera": data.camera,
        "moves": data.moves,
        "look": data.look,
        "apps": data.apps,
        "bluetooth": bluetooth,
        "audio": data.audio,
        "diagnostics": diagnostics_payload(data, deps, collector_diagnostics),
    }
