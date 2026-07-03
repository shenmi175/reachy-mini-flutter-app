from __future__ import annotations

import asyncio
from typing import Any

import httpx

from ..clients.daemon import JsonGetter, daemon_status
from .controlled_commands import ControlledCommandRunner

DAEMON_SERVICE = "reachy-mini-daemon.service"
AGENT_SERVICE = "reachy-control-agent.service"


async def restart_daemon(
    client: httpx.AsyncClient,
    daemon_url: str,
    runner: ControlledCommandRunner,
    getter: JsonGetter,
    *,
    timeout_seconds: float = 180.0,
) -> tuple[bool, dict[str, Any]]:
    command = await runner.run(
        ["sudo", "-n", "systemctl", "restart", DAEMON_SERVICE],
        timeout=10,
    )
    payload: dict[str, Any] = {
        "accepted": command.ok,
        "service": DAEMON_SERVICE,
        "command": command.as_dict(),
    }
    if not command.ok:
        payload["error"] = command.stderr or command.stdout or "systemctl restart failed"
        return False, payload

    deadline = asyncio.get_running_loop().time() + timeout_seconds
    last_status: Any = None
    while asyncio.get_running_loop().time() < deadline:
        ok, status = await daemon_status(client, daemon_url, getter)
        last_status = status
        if ok:
            payload["daemon"] = status
            payload["message"] = "daemon restarted"
            return True, payload
        await asyncio.sleep(0.5)

    payload["daemon"] = last_status
    payload["error"] = "daemon restart accepted but daemon status did not recover in time"
    return False, payload


async def restart_agent(
    runner: ControlledCommandRunner,
    *,
    delay_seconds: float = 0.35,
) -> tuple[bool, dict[str, Any]]:
    argv = ["sudo", "-n", "systemctl", "--no-block", "restart", AGENT_SERVICE]
    asyncio.create_task(_delayed_agent_restart(runner, argv, delay_seconds))
    return True, {
        "accepted": True,
        "scheduled": True,
        "service": AGENT_SERVICE,
        "command": {"argv": argv},
        "message": "agent restart accepted; wait for health recovery",
    }


async def _delayed_agent_restart(
    runner: ControlledCommandRunner,
    argv: list[str],
    delay_seconds: float,
) -> None:
    await asyncio.sleep(max(0.0, delay_seconds))
    await runner.run(argv, timeout=5)
