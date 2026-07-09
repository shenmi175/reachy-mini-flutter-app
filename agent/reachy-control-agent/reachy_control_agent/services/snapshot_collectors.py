from __future__ import annotations

import asyncio
import time
from collections.abc import Awaitable
from typing import Any

import httpx

from ..clients.daemon import (
    daemon_status,
    full_state,
    media_status,
    microphone_volume,
    motors_status as daemon_motors_status,
    output_volume,
    robot_app_lock_status,
)
from ..clients.testbench import (
    audio_list as testbench_audio_list,
    camera_list as testbench_camera_list,
    connection_status as testbench_connection_status,
    continuous_move_status,
    daemon_status as testbench_daemon_status,
    last_rotation_result,
    motor_presets,
    motor_serial_info,
    motor_status as testbench_motor_status,
    robot_info,
    status as testbench_status,
)
from .official_capabilities import official_daemon_audio_mixer_gap
from .snapshot_model import CollectorResult, SnapshotCollectedData, SnapshotDependencies, SnapshotTasks

DEFAULT_COLLECTOR_TIMEOUT_SECONDS = 3.0


async def official_audio_mixer_status() -> tuple[bool, Any]:
    return True, official_daemon_audio_mixer_gap()


def _format_error(value: Any) -> str:
    if isinstance(value, BaseException):
        return str(value) or value.__class__.__name__
    if isinstance(value, dict):
        for key in ("error", "detail", "message"):
            detail = value.get(key)
            if detail:
                return str(detail)
    return str(value)


def _normalize_collected_value(name: str, value: Any, latency_ms: int, optional: bool) -> CollectorResult:
    if isinstance(value, tuple) and len(value) == 2 and isinstance(value[0], bool):
        ok, payload = value
        return CollectorResult(
            name=name,
            ok=ok,
            payload=payload,
            error=None if ok else _format_error(payload),
            latency_ms=latency_ms,
            optional=optional,
        )
    return CollectorResult(name=name, ok=True, payload=value, latency_ms=latency_ms, optional=optional)


async def safe_collect(
    name: str,
    awaitable: Awaitable[Any],
    *,
    timeout_seconds: float = DEFAULT_COLLECTOR_TIMEOUT_SECONDS,
    optional: bool = True,
) -> CollectorResult:
    started_at = time.monotonic()
    try:
        value = await asyncio.wait_for(awaitable, timeout=timeout_seconds)
    except TimeoutError:
        if isinstance(awaitable, asyncio.Task) and not awaitable.done():
            awaitable.cancel()
        latency_ms = int((time.monotonic() - started_at) * 1000)
        return CollectorResult(
            name=name,
            ok=False,
            error=f"{name} collector timed out after {timeout_seconds:.1f}s",
            latency_ms=latency_ms,
            optional=optional,
        )
    except Exception as exc:  # noqa: BLE001
        latency_ms = int((time.monotonic() - started_at) * 1000)
        return CollectorResult(
            name=name,
            ok=False,
            error=_format_error(exc),
            latency_ms=latency_ms,
            optional=optional,
        )
    latency_ms = int((time.monotonic() - started_at) * 1000)
    return _normalize_collected_value(name, value, latency_ms, optional)


