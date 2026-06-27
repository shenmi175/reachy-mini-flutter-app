from __future__ import annotations

import re
from pathlib import Path
from typing import Any

REACHY_SPEAKER_KEYS = ("reachymini_audio_sink", "reachy mini audio")
BLUEALSA_REACHY_ROUTE_ID = "bluealsa-reachy-speaker"
BLUEALSA_OUTPUT_PCM = "plughw:CARD=Audio,DEV=0"
BLUEALSA_SYSTEM_SERVICES = ("bluealsa.service", "bluealsa-aplay.service")
USER_AUDIO_SERVICES = ("pipewire", "pipewire-pulse", "wireplumber")


def parse_wpctl_status(output: str) -> list[dict[str, Any]]:
    routes: list[dict[str, Any]] = []
    in_sinks = False
    for raw_line in output.splitlines():
        line = raw_line.strip()
        if "Sinks:" in line:
            in_sinks = True
            continue
        if in_sinks and re.search(r"(Sources|Filters|Streams|Video|Settings):", line):
            in_sinks = False
        if not in_sinks:
            continue
        sink_line = re.sub(r"^[^*\d]*", "", line).strip()
        match = re.search(r"(?P<default>\*)?\s*(?P<id>\d+)\.\s+(?P<name>.+?)(?:\s+\[vol:\s*(?P<volume>[0-9.]+)\])?\s*$", sink_line)
        if not match:
            continue
        name = match.group("name").strip()
        lower_name = name.lower()
        routes.append({
            "id": match.group("id"),
            "name": name,
            "kind": "pipewire-sink",
            "default": bool(match.group("default")),
            "available": True,
            "volume": float(match.group("volume")) if match.group("volume") else None,
            "isReachySpeaker": any(key in lower_name for key in REACHY_SPEAKER_KEYS),
        })
    return routes


def parse_bluealsa_pcm_list(output: str) -> list[dict[str, Any]]:
    pcms: list[dict[str, Any]] = []
    for raw_line in output.splitlines():
        text = raw_line.strip()
        if not text:
            continue
        lower = text.lower()
        address_match = re.search(r"dev_([0-9a-fA-F_]{17})", text)
        address = address_match.group(1).replace("_", ":").upper() if address_match else None
        direction = None
        if "source" in lower or "a2dpsrc" in lower:
            direction = "source"
        elif "sink" in lower or "a2dpsnk" in lower:
            direction = "sink"
        entry: dict[str, Any] = {
            "id": text,
            "profile": "a2dp" if "a2dp" in lower else None,
            "direction": direction,
        }
        if address:
            entry["address"] = address
        pcms.append(entry)
    return pcms


def resolve_audio_route(route_id: str, routes: list[dict[str, Any]]) -> dict[str, Any] | None:
    if route_id == "reachy-speaker":
        return next((route for route in routes if route.get("isReachySpeaker")), None)
    return next((route for route in routes if str(route.get("id")) == route_id), None)


def detect_reachy_speaker_files() -> dict[str, Any]:
    pcm_text = read_text_if_exists(Path("/proc/asound/pcm"))
    cards_text = read_text_if_exists(Path("/proc/asound/cards"))
    haystack = f"{pcm_text}\n{cards_text}".lower()
    return {
        "alsaDevice": "reachymini_audio_sink",
        "hardware": "Reachy Mini Audio",
        "alsaDevicePresent": any(key in haystack for key in REACHY_SPEAKER_KEYS),
    }


def detect_alsa_summary() -> dict[str, Any]:
    cards_text = read_text_if_exists(Path("/proc/asound/cards"))
    pcm_text = read_text_if_exists(Path("/proc/asound/pcm"))
    return {
        "cards": parse_asound_cards(cards_text),
        "pcms": parse_asound_pcms(pcm_text),
        "reachySpeaker": detect_reachy_speaker_files(),
    }


