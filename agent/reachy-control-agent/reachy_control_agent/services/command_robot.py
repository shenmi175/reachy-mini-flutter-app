from __future__ import annotations

from typing import Any

import httpx

from ..clients.daemon import daemon_start, play_move, set_motors_mode
from .command_model import CommandDependencies, CommandResult


async def dispatch_robot_command(
    client: httpx.AsyncClient,
    command_id: str,
    params: dict[str, Any],
    deps: CommandDependencies,
) -> CommandResult | None:
    if command_id == "robot.sleep_policy":
        return await deps.apply_sleep_policy(client, params)
    if command_id == "robot.deep_standby":
        return await deps.deep_standby(client, params)
    if command_id == "robot.resume":
        return await deps.resume_robot(client, params)
    if command_id == "daemon.start":
        return await daemon_start(client, deps.daemon_url, False, deps.post_json)
    if command_id == "daemon.restart":
        return await deps.restart_daemon(client, params)
    if command_id == "agent.restart":
        return await deps.restart_agent(client, params)
    if command_id == "robot.wake_up":
        await set_motors_mode(client, deps.daemon_url, "enabled", deps.post_json)
        return await play_move(client, deps.daemon_url, "wake_up", deps.post_json)
    if command_id == "robot.sleep":
        await deps.stop_running_moves(client)
        return await play_move(client, deps.daemon_url, "goto_sleep", deps.post_json)
    if command_id == "motors.enable":
        return await set_motors_mode(client, deps.daemon_url, "enabled", deps.post_json)
    if command_id == "motors.self_test":
        try:
            return True, await deps.run_motor_self_test(client)
        except Exception as exc:
            from .command_helpers import command_failure_from_exception

            failure = command_failure_from_exception(exc)
            if failure is None:
                raise
            return False, failure
    if command_id == "motors.disable":
        await deps.cancel_motor_self_test(client, "motors_disable")
        return await set_motors_mode(client, deps.daemon_url, "disabled", deps.post_json)
    if command_id == "safety.stop_all":
        await deps.cancel_motor_self_test(client, command_id.replace(".", "_"))
        return await deps.stop_running_moves(client)
    if command_id == "moves.stop":
        return await deps.stop_running_moves(client)
    return None
