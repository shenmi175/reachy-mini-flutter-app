from __future__ import annotations

from typing import Any

import httpx

from ..clients.daemon import play_move, play_recorded_move_dataset
from .command_helpers import command_failure_from_exception
from .command_model import CommandDependencies, CommandResult


async def dispatch_look_moves_command(
    client: httpx.AsyncClient,
    command_id: str,
    params: dict[str, Any],
    deps: CommandDependencies,
) -> CommandResult | None:
    if command_id == "look.target":
        try:
            return True, await deps.look_target(params)
        except Exception as exc:
            failure = command_failure_from_exception(exc)
            if failure is None:
                raise
            return False, failure
    if command_id == "look.neutral":
        try:
            return True, await deps.look_neutral()
        except Exception as exc:
            failure = command_failure_from_exception(exc)
            if failure is None:
                raise
            return False, failure
    if command_id in {"look.stop", "look.mode.stop"}:
        return True, await deps.stop_look_mode(command_id.replace(".", "_"))
    if command_id == "look.mode.start":
        mode = str(params.get("mode") or "")
        amplitude = params.get("amplitude", 1.0)
        speed = params.get("speed", 1.0)
        if not mode:
            return False, {"error": "missing look mode"}
        try:
            return True, await deps.start_look_mode(mode, float(amplitude), float(speed))
        except (TypeError, ValueError):
            return False, {"error": "invalid look mode parameters"}
        except Exception as exc:
            failure = command_failure_from_exception(exc)
            if failure is None:
                raise
            return False, failure
    if command_id == "moves.play":
        await deps.stop_look_mode("move_play")
        name = str(params.get("name") or params.get("id") or "")
        category = str(params.get("category") or "")
        dataset = str(params.get("dataset") or deps.dataset_for_category(category))
        if not name:
            return False, {"error": "missing move name"}
        if dataset:
            return await play_recorded_move_dataset(client, deps.daemon_url, dataset, name, deps.post_json)
        return await play_move(client, deps.daemon_url, name, deps.post_json)
    return None
