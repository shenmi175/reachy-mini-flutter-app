from __future__ import annotations

from collections.abc import Callable
from typing import Any

from .audio import (
    BLUEALSA_OUTPUT_PCM,
    BLUEALSA_SYSTEM_SERVICES,
    USER_AUDIO_SERVICES,
    command_errors,
    parse_bluealsa_pcm_list,
)
from .controlled_commands import CommandOutput, ControlledCommandRunner


async def bluealsa_playback_status(runner: ControlledCommandRunner) -> dict[str, Any]:
    commands: list[CommandOutput] = []
    service_active = False
    player_active = False
    service_enabled = False
    player_enabled = False
    active_pcms: list[dict[str, Any]] = []
    if runner.exists("systemctl"):
        service_result = await runner.run(["systemctl", "is-active", "bluealsa.service"], timeout=3)
        player_result = await runner.run(["systemctl", "is-active", "bluealsa-aplay.service"], timeout=3)
        service_enabled_result = await runner.run(["systemctl", "is-enabled", "bluealsa.service"], timeout=3)
        player_enabled_result = await runner.run(["systemctl", "is-enabled", "bluealsa-aplay.service"], timeout=3)
        commands.extend([service_result, player_result, service_enabled_result, player_enabled_result])
        service_active = service_result.stdout.strip() == "active"
        player_active = player_result.stdout.strip() == "active"
        service_enabled = service_enabled_result.stdout.strip() in {"enabled", "static", "generated"}
        player_enabled = player_enabled_result.stdout.strip() in {"enabled", "static", "generated"}
    if runner.exists("bluealsa-cli"):
        pcm_result = await runner.run(["bluealsa-cli", "list-pcms"], timeout=5)
        commands.append(pcm_result)
        if pcm_result.ok:
            active_pcms = parse_bluealsa_pcm_list(pcm_result.stdout)
    return {
        "backend": "bluealsa",
        "serviceActive": service_active,
        "playerActive": player_active,
        "serviceEnabled": service_enabled,
        "playerEnabled": player_enabled,
        "outputPcm": BLUEALSA_OUTPUT_PCM,
        "activePcms": active_pcms,
        "streamActive": bool(active_pcms),
        "errors": command_errors(commands),
        "commands": [command.as_dict() for command in commands],
    }


async def restart_user_audio(runner: ControlledCommandRunner, timestamp_ms: Callable[[], int]) -> dict[str, Any]:
    results: list[CommandOutput] = []
    systemctl_available = runner.exists("systemctl")
    if systemctl_available:
        results.append(await runner.run(["systemctl", "daemon-reload"], timeout=10))
    if systemctl_available and (
        runner.exists("bluealsa") or runner.exists("bluealsa-cli") or runner.exists("bluealsa-aplay")
    ):
        for service in BLUEALSA_SYSTEM_SERVICES:
            results.append(await runner.run(["systemctl", "enable", "--now", service], timeout=20))
            results.append(await runner.run(["systemctl", "restart", service], timeout=15))
    if systemctl_available and (runner.exists("wpctl") or runner.exists("pipewire-pulse") or runner.exists("wireplumber")):
        for service in USER_AUDIO_SERVICES:
            results.append(await runner.run(["systemctl", "--user", "restart", service], timeout=10))
    return {
        "ok": all(result.ok for result in results),
        "commands": [result.as_dict() for result in results],
        "errors": command_errors(results),
        "timestamp": timestamp_ms(),
    }
