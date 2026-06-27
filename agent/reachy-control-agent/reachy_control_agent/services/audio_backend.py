from __future__ import annotations

from collections.abc import Callable
from typing import Any

from .audio import build_repair_actions, detect_reachy_speaker_files, libspa_bluetooth_present, status_error
from .controlled_commands import ControlledCommandRunner


async def detect_audio_backend(
    runner: ControlledCommandRunner,
    *,
    libspa_bluetooth_present_fn: Callable[[], bool] = libspa_bluetooth_present,
    detect_reachy_speaker_files_fn: Callable[[], dict[str, Any]] = detect_reachy_speaker_files,
) -> dict[str, Any]:
    tools = {
        "bluetoothctl": runner.exists("bluetoothctl"),
        "wpctl": runner.exists("wpctl"),
        "pwCli": runner.exists("pw-cli"),
        "pipewirePulse": runner.exists("pipewire-pulse"),
        "wireplumber": runner.exists("wireplumber"),
        "bluealsa": runner.exists("bluealsa") or runner.exists("bluealsa-cli"),
        "bluealsaCli": runner.exists("bluealsa-cli"),
        "bluealsaAplay": runner.exists("bluealsa-aplay"),
        "systemctl": runner.exists("systemctl"),
        "libspaBluetooth": libspa_bluetooth_present_fn(),
    }
    speaker = detect_reachy_speaker_files_fn()
    mode = "none"
    errors: list[dict[str, Any]] = []
    pipewire_ready = tools["wpctl"] and tools["pipewirePulse"] and tools["wireplumber"] and tools["libspaBluetooth"]
    if tools["bluealsa"]:
        mode = "bluealsa"
    elif pipewire_ready:
        mode = "pipewire"
        errors.append(status_error("bluealsa_unavailable", "BlueALSA is not installed; using PipeWire Bluetooth fallback", "warn"))
    else:
        errors.append(status_error("audio_backend_missing", "No supported Bluetooth audio backend detected"))

    if not tools["bluetoothctl"]:
        errors.append(status_error("bluetoothctl_missing", "bluetoothctl is not installed or not on PATH"))
    if tools["bluealsa"] and not tools["systemctl"]:
        errors.append(status_error("systemctl_missing", "systemctl is required to supervise BlueALSA playback services"))
    if not tools["bluealsa"]:
        errors.append(status_error("bluealsa_missing", "BlueALSA is not installed; install bluez-alsa-utils for the preferred Bluetooth speaker path", "warn"))
    if tools["bluealsa"] and not tools["bluealsaCli"]:
        errors.append(status_error("bluealsa_cli_missing", "bluealsa-cli is missing; active Bluetooth audio streams cannot be inspected", "warn"))
    if tools["bluealsa"] and not tools["bluealsaAplay"]:
        errors.append(status_error("bluealsa_aplay_missing", "bluealsa-aplay is missing; Bluetooth audio cannot be routed to the Reachy speaker", "warn"))
    if not tools["wpctl"]:
        errors.append(status_error("wpctl_missing", "wpctl is not installed or not on PATH", "warn"))
    if tools["wpctl"] and not tools["pipewirePulse"]:
        errors.append(status_error("pipewire_pulse_missing", "pipewire-pulse is not installed or not on PATH", "warn"))
    if tools["wpctl"] and not tools["wireplumber"]:
        errors.append(status_error("wireplumber_missing", "WirePlumber is not installed or not on PATH", "warn"))
    if tools["wpctl"] and not tools["pwCli"]:
        errors.append(status_error("pw_cli_missing", "pw-cli is not installed or not on PATH", "warn"))
    if tools["wpctl"] and not tools["libspaBluetooth"]:
        errors.append(status_error("a2dp_sink_profile_missing", "PipeWire Bluetooth SPA plugin is missing; A2DP Sink profile may be unavailable"))
    if not speaker.get("alsaDevicePresent"):
        errors.append(status_error("reachy_alsa_sink_missing", "Reachy ALSA sink reachymini_audio_sink was not found", "warn"))

    return {
        "mode": mode,
        "strategy": "auto",
        "tools": tools,
        "reachySpeaker": speaker,
        "errors": errors,
        "repairActions": build_repair_actions(tools, speaker),
    }
