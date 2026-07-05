from __future__ import annotations

from typing import Any

from .audio import (
    BLUEALSA_OUTPUT_PCM,
    BLUEALSA_SERVICE,
    command_errors,
    parse_bluealsa_pcm_list,
)
from .controlled_commands import CommandOutput, ControlledCommandRunner


async def bluealsa_playback_status(runner: ControlledCommandRunner) -> dict[str, Any]:
    commands: list[CommandOutput] = []
    error_commands: list[CommandOutput] = []
    service_active = False
    service_enabled = False
    active_pcms: list[dict[str, Any]] = []
    if runner.exists("systemctl"):
        service_result = await runner.run(["systemctl", "is-active", BLUEALSA_SERVICE], timeout=3)
        service_enabled_result = await runner.run(["systemctl", "is-enabled", BLUEALSA_SERVICE], timeout=3)
        commands.extend([service_result, service_enabled_result])
        error_commands.extend([service_result, service_enabled_result])
        service_active = service_result.stdout.strip() == "active"
        service_enabled = service_enabled_result.stdout.strip() in {"enabled", "static", "generated"}
    if runner.exists("bluealsa-cli"):
        pcm_result = await runner.run(["bluealsa-cli", "list-pcms"], timeout=5)
        commands.append(pcm_result)
        error_commands.append(pcm_result)
        if pcm_result.ok:
            active_pcms = parse_bluealsa_pcm_list(pcm_result.stdout)
    return {
        "backend": "bluealsa",
        "serviceActive": service_active,
        "serviceEnabled": service_enabled,
        "playerActive": False,
        "playerEnabled": False,
        "playerRetired": True,
        "outputPcm": BLUEALSA_OUTPUT_PCM,
        "activePcms": active_pcms,
        "streamActive": bool(active_pcms),
        "errors": command_errors(error_commands),
        "commands": [command.as_dict() for command in commands],
    }
