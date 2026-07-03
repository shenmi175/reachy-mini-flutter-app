from __future__ import annotations

import os
import re
from pathlib import Path
from typing import Any

REACHY_SPEAKER_KEYS = ("reachymini_audio_sink", "reachy mini audio")
BLUEALSA_REACHY_ROUTE_ID = "bluealsa-reachy-speaker"
BLUEALSA_OUTPUT_PCM = "plughw:CARD=Audio,DEV=0"
REACHY_OUTPUT_DEVICE_PATH = "/dev/snd/pcmC0D0p"
BLUEALSA_APLAY_SERVICE = "bluealsa-aplay.service"
BLUEALSA_SYSTEM_SERVICES = ("bluealsa.service",)
USER_AUDIO_SERVICES: tuple[str, ...] = (
    "pipewire-pulse.service",
    "pipewire.service",
    "wireplumber.service",
    "pipewire-pulse.socket",
    "pipewire.socket",
)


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


def audio_path_ready(
    backend: dict[str, Any],
    playback: dict[str, Any] | None,
    mixer: dict[str, Any] | None,
    output_users: list[dict[str, Any]] | None = None,
) -> bool:
    speaker_ready = bool(backend.get("reachySpeaker", {}).get("alsaDevicePresent"))
    active_stream = first_active_audio_stream(playback) is not None
    mixer_ready = bool(mixer and mixer.get("running") and mixer_bluetooth_source_active(mixer))
    output_busy = any(str(user.get("ownerKind") or "") not in {"daemon-media"} for user in output_users or [])
    return bool(speaker_ready and active_stream and mixer_ready and not output_busy)


def mixer_bluetooth_source_active(mixer: dict[str, Any] | None) -> bool:
    if not mixer:
        return False
    bluetooth = mixer.get("bluetooth")
    if isinstance(bluetooth, dict):
        return bool(bluetooth.get("running") and bluetooth.get("active"))
    sources = mixer.get("sources")
    if isinstance(sources, list):
        for source in sources:
            if not isinstance(source, dict):
                continue
            if source.get("kind") == "bluetooth":
                return bool(source.get("running") and source.get("active"))
    return False


def detect_reachy_output_users(
    device_path: str = REACHY_OUTPUT_DEVICE_PATH,
    proc_root: Path = Path("/proc"),
) -> list[dict[str, Any]]:
    """Return processes holding the Reachy speaker ALSA playback PCM.

    This avoids shelling out to fuser/lsof from the Agent. It is best-effort:
    permission races and short-lived processes are ignored so diagnostics never
    block dashboard reads.
    """

    users: list[dict[str, Any]] = []
    seen: set[tuple[int, str]] = set()
    target = str(Path(device_path))
    for pid_dir in _iter_pid_dirs(proc_root):
        fd_dir = pid_dir / "fd"
        try:
            fds = list(fd_dir.iterdir())
        except OSError:
            continue
        for fd in fds:
            try:
                link = os.readlink(fd)
            except OSError:
                continue
            if link != target:
                continue
            try:
                pid = int(pid_dir.name)
            except ValueError:
                continue
            key = (pid, link)
            if key in seen:
                continue
            seen.add(key)
            command = _proc_command(pid_dir)
            users.append(
                {
                    "pid": pid,
                    "path": link,
                    "command": command,
                    "ownerKind": _audio_owner_kind(command),
                }
            )
    return users


def _iter_pid_dirs(proc_root: Path) -> list[Path]:
    try:
        return [path for path in proc_root.iterdir() if path.name.isdigit()]
    except OSError:
        return []


def _proc_command(pid_dir: Path) -> str:
    try:
        raw = (pid_dir / "cmdline").read_bytes()
        command = raw.replace(b"\x00", b" ").decode("utf-8", errors="replace").strip()
        if command:
            return command
    except OSError:
        pass
    try:
        return (pid_dir / "comm").read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return ""


def _audio_owner_kind(command: str) -> str:
    lower = command.lower()
    if "bluealsa-aplay" in lower or "bluetooth_mixer_worker" in lower:
        return "legacy-direct-speaker"
    if "reachy_mini.daemon" in lower or "gstmediaserver" in lower:
        return "daemon-media"
    if "pipewire" in lower or "wireplumber" in lower:
        return "pipewire"
    return "other"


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
            "Reload systemd, restart BlueALSA discovery, disable legacy direct playback and mask unused user PipeWire services so daemon GstMediaServer owns the speaker.",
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
    if not tools.get("bluealsa"):
        actions.append(repair_action(
            "install_bluealsa_tools",
            "Install BlueALSA tools",
            "BlueALSA tools expose Bluetooth A2DP PCMs that daemon GstMediaServer can consume.",
            package_hints=["bluez-alsa-utils"],
            operator_action="Install BlueALSA on Reachy and ensure bluealsa.service is enabled; keep bluealsa-aplay.service disabled.",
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