def create_snapshot_tasks(client: httpx.AsyncClient, deps: SnapshotDependencies) -> SnapshotTasks:
    return SnapshotTasks(
        health=asyncio.create_task(deps.health()),
        daemon_status=asyncio.create_task(daemon_status(client, deps.daemon_url, deps.get_json)),
        daemon_state=asyncio.create_task(full_state(client, deps.daemon_url, deps.get_json)),
        media=asyncio.create_task(media_status(client, deps.daemon_url, deps.get_json)),
        camera=asyncio.create_task(deps.camera_catalog(client)),
        moves=asyncio.create_task(deps.move_catalog(client)),
        look=asyncio.create_task(deps.look_status_payload(client)),
        apps=asyncio.create_task(deps.app_catalog(client)),
        bluetooth=asyncio.create_task(deps.bluetooth_status()),
        bluetooth_devices=asyncio.create_task(deps.bluetooth_devices()),
        audio_routes=asyncio.create_task(deps.audio_routes()),
        audio_mixer=asyncio.create_task(official_audio_mixer_status()),
        testbench=asyncio.create_task(testbench_connection_status(client, deps.testbench_url, deps.get_json)),
        testbench_daemon=asyncio.create_task(testbench_daemon_status(client, deps.testbench_url, deps.get_json)),
        testbench_status=asyncio.create_task(testbench_status(client, deps.testbench_url, deps.get_json)),
        testbench_robot_info=asyncio.create_task(robot_info(client, deps.testbench_url, deps.get_json)),
        testbench_camera_list=asyncio.create_task(testbench_camera_list(client, deps.testbench_url, deps.get_json)),
        testbench_audio_list=asyncio.create_task(testbench_audio_list(client, deps.testbench_url, deps.get_json)),
        testbench_rotation=asyncio.create_task(last_rotation_result(client, deps.testbench_url, deps.get_json)),
        testbench_motor_serial=asyncio.create_task(motor_serial_info(client, deps.testbench_url, deps.get_json)),
        testbench_motor_presets=asyncio.create_task(motor_presets(client, deps.testbench_url, deps.get_json)),
        continuous=asyncio.create_task(continuous_move_status(client, deps.testbench_url, deps.get_json)),
        motors=asyncio.create_task(testbench_motor_status(client, deps.testbench_url, deps.get_json)),
        daemon_motors=asyncio.create_task(daemon_motors_status(client, deps.daemon_url, deps.get_json)),
        daemon_app_lock=asyncio.create_task(robot_app_lock_status(client, deps.daemon_url, deps.get_json)),
        daemon_output_volume=asyncio.create_task(output_volume(client, deps.daemon_url, deps.get_json)),
        daemon_microphone_volume=asyncio.create_task(microphone_volume(client, deps.daemon_url, deps.get_json)),
    )


def _payload_or_diagnostic(result: CollectorResult) -> Any:
    return result.payload if result.ok else result.diagnostic()