def parse_asound_cards(text: str) -> list[dict[str, Any]]:
    cards: list[dict[str, Any]] = []
    current: dict[str, Any] | None = None
    for raw_line in text.splitlines():
        line = raw_line.rstrip()
        match = re.match(r"\s*(\d+)\s+\[([^\]]+)\]:\s+(.+)$", line)
        if match:
            current = {"index": int(match.group(1)), "id": match.group(2).strip(), "label": match.group(3).strip()}
            cards.append(current)
        elif current and line.strip():
            current["detail"] = line.strip()
    return cards


def parse_asound_pcms(text: str) -> list[dict[str, Any]]:
    pcms: list[dict[str, Any]] = []
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        match = re.match(r"(\d+)-(\d+):\s+([^:]+):\s+([^:]+):\s+(.*)$", line)
        if match:
            pcms.append({
                "card": int(match.group(1)),
                "device": int(match.group(2)),
                "id": match.group(3).strip(),
                "name": match.group(4).strip(),
                "capabilities": match.group(5).strip(),
            })
        else:
            pcms.append({"raw": line})
    return pcms


def first_active_audio_stream(playback: dict[str, Any] | None) -> dict[str, Any] | None:
    if not playback:
        return None
    pcms = playback.get("activePcms")
    if isinstance(pcms, list) and pcms:
        first = pcms[0]
        return first if isinstance(first, dict) else {"id": str(first)}
    return None


def audio_path_ready(backend: dict[str, Any], playback: dict[str, Any] | None, mixer: dict[str, Any] | None) -> bool:
    speaker_ready = bool(backend.get("reachySpeaker", {}).get("alsaDevicePresent"))
    active_stream = first_active_audio_stream(playback) is not None
    bluealsa_player_ready = bool(playback and playback.get("serviceActive") and playback.get("playerActive"))
    mixer_ready = bool(mixer and mixer.get("running"))
    return bool(speaker_ready and active_stream and (bluealsa_player_ready or mixer_ready))


def libspa_bluetooth_present() -> bool:
    candidates = [
        Path("/usr/lib/spa-0.2/bluez5/libspa-bluez5.so"),
        Path("/lib/spa-0.2/bluez5/libspa-bluez5.so"),
    ]
    candidates.extend(Path("/usr/lib").glob("*/spa-0.2/bluez5/libspa-bluez5.so") if Path("/usr/lib").exists() else [])
    candidates.extend(Path("/lib").glob("*/spa-0.2/bluez5/libspa-bluez5.so") if Path("/lib").exists() else [])
    return any(path.exists() for path in candidates)


def status_error(code: str, message: str, severity: str = "error") -> dict[str, str]:
    return {"code": code, "message": message, "severity": severity}


def command_errors(results: list[Any]) -> list[dict[str, str]]:
    errors: list[dict[str, str]] = []
    for result in results:
        if result.ok:
            continue
        message = result.stderr or result.stdout or ("command timed out" if result.timed_out else "command failed")
        errors.append(status_error("command_failed", message))
    return errors


