from __future__ import annotations

from typing import Any

import httpx

from ..clients.daemon import output_volume
from .command_helpers import duration_seconds, reject_deep_standby, service_result, string_param
from .command_model import CommandDependencies, CommandResult


async def dispatch_bluetooth_audio_command(
    client: httpx.AsyncClient,
    command_id: str,
    params: dict[str, Any],
    deps: CommandDependencies,
) -> CommandResult | None:
    if command_id == "audio.read_output_volume":
        return await output_volume(client, deps.daemon_url, deps.get_json)
    if command_id == "bluetooth.pairing_start":
        blocked = await reject_deep_standby(deps, "Bluetooth pairing is disabled during deep standby")
        if blocked:
            return blocked
        duration, error = duration_seconds(params)
        if error is not None:
            return False, error
        return service_result(await deps.start_bluetooth_pairing(duration or 120))
    if command_id == "bluetooth.pairing_stop":
        return service_result(await deps.stop_bluetooth_pairing())
    if command_id in {
        "bluetooth.device_trust",
        "bluetooth.device_connect",
        "bluetooth.device_disconnect",
        "bluetooth.device_forget",
    }:
        action = command_id.removeprefix("bluetooth.device_")
        address = string_param(params, "address", "mac", "macAddress")
        if not address:
            return False, {"error": "missing bluetooth device address", "statusCode": 422}
        if action != "disconnect":
            messages = {
                "trust": "Bluetooth trust is disabled during deep standby",
                "connect": "Bluetooth connect is disabled during deep standby",
                "forget": "Bluetooth forget is disabled during deep standby",
            }
            blocked = await reject_deep_standby(deps, messages[action])
            if blocked:
                return blocked
        return service_result(await deps.bluetooth_device_action(action, address))
    if command_id == "audio.route_default":
        blocked = await reject_deep_standby(deps, "Audio route changes are disabled during deep standby")
        if blocked:
            return blocked
        route_id = string_param(params, "routeId", "route_id", "id")
        if not route_id:
            return False, {"error": "missing audio route id", "statusCode": 422}
        if len(route_id) > 96:
            return False, {"error": "audio route id is too long", "statusCode": 422}
        return service_result(await deps.set_default_audio_route(route_id))
    if command_id == "audio.mixer_restart":
        blocked = await reject_deep_standby(deps, "Bluetooth mixer restart is disabled during deep standby")
        if blocked:
            return blocked
        return service_result(await deps.restart_bluetooth_mixer())
    if command_id == "audio.repair_restart_user_audio":
        blocked = await reject_deep_standby(deps, "Audio repair is disabled during deep standby")
        if blocked:
            return blocked
        return service_result(await deps.restart_user_audio())
    return None
