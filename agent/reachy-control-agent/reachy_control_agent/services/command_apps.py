from __future__ import annotations

from typing import Any

import httpx

from ..clients.daemon import restart_current_app, start_app, stop_current_app
from ..clients.testbench import reconnect
from .command_model import CommandDependencies, CommandResult


async def dispatch_apps_diagnostics_command(
    client: httpx.AsyncClient,
    command_id: str,
    params: dict[str, Any],
    deps: CommandDependencies,
) -> CommandResult | None:
    if command_id in {"apps.start", "apps.start_testbench"}:
        app_name = str(params.get("appName") or "reachy_mini_testbench")
        return await start_app(client, deps.daemon_url, app_name, deps.post_json)
    if command_id == "apps.stop_current":
        return await stop_current_app(client, deps.daemon_url, deps.post_json)
    if command_id == "apps.restart_current":
        return await restart_current_app(client, deps.daemon_url, deps.post_json)
    if command_id == "diagnostics.reconnect":
        return await reconnect(client, deps.testbench_url, deps.post_json)
    return None
