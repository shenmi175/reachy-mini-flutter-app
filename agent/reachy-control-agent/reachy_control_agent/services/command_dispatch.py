from __future__ import annotations

from typing import Any

import httpx

from .command_apps import dispatch_apps_diagnostics_command
from .command_bluetooth_audio import dispatch_bluetooth_audio_command
from .command_look_moves import dispatch_look_moves_command
from .command_model import CommandDependencies, CommandResult
from .command_robot import dispatch_robot_command


async def dispatch_command(
    client: httpx.AsyncClient,
    command_id: str,
    params: dict[str, Any],
    deps: CommandDependencies,
) -> CommandResult:
    for handler in (
        dispatch_robot_command,
        dispatch_bluetooth_audio_command,
        dispatch_look_moves_command,
        dispatch_apps_diagnostics_command,
    ):
        result = await handler(client, command_id, params, deps)
        if result is not None:
            return result
    return False, {"error": f"unsupported command: {command_id}"}