async def collect_snapshot_data(
    tasks: SnapshotTasks,
    *,
    timeout_seconds: float = DEFAULT_COLLECTOR_TIMEOUT_SECONDS,
) -> SnapshotCollectedData:
    specs: tuple[tuple[str, asyncio.Task[Any], bool], ...] = (
        ("agent", tasks.health, False),
        ("daemon_status", tasks.daemon_status, False),
        ("daemon_state", tasks.daemon_state, False),
        ("media", tasks.media, True),
        ("camera", tasks.camera, True),
        ("moves", tasks.moves, True),
        ("look", tasks.look, True),
        ("apps", tasks.apps, True),
        ("bluetooth", tasks.bluetooth, True),
        ("bluetooth_devices", tasks.bluetooth_devices, True),
        ("audio_routes", tasks.audio_routes, True),
        ("audio_mixer", tasks.audio_mixer, True),
        ("testbench", tasks.testbench, True),
        ("testbench_daemon", tasks.testbench_daemon, True),
        ("testbench_status", tasks.testbench_status, True),
        ("testbench_robot_info", tasks.testbench_robot_info, True),
        ("testbench_camera_list", tasks.testbench_camera_list, True),
        ("testbench_audio_list", tasks.testbench_audio_list, True),
        ("testbench_rotation", tasks.testbench_rotation, True),
        ("testbench_motor_serial", tasks.testbench_motor_serial, True),
        ("testbench_motor_presets", tasks.testbench_motor_presets, True),
        ("continuous", tasks.continuous, True),
        ("motors", tasks.motors, True),
        ("daemon_motors", tasks.daemon_motors, False),
        ("daemon_app_lock", tasks.daemon_app_lock, True),
        ("daemon_output_volume", tasks.daemon_output_volume, True),
        ("daemon_microphone_volume", tasks.daemon_microphone_volume, True),
    )
    collected = await asyncio.gather(
        *(
            safe_collect(name, task, timeout_seconds=timeout_seconds, optional=optional)
            for name, task, optional in specs
        )
    )
    results = {result.name: result for result in collected}
    agent_result = results["agent"]
    daemon_status_result = results["daemon_status"]
    daemon_state_result = results["daemon_state"]
    media_result = results["media"]
    camera_result = results["camera"]
    moves_result = results["moves"]
    look_result = results["look"]
    apps_result = results["apps"]
    bluetooth_result = results["bluetooth"]
    bluetooth_devices_result = results["bluetooth_devices"]
    audio_routes_result = results["audio_routes"]
    audio_mixer_result = results["audio_mixer"]
    testbench_result = results["testbench"]
    testbench_daemon_result = results["testbench_daemon"]
    testbench_status_result = results["testbench_status"]
    testbench_robot_info_result = results["testbench_robot_info"]
    testbench_camera_list_result = results["testbench_camera_list"]
    testbench_audio_list_result = results["testbench_audio_list"]
    testbench_rotation_result = results["testbench_rotation"]
    testbench_motor_serial_result = results["testbench_motor_serial"]
    testbench_motor_presets_result = results["testbench_motor_presets"]
    continuous_result = results["continuous"]
    motors_result = results["motors"]
    daemon_motors_result = results["daemon_motors"]
    daemon_app_lock_result = results["daemon_app_lock"]
    daemon_output_volume_result = results["daemon_output_volume"]
    daemon_microphone_volume_result = results["daemon_microphone_volume"]
    return SnapshotCollectedData(
        agent=_payload_or_diagnostic(agent_result),
        daemon_ok=daemon_status_result.ok,
        daemon_status_payload=_payload_or_diagnostic(daemon_status_result),
        daemon_state=daemon_state_result.payload if daemon_state_result.ok else {},
        media=_payload_or_diagnostic(media_result),
        camera=_payload_or_diagnostic(camera_result),
        moves=_payload_or_diagnostic(moves_result),
        look=_payload_or_diagnostic(look_result),
        apps=_payload_or_diagnostic(apps_result),
        bluetooth=_payload_or_diagnostic(bluetooth_result),
        bluetooth_devices_payload=_payload_or_diagnostic(bluetooth_devices_result),
        audio=_payload_or_diagnostic(audio_routes_result),
        audio_mixer=_payload_or_diagnostic(audio_mixer_result),
        testbench_ok=testbench_result.ok,
        testbench=_payload_or_diagnostic(testbench_result),
        testbench_daemon_ok=testbench_daemon_result.ok,
        testbench_daemon=_payload_or_diagnostic(testbench_daemon_result),
        testbench_status_ok=testbench_status_result.ok,
        testbench_status_payload=_payload_or_diagnostic(testbench_status_result),
        testbench_robot_info_ok=testbench_robot_info_result.ok,
        testbench_robot_info=_payload_or_diagnostic(testbench_robot_info_result),
        testbench_camera_list_ok=testbench_camera_list_result.ok,
        testbench_camera_list_payload=_payload_or_diagnostic(testbench_camera_list_result),
        testbench_audio_list_ok=testbench_audio_list_result.ok,
        testbench_audio_list_payload=_payload_or_diagnostic(testbench_audio_list_result),
        testbench_rotation_ok=testbench_rotation_result.ok,
        testbench_rotation=_payload_or_diagnostic(testbench_rotation_result),
        testbench_motor_serial_ok=testbench_motor_serial_result.ok,
        testbench_motor_serial=_payload_or_diagnostic(testbench_motor_serial_result),
        testbench_motor_presets_ok=testbench_motor_presets_result.ok,
        testbench_motor_presets=_payload_or_diagnostic(testbench_motor_presets_result),
        continuous_ok=continuous_result.ok,
        continuous=_payload_or_diagnostic(continuous_result),
        motors_ok=motors_result.ok,
        motors=_payload_or_diagnostic(motors_result),
        daemon_motors_ok=daemon_motors_result.ok,
        daemon_motors=_payload_or_diagnostic(daemon_motors_result),
        daemon_app_lock_ok=daemon_app_lock_result.ok,
        daemon_app_lock=_payload_or_diagnostic(daemon_app_lock_result),
        daemon_output_volume_ok=daemon_output_volume_result.ok,
        daemon_output_volume=_payload_or_diagnostic(daemon_output_volume_result),
        daemon_microphone_volume_ok=daemon_microphone_volume_result.ok,
        daemon_microphone_volume=_payload_or_diagnostic(daemon_microphone_volume_result),
        collector_diagnostics={result.name: result.diagnostic() for result in collected},
    )
