from __future__ import annotations

import asyncio
import os
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Any

import httpx
import psutil

from ..clients.daemon import (
    acquire_media,
    current_app_status,
    daemon_start,
    clear_audio_mixer,
    clear_incoming_audio,
    play_move,
    release_media,
    running_moves,
    set_motors_mode,
    set_output_volume,
    stop_current_app,
    stop_move,
    stop_sound,
)
from ..clients.testbench import stop_continuous_move

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]
JsonPoster = Callable[[httpx.AsyncClient, str, Any | None], Awaitable[tuple[bool, Any]]]
StopLookHandler = Callable[[str], Awaitable[dict[str, Any]]]
BluetoothAction = Callable[[], Awaitable[dict[str, Any]]]
ProcessStopper = Callable[[list[str]], dict[str, Any]]
Sleeper = Callable[[float], Awaitable[None]]
SleepPolicyHandler = Callable[[httpx.AsyncClient, dict[str, Any]], Awaitable[tuple[bool, Any]]]


@dataclass(frozen=True)
class CommandActionDependencies:
    daemon_url: str
    testbench_url: str
    get_json: JsonGetter
    post_json: JsonPoster
    stop_look_mode: StopLookHandler
    stop_bluetooth_pairing: BluetoothAction
    disconnect_bluetooth_devices: BluetoothAction
    process_stopper: ProcessStopper
    sleep: Sleeper = asyncio.sleep


def current_app_name(payload: Any) -> str:
    if not isinstance(payload, dict):
        return ""
    info = payload.get("info") if isinstance(payload.get("info"), dict) else {}
    for key in ("name", "app_name"):
        value = payload.get(key) or info.get(key)
        if isinstance(value, str) and value.strip():
            return value.strip()
    return ""


def stop_processes_by_pattern(patterns: list[str]) -> dict[str, Any]:
    own_pid = os.getpid()
    stopped: list[dict[str, Any]] = []
    failed: list[dict[str, Any]] = []
    lowered = [pattern.lower() for pattern in patterns]
    for proc in psutil.process_iter(["pid", "name", "cmdline"]):
        try:
            info = proc.info
            pid = int(info["pid"])
            if pid == own_pid:
                continue
            haystack = " ".join([str(info.get("name") or ""), *[str(part) for part in info.get("cmdline") or []]]).lower()
            if not any(pattern in haystack for pattern in lowered):
                continue
            proc.terminate()
            stopped.append({"pid": pid, "name": info.get("name")})
        except (psutil.NoSuchProcess, psutil.AccessDenied) as exc:
            failed.append({"pid": getattr(proc, "pid", None), "error": str(exc)})
    return {"patterns": patterns, "stopped": stopped, "failed": failed}


async def stop_running_moves(
    client: httpx.AsyncClient,
    deps: CommandActionDependencies,
) -> tuple[bool, Any]:
    look_stop = await deps.stop_look_mode("moves_stop")
    ok, running = await running_moves(client, deps.daemon_url, deps.get_json)
    if not ok:
        return False, running
    stopped: list[str] = []
    for item in running if isinstance(running, list) else []:
        uuid = item if isinstance(item, str) else item.get("uuid") if isinstance(item, dict) else None
        if not uuid:
            continue
        stop_ok, _ = await stop_move(client, deps.daemon_url, str(uuid), deps.post_json)
        if stop_ok:
            stopped.append(str(uuid))
    await stop_continuous_move(client, deps.testbench_url, deps.post_json)
    mixer_ok, mixer_payload = await clear_audio_mixer(client, deps.daemon_url, deps.post_json)
    return True and mixer_ok, {
        "running_count": len(running) if isinstance(running, list) else 0,
        "stopped": stopped,
        "look": look_stop,
        "audio_mixer_clear": mixer_payload,
    }


