from __future__ import annotations

from collections.abc import Callable
from typing import Any

from .audio import build_repair_actions, detect_reachy_speaker_files, status_error
from .controlled_commands import ControlledCommandRunner


async def detect_audio_backend(
    runner: ControlledCommandRunner,
    *,
    detect_reachy_speaker_files_fn: Callable[[], dict[str, Any]] = detect_reachy_speaker_files,
) -> dict[str, Any]:
    tools = {
        "bluetoothctl": runner.exists("bluetoothctl"),
        "bluealsa": runner.exists("bluealsa") or runner.exists("bluealsa-cli"),
        "bluealsaCli": runner.exists("bluealsa-cli"),
        "systemctl": runner.exists("systemctl"),
    }
    speaker = detect_reachy_speaker_files_fn()
    mode = "none"
    errors: list[dict[str, Any]] = []
    if tools["bluealsa"]:
        mode = "bluealsa"
    else:
        errors.append(status_error("audio_backend_missing", "BlueALSA is unavailable; Bluetooth audio can only be inspected, not routed to the official daemon speaker path"))

    if not tools["bluetoothctl"]:
        errors.append(status_error("bluetoothctl_missing", "bluetoothctl is not installed or not on PATH"))
    if tools["bluealsa"] and not tools["systemctl"]:
        errors.append(status_error("systemctl_missing", "systemctl is required to supervise BlueALSA discovery services"))
    if not tools["bluealsa"]:
        errors.append(status_error("bluealsa_missing", "BlueALSA is not installed; install bluez-alsa-utils only if Bluetooth diagnostics are needed", "warn"))
    if tools["bluealsa"] and not tools["bluealsaCli"]:
        errors.append(status_error("bluealsa_cli_missing", "bluealsa-cli is missing; active Bluetooth audio streams cannot be inspected", "warn"))
    if not speaker.get("alsaDevicePresent"):
        errors.append(status_error("reachy_alsa_sink_missing", "Reachy ALSA sink reachymini_audio_sink was not found", "warn"))

    return {
        "mode": mode,
        "strategy": "agent-diagnostics-official-daemon",
        "tools": tools,
        "reachySpeaker": speaker,
        "errors": errors,
        "repairActions": build_repair_actions(tools, speaker),
    }
