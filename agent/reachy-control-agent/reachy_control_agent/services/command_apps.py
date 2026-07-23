from __future__ import annotations

from typing import Any

import httpx

from ..clients.daemon import restart_current_app, start_app, stop_current_app
from .command_model import CommandDependencies, CommandResult


async def dispatch_apps_diagnostics_command(
    client: httpx.AsyncClient,
    command_id: str,
    params: dict[str, Any],
    deps: CommandDependencies,
) -> CommandResult | None:
    if command_id == "apps.start":
        app_name = str(params.get("appName") or "").strip()
        if not app_name:
            return False, {
                "error": {
                    "code": "app_name_required",
                    "message": "appName is required",
                },
                "statusCode": 422,
            }
        return await start_app(client, deps.daemon_url, app_name, deps.post_json)
    if command_id == "apps.stop_current":
        return await stop_current_app(client, deps.daemon_url, deps.post_json)
    if command_id == "apps.restart_current":
        return await restart_current_app(client, deps.daemon_url, deps.post_json)
    return None
