from __future__ import annotations

import asyncio
import time
from typing import Any

import httpx
from fastapi import HTTPException

from ..clients.daemon import look_state, set_move_target
from .look_model import (
    ErrorFormatter,
    JsonGetter,
    JsonPoster,
    LookRuntime,
    LookSettings,
    RuntimeModeProvider,
    look_settings_or_default,
)
from .look_static import (
    look_daemon_payload,
    look_error,
    look_mode_target,
    look_modes_catalog,
    normalize_look_state,
    now_ms,
)


async def look_status_payload(
    runtime: LookRuntime,
    daemon_url: str,
    get_json: JsonGetter,
    error_formatter: ErrorFormatter,
    client: httpx.AsyncClient | None = None,
    settings: LookSettings | None = None,
) -> dict[str, Any]:
    resolved = look_settings_or_default(settings)
    own_client = client is None
    if own_client:
        client = httpx.AsyncClient(timeout=resolved.timeout)
    assert client is not None
    try:
        state_ok, state = await look_state(client, daemon_url, resolved.state_query, get_json)
    finally:
        if own_client:
            await client.aclose()
    errors = [] if state_ok else [look_error("state_unavailable", error_formatter(state), state)]
    active_mode = runtime.active_mode
    return {
        "available": state_ok,
        "target": runtime.target,
        "state": normalize_look_state(state if state_ok else {}),
        "activeMode": active_mode,
        "mode": {
            "id": active_mode,
            "speed": runtime.mode_speed,
            "amplitude": runtime.mode_amplitude,
            "startedAt": int((runtime.mode_started_at or 0) * 1000) or None,
        } if active_mode else None,
        "modes": look_modes_catalog(),
        "limits": resolved.target_limits,
        "rateHz": resolved.mode_hz,
        "lastSentAt": int((runtime.last_sent_at or 0) * 1000) or None,
        "lastSource": runtime.last_source,
        "sentCount": runtime.sent_count,
        "lastError": runtime.last_error,
        "errors": errors,
        "timestamp": now_ms(),
    }


async def require_look_ready(
    client: httpx.AsyncClient,
    daemon_url: str,
    runtime_mode: RuntimeModeProvider,
    get_json: JsonGetter,
    error_formatter: ErrorFormatter,
    settings: LookSettings | None = None,
) -> dict[str, Any]:
    resolved = look_settings_or_default(settings)
    mode = await runtime_mode()
    if mode == "deep_standby":
        raise HTTPException(status_code=409, detail=look_error("deep_standby", "Look control is disabled during deep standby"))
    if mode == "daemon_unreachable":
        raise HTTPException(status_code=503, detail=look_error("daemon_unreachable", "Reachy daemon is unreachable"))
    state_ok, state = await look_state(client, daemon_url, resolved.state_query, get_json)
    if not state_ok:
        raise HTTPException(status_code=503, detail=look_error("state_unavailable", error_formatter(state), state))
    root = state if isinstance(state, dict) else {}
    control_mode = root.get("control_mode")
    if control_mode != "enabled":
        raise HTTPException(status_code=409, detail=look_error("motors_not_enabled", f"Motor control mode must be enabled, got {control_mode or 'unknown'}"))
    return root


def record_look_success(runtime: LookRuntime, target: dict[str, float], source: str) -> None:
    runtime.target = target
    runtime.last_source = source
    runtime.last_sent_at = time.time()
    runtime.sent_count += 1
    runtime.last_error = None


async def send_look_target(
    client: httpx.AsyncClient,
    runtime: LookRuntime,
    daemon_url: str,
    target: dict[str, float],
    source: str,
    get_json: JsonGetter,
    post_json: JsonPoster,
    runtime_mode: RuntimeModeProvider,
    error_formatter: ErrorFormatter,
    check_ready: bool = True,
    settings: LookSettings | None = None,
) -> dict[str, Any]:
    if check_ready:
        await require_look_ready(client, daemon_url, runtime_mode, get_json, error_formatter, settings)
    payload = look_daemon_payload(target)
    ok, data = await set_move_target(client, daemon_url, payload, post_json)
    if not ok:
        error = look_error("set_target_failed", error_formatter(data) or "daemon set_target failed", data)
        runtime.last_error = error
        raise HTTPException(status_code=502, detail=error)
    record_look_success(runtime, target, source)
    return {"ok": True, "target": target, "daemon": data, "timestamp": now_ms()}


async def look_mode_loop(
    runtime: LookRuntime,
    daemon_url: str,
    mode: str,
    token: str,
    amplitude: float,
    speed: float,
    get_json: JsonGetter,
    post_json: JsonPoster,
    runtime_mode: RuntimeModeProvider,
    error_formatter: ErrorFormatter,
    settings: LookSettings | None = None,
) -> None:
    resolved = look_settings_or_default(settings)
    started = time.monotonic()
    interval = max(0.04, 1.0 / max(1.0, resolved.mode_hz))
    async with httpx.AsyncClient(timeout=resolved.timeout) as client:
        try:
            while runtime.mode_token == token:
                target = look_mode_target(mode, time.monotonic() - started, amplitude, speed, resolved)
                try:
                    await send_look_target(client, runtime, daemon_url, target, f"mode:{mode}", get_json, post_json, runtime_mode, error_formatter, check_ready=False, settings=resolved)
                except HTTPException as exc:
                    detail = exc.detail if isinstance(exc.detail, dict) else look_error("mode_failed", str(exc.detail))
                    runtime.last_error = detail
                    break
                await asyncio.sleep(interval)
        except asyncio.CancelledError:
            raise
        finally:
            if runtime.mode_token == token:
                runtime.active_mode = None
                runtime.mode_started_at = None
                runtime.mode_token = None
                runtime.task = None


async def stop_look_mode(runtime: LookRuntime, reason: str = "stopped") -> dict[str, Any]:
    task = runtime.task
    stopped_mode = runtime.active_mode
    runtime.active_mode = None
    runtime.mode_started_at = None
    runtime.mode_token = None
    runtime.task = None
    if task and not task.done() and task is not asyncio.current_task():
        task.cancel()
        try:
            await task
        except asyncio.CancelledError:
            pass
    return {"ok": True, "stoppedMode": stopped_mode, "reason": reason, "timestamp": now_ms()}


async def start_look_mode(
    runtime: LookRuntime,
    daemon_url: str,
    mode: str,
    amplitude: float,
    speed: float,
    get_json: JsonGetter,
    post_json: JsonPoster,
    runtime_mode: RuntimeModeProvider,
    error_formatter: ErrorFormatter,
    settings: LookSettings | None = None,
) -> dict[str, Any]:
    resolved = look_settings_or_default(settings)
    if mode not in resolved.mode_ids:
        raise HTTPException(status_code=404, detail=look_error("unknown_mode", f"Unknown look mode: {mode}"))
    async with httpx.AsyncClient(timeout=resolved.timeout) as client:
        await require_look_ready(client, daemon_url, runtime_mode, get_json, error_formatter, resolved)
    await stop_look_mode(runtime, "mode_replace")
    token = f"{mode}:{time.time_ns()}"
    runtime.active_mode = mode
    runtime.mode_started_at = time.time()
    runtime.mode_token = token
    runtime.mode_speed = speed
    runtime.mode_amplitude = amplitude
    runtime.last_error = None
    runtime.task = asyncio.create_task(look_mode_loop(runtime, daemon_url, mode, token, amplitude, speed, get_json, post_json, runtime_mode, error_formatter, resolved))
    return {"ok": True, "mode": {"id": mode, "speed": speed, "amplitude": amplitude}, "timestamp": now_ms()}
