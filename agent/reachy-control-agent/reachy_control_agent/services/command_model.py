from __future__ import annotations

from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Any

import httpx

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]
JsonPoster = Callable[[httpx.AsyncClient, str, Any | None], Awaitable[tuple[bool, Any]]]
CommandHandler = Callable[[httpx.AsyncClient, dict[str, Any]], Awaitable[tuple[bool, Any]]]
StopMovesHandler = Callable[[httpx.AsyncClient], Awaitable[tuple[bool, Any]]]
StopLookHandler = Callable[[str], Awaitable[dict[str, Any]]]
LookTargetHandler = Callable[[dict[str, Any]], Awaitable[dict[str, Any]]]
LookNeutralHandler = Callable[[], Awaitable[dict[str, Any]]]
LookModeStartHandler = Callable[[str, float, float], Awaitable[dict[str, Any]]]
MotorSelfTestHandler = Callable[[httpx.AsyncClient], Awaitable[dict[str, Any]]]
MotorSelfTestCancelHandler = Callable[[httpx.AsyncClient, str], Awaitable[dict[str, Any]]]
RuntimeModeGetter = Callable[[], Awaitable[str]]
BluetoothPairingStartHandler = Callable[[int], Awaitable[dict[str, Any]]]
BluetoothPairingStopHandler = Callable[[], Awaitable[dict[str, Any]]]
BluetoothDeviceActionHandler = Callable[[str, str], Awaitable[dict[str, Any]]]
AudioRouteDefaultHandler = Callable[[str], Awaitable[dict[str, Any]]]
DatasetResolver = Callable[[str], str]
CommandResult = tuple[bool, Any]


@dataclass(frozen=True)
class CommandDependencies:
    daemon_url: str
    get_json: JsonGetter
    post_json: JsonPoster
    apply_sleep_policy: CommandHandler
    deep_standby: CommandHandler
    resume_robot: CommandHandler
    restart_daemon: CommandHandler
    restart_agent: CommandHandler
    stop_running_moves: StopMovesHandler
    stop_look_mode: StopLookHandler
    look_target: LookTargetHandler
    look_neutral: LookNeutralHandler
    start_look_mode: LookModeStartHandler
    run_motor_self_test: MotorSelfTestHandler
    cancel_motor_self_test: MotorSelfTestCancelHandler
    runtime_mode: RuntimeModeGetter
    start_bluetooth_pairing: BluetoothPairingStartHandler
    stop_bluetooth_pairing: BluetoothPairingStopHandler
    bluetooth_device_action: BluetoothDeviceActionHandler
    set_default_audio_route: AudioRouteDefaultHandler
    dataset_for_category: DatasetResolver
