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
        moves=asyncio.create_task(deps.move_catalog(client)),
        look=asyncio.create_task(deps.look_status_payload(client)),
        apps=asyncio.create_task(deps.app_catalog(client)),
        bluetooth=asyncio.create_task(deps.bluetooth_status()),
        bluetooth_devices=asyncio.create_task(deps.bluetooth_devices()),
        audio_routes=asyncio.create_task(deps.audio_routes()),
        audio_mixer=asyncio.create_task(official_audio_mixer_status()),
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
        ("moves", tasks.moves, True),
        ("look", tasks.look, True),
        ("apps", tasks.apps, True),
        ("bluetooth", tasks.bluetooth, True),
        ("bluetooth_devices", tasks.bluetooth_devices, True),
        ("audio_routes", tasks.audio_routes, True),
        ("audio_mixer", tasks.audio_mixer, True),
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
    moves_result = results["moves"]
    look_result = results["look"]
    apps_result = results["apps"]
    bluetooth_result = results["bluetooth"]
    bluetooth_devices_result = results["bluetooth_devices"]
    audio_routes_result = results["audio_routes"]
    audio_mixer_result = results["audio_mixer"]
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
        moves=_payload_or_diagnostic(moves_result),
        look=_payload_or_diagnostic(look_result),
        apps=_payload_or_diagnostic(apps_result),
        bluetooth=_payload_or_diagnostic(bluetooth_result),
        bluetooth_devices_payload=_payload_or_diagnostic(bluetooth_devices_result),
        audio=_payload_or_diagnostic(audio_routes_result),
        audio_mixer=_payload_or_diagnostic(audio_mixer_result),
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