async def apply_sleep_policy(
    client: httpx.AsyncClient,
    params: dict[str, Any],
    deps: CommandActionDependencies,
) -> tuple[bool, Any]:
    details: dict[str, Any] = {}
    move_ok, move_payload = await stop_running_moves(client, deps)
    details["moves"] = move_payload

    stop_current = bool(params.get("stopCurrentApp"))
    stop_testbench = bool(params.get("stopTestbench"))
    stop_names = {str(item) for item in params.get("stopAppNames") or [] if str(item)}
    current_hint = str(params.get("currentAppName") or "")
    current_ok, current_payload = await current_app_status(client, deps.daemon_url, deps.get_json)
    current_name = current_hint or current_app_name(current_payload if current_ok else None)
    should_stop_current = bool(current_name) and (
        stop_current or current_name in stop_names or (stop_testbench and current_name == "reachy_mini_testbench")
    )
    details["current_app"] = current_name or None
    if should_stop_current:
        app_ok, app_payload = await stop_current_app(client, deps.daemon_url, deps.post_json)
        details["app_stop"] = app_payload
    else:
        app_ok = True
        details["app_stop"] = "skipped"

    patterns = [str(item).strip() for item in params.get("stopProcessPatterns") or [] if str(item).strip()]
    details["process_stop"] = deps.process_stopper(patterns) if patterns else {"skipped": True}
    return move_ok and app_ok, details


async def deep_standby(
    client: httpx.AsyncClient,
    params: dict[str, Any],
    deps: CommandActionDependencies,
    sleep_policy_handler: SleepPolicyHandler | None = None,
) -> tuple[bool, Any]:
    details: dict[str, Any] = {}
    details["look_stop"] = await deps.stop_look_mode("deep_standby")
    handler = sleep_policy_handler or (lambda command_client, command_params: apply_sleep_policy(command_client, command_params, deps))
    policy_ok, policy_payload = await handler(client, params)
    details["sleep_policy"] = policy_payload
    details["bluetooth_pairing"] = await deps.stop_bluetooth_pairing()
    details["audio_mixer_clear"] = (await clear_audio_mixer(client, deps.daemon_url, deps.post_json))[1]
    details["bluetooth_disconnect"] = await deps.disconnect_bluetooth_devices()
    await daemon_start(client, deps.daemon_url, False, deps.post_json)
    await set_motors_mode(client, deps.daemon_url, "enabled", deps.post_json)
    details["stop_sound"] = (await stop_sound(client, deps.daemon_url, deps.post_json))[1]
    details["clear_incoming_audio"] = (await clear_incoming_audio(client, deps.daemon_url, deps.post_json))[1]
    details["mute_output"] = (await set_output_volume(client, deps.daemon_url, 0, deps.post_json))[1]
    details["release_media"] = (await release_media(client, deps.daemon_url, deps.post_json))[1]
    sleep_ok, sleep_payload = await play_move(client, deps.daemon_url, "goto_sleep", deps.post_json)
    details["sleep_pose"] = sleep_payload
    await deps.sleep(1.2)
    disable_ok, disable_payload = await set_motors_mode(client, deps.daemon_url, "disabled", deps.post_json)
    details["disable_motors"] = disable_payload
    return policy_ok and sleep_ok and disable_ok, details


async def resume_robot(
    client: httpx.AsyncClient,
    params: dict[str, Any],
    deps: CommandActionDependencies,
) -> tuple[bool, Any]:
    details: dict[str, Any] = {}
    details["daemon_start"] = (await daemon_start(client, deps.daemon_url, False, deps.post_json))[1]
    details["media_acquire"] = (await acquire_media(client, deps.daemon_url, deps.post_json))[1]
    motor_ok, motor_payload = await set_motors_mode(client, deps.daemon_url, "enabled", deps.post_json)
    details["enable_motors"] = motor_payload
    wake_ok, wake_payload = await play_move(client, deps.daemon_url, "wake_up", deps.post_json)
    details["wake_up"] = wake_payload
    volume = int(params.get("outputVolume") or 60)
    details["restore_output_volume"] = (await set_output_volume(client, deps.daemon_url, volume, deps.post_json))[1]
    return motor_ok and wake_ok, details