def build_repair_actions(tools: dict[str, bool], speaker: dict[str, Any]) -> list[dict[str, Any]]:
    actions: list[dict[str, Any]] = []
    if tools.get("systemctl"):
        actions.append(repair_action(
            "restart_user_audio",
            "Ensure Bluetooth audio services",
            "Reload systemd, enable and restart BlueALSA playback services, then restart user PipeWire/WirePlumber services through the Control Agent allowlist.",
            kind="controlled",
            path="/api/v2/commands",
            method="POST",
            command_id="audio.repair_restart_user_audio",
            controlled=True,
        ))
    if not tools.get("bluetoothctl"):
        actions.append(repair_action(
            "install_bluez_tools",
            "Install BlueZ tools",
            "bluetoothctl is required for controller, pairing, trust, connect, disconnect, and forget actions.",
            package_hints=["bluez"],
            operator_action="Install BlueZ on Reachy, then redeploy or restart the Control Agent.",
        ))
    if not tools.get("bluealsa") or not tools.get("bluealsaAplay"):
        actions.append(repair_action(
            "install_bluealsa_tools",
            "Install BlueALSA tools",
            "BlueALSA and bluealsa-aplay provide the preferred A2DP-to-Reachy-speaker path.",
            package_hints=["bluez-alsa-utils"],
            operator_action="Install BlueALSA on Reachy and ensure bluealsa.service plus bluealsa-aplay.service are enabled.",
        ))
    if not tools.get("wpctl") or not tools.get("pwCli"):
        actions.append(repair_action(
            "install_pipewire_tools",
            "Install PipeWire CLI tools",
            "wpctl and pw-cli are required for structured PipeWire route discovery and diagnostics.",
            package_hints=["wireplumber", "pipewire-bin"],
            operator_action="Install the PipeWire CLI packages on Reachy and run the Bluetooth audio verification script again.",
        ))
    if tools.get("wpctl") and not tools.get("pipewirePulse"):
        actions.append(repair_action(
            "install_pipewire_pulse",
            "Install or enable pipewire-pulse",
            "pipewire-pulse is required for PulseAudio-compatible Bluetooth A2DP sink routing under PipeWire.",
            package_hints=["pipewire-pulse"],
            operator_action="Install and enable the user pipewire-pulse service, then restart user audio services.",
        ))
    if tools.get("wpctl") and not tools.get("wireplumber"):
        actions.append(repair_action(
            "install_wireplumber",
            "Install or enable WirePlumber",
            "WirePlumber owns PipeWire session policy and Bluetooth profile routing.",
            package_hints=["wireplumber"],
            operator_action="Install and enable WirePlumber, then restart user audio services.",
        ))
    if tools.get("wpctl") and not tools.get("libspaBluetooth"):
        actions.append(repair_action(
            "install_pipewire_bluetooth_spa",
            "Install PipeWire Bluetooth SPA plugin",
            "The A2DP Sink profile depends on the PipeWire BlueZ SPA plugin.",
            package_hints=["libspa-0.2-bluetooth"],
            operator_action="Install libspa-0.2-bluetooth on Reachy and restart user audio services.",
        ))
    if not speaker.get("alsaDevicePresent"):
        actions.append(repair_action(
            "verify_reachy_alsa_sink",
            "Verify Reachy ALSA speaker sink",
            "Reachy speaker routing requires reachymini_audio_sink to appear in /proc/asound/pcm or /proc/asound/cards.",
            operator_action="Check the Reachy audio driver/service, then rerun deploy/verify-bluetooth-audio.sh on the robot.",
        ))
    return dedupe_repair_actions(actions)


def repair_action(
    action_id: str,
    label: str,
    description: str,
    *,
    kind: str = "manual",
    path: str | None = None,
    method: str | None = None,
    command_id: str | None = None,
    controlled: bool = False,
    package_hints: list[str] | None = None,
    operator_action: str | None = None,
) -> dict[str, Any]:
    action: dict[str, Any] = {
        "id": action_id,
        "label": label,
        "description": description,
        "kind": kind,
        "controlled": controlled,
    }
    if path:
        action["path"] = path
    if method:
        action["method"] = method
    if command_id:
        action["commandId"] = command_id
    if package_hints:
        action["packageHints"] = package_hints
    if operator_action:
        action["operatorAction"] = operator_action
    return action


def dedupe_repair_actions(actions: list[dict[str, Any]]) -> list[dict[str, Any]]:
    seen: set[str] = set()
    deduped: list[dict[str, Any]] = []
    for action in actions:
        action_id = str(action.get("id") or "")
        if not action_id or action_id in seen:
            continue
        seen.add(action_id)
        deduped.append(action)
    return deduped


def read_text_if_exists(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return ""
