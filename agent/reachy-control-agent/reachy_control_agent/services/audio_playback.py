from __future__ import annotations

import asyncio
from typing import Any

from .audio import (
    BLUEALSA_OUTPUT_PCM,
    BLUEALSA_SERVICE,
    command_errors,
    parse_bluealsa_pcm_list,
)
from .controlled_commands import CommandOutput, ControlledCommandRunner


async def bluealsa_playback_status(runner: ControlledCommandRunner) -> dict[str, Any]:
    tasks: list[asyncio.Task[CommandOutput]] = []
    labels: list[str] = []
    service_active = False
    service_enabled = False
    active_pcms: list[dict[str, Any]] = []
    if runner.exists("systemctl"):
        tasks.append(asyncio.create_task(runner.run(["systemctl", "is-active", BLUEALSA_SERVICE], timeout=3)))
        labels.append("service_active")
        tasks.append(asyncio.create_task(runner.run(["systemctl", "is-enabled", BLUEALSA_SERVICE], timeout=3)))
        labels.append("service_enabled")
    if runner.exists("bluealsa-cli"):
        tasks.append(asyncio.create_task(runner.run(["bluealsa-cli", "list-pcms"], timeout=5)))
        labels.append("pcms")
    if runner.exists("busctl"):
        tasks.append(
            asyncio.create_task(
                runner.run(["busctl", "--system", "tree", "org.bluez", "--list"], timeout=5)
            )
        )
        labels.append("bluez_tree")
    commands = await asyncio.gather(*tasks) if tasks else []
    by_label = dict(zip(labels, commands))
    service_result = by_label.get("service_active")
    service_enabled_result = by_label.get("service_enabled")
    pcm_result = by_label.get("pcms")
    if service_result is not None and service_enabled_result is not None:
        service_active = service_result.stdout.strip() == "active"
        service_enabled = service_enabled_result.stdout.strip() in {"enabled", "static", "generated"}
    if pcm_result is not None and pcm_result.ok:
        active_pcms = parse_bluealsa_pcm_list(pcm_result.stdout)
    transports: list[dict[str, Any]] = []
    tree_result = by_label.get("bluez_tree")
    if tree_result is not None and tree_result.ok:
        paths = [
            line.strip()
            for line in tree_result.stdout.splitlines()
            if line.strip().startswith("/org/bluez/hci0/dev_") and "/fd" in line
        ]
        for path in paths:
            state_result = await runner.run(
                [
                    "busctl",
                    "--system",
                    "get-property",
                    "org.bluez",
                    path,
                    "org.bluez.MediaTransport1",
                    "State",
                ],
                timeout=3,
            )
            raw_state = state_result.stdout.strip()
            state = raw_state.split('"', 2)[1] if '"' in raw_state else ""
            device_part = path.split("/dev_", 1)[1].split("/", 1)[0]
            transports.append(
                {
                    "path": path,
                    "address": device_part.replace("_", ":"),
                    "state": state,
                }
            )
            commands.append(state_result)
    transport_state = next(
        (item["state"] for item in transports if item["state"] in {"active", "pending"}),
        "idle",
    )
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
        "transportState": transport_state,
        "transports": transports,
        "errors": command_errors(commands),
        "commands": [command.as_dict() for command in commands],
    }
