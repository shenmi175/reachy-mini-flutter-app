from __future__ import annotations

import asyncio
import time
from dataclasses import dataclass, field
from math import pi
from typing import Any

import httpx
from fastapi import HTTPException

from ..clients.daemon import (
    current_app_status,
    goto_target,
    look_state,
    motors_status,
    robot_app_lock_status,
    running_moves,
    set_motors_mode,
    stop_move,
)
from .command_model import JsonGetter, JsonPoster, RuntimeModeGetter
from .look_model import ErrorFormatter

BODY_DELTA = 8.0 * pi / 180.0
HEAD_YAW_DELTA = 8.0 * pi / 180.0
HEAD_PITCH_DELTA = 6.0 * pi / 180.0
ANTENNA_DELTA = 10.0 * pi / 180.0
BODY_LIMIT = 150.0 * pi / 180.0
HEAD_PITCH_LIMIT = 35.0 * pi / 180.0
HEAD_BODY_DELTA_LIMIT = 55.0 * pi / 180.0
ANTENNA_LIMIT = 3.0
ANTENNA_BASELINE_TOLERANCE = 0.08
STATE_QUERY = (
    "/api/state/full?with_control_mode=true&with_head_pose=true"
    "&with_body_yaw=true&with_antenna_positions=true"
)


@dataclass
class MotorSelfTestRuntime:
    lock: asyncio.Lock = field(default_factory=asyncio.Lock)
    cancel_event: asyncio.Event | None = None
    active: bool = False
    current_move_uuid: str | None = None
    started_at: float | None = None


@dataclass(frozen=True)
class MotorSelfTestDependencies:
    daemon_url: str
    get_json: JsonGetter
    post_json: JsonPoster
    runtime_mode: RuntimeModeGetter
    error_formatter: ErrorFormatter
    sleep: Any = asyncio.sleep
    poll_interval: float = 0.05
    move_timeout_margin: float = 2.0


def _error(code: str, message: str, **details: Any) -> dict[str, Any]:
    return {
        "code": code,
        "message": message,
        "severity": "error",
        **details,
    }


def _raise(status_code: int, code: str, message: str, **details: Any) -> None:
    raise HTTPException(status_code=status_code, detail=_error(code, message, **details))


def _record(value: Any) -> dict[str, Any]:
    return value if isinstance(value, dict) else {}


def _number(value: Any) -> float | None:
    if isinstance(value, (int, float)) and float(value) == float(value):
        return float(value)
    return None


def _current_app_name(value: Any) -> str:
    data = _record(value)
    info = _record(data.get("info"))
    for key in ("name", "app_name"):
        candidate = data.get(key) or info.get(key)
        if isinstance(candidate, str) and candidate.strip():
            return candidate.strip()
    return ""


def _move_ids(value: Any) -> set[str]:
    items = value if isinstance(value, list) else []
    ids: set[str] = set()
    for item in items:
        candidate = item if isinstance(item, str) else _record(item).get("uuid")
        if candidate is not None:
            ids.add(str(candidate))
    return ids


def _move_uuid(value: Any) -> str | None:
    candidate = _record(value).get("uuid")
    return str(candidate) if candidate else None


def _clamp(value: float, low: float, high: float) -> float:
    return max(low, min(high, value))


def _pose_from_state(value: Any) -> dict[str, float] | None:
    pose = _record(_record(value).get("head_pose"))
    fields = {key: _number(pose.get(key)) for key in ("x", "y", "z", "roll", "pitch", "yaw")}
    if any(item is None for item in fields.values()):
        return None
    return {key: float(item) for key, item in fields.items() if item is not None}


def _antennas_from_state(value: Any) -> list[float] | None:
    antennas = _record(value).get("antennas_position")
    if not isinstance(antennas, list) or len(antennas) < 2:
        return None
    parsed = [_number(antennas[0]), _number(antennas[1])]
    if any(item is None for item in parsed):
        return None
    return [float(parsed[0]), float(parsed[1])]  # type: ignore[arg-type]


def _inward_antenna(value: float) -> float:
    target = value - ANTENNA_DELTA if value >= 0 else value + ANTENNA_DELTA
    return _clamp(target, -ANTENNA_LIMIT, ANTENNA_LIMIT)


async def _require_ok(ok: bool, value: Any, deps: MotorSelfTestDependencies, code: str, message: str) -> Any:
    if not ok:
        _raise(502, code, message, upstream=deps.error_formatter(value))
    return value


async def _preflight(
    client: httpx.AsyncClient,
    runtime: MotorSelfTestRuntime,
    deps: MotorSelfTestDependencies,
) -> tuple[str, dict[str, Any]]:
    mode = await deps.runtime_mode()
    if mode == "deep_standby":
        _raise(409, "motor_self_test_blocked", "Motor self-test is disabled during deep standby", reason="deep_standby")
    if mode == "daemon_unreachable":
        _raise(503, "motor_self_test_state_unavailable", "Reachy daemon is unreachable")

    motors_ok, motors = await motors_status(client, deps.daemon_url, deps.get_json)
    await _require_ok(motors_ok, motors, deps, "motor_self_test_state_unavailable", "Motor mode is unavailable")
    original_mode = str(_record(motors).get("mode") or "")
    if original_mode not in {"enabled", "disabled"}:
        _raise(409, "motor_self_test_blocked", f"Unsupported motor mode: {original_mode or 'unknown'}", reason="motor_mode")

    app_ok, app = await current_app_status(client, deps.daemon_url, deps.get_json)
    await _require_ok(app_ok, app, deps, "motor_self_test_state_unavailable", "Current App state is unavailable")
    app_name = _current_app_name(app)
    if app_name:
        _raise(409, "motor_self_test_blocked", f"Official App is controlling the robot: {app_name}", reason="active_app", app=app_name)

    lock_ok, lock = await robot_app_lock_status(client, deps.daemon_url, deps.get_json)
    await _require_ok(lock_ok, lock, deps, "motor_self_test_state_unavailable", "Robot control lock is unavailable")
    lock_record = _record(lock)
    if str(lock_record.get("state") or "free").lower() != "free":
        _raise(
            409,
            "motor_self_test_blocked",
            "Robot control is locked",
            reason="control_lock",
            holder=lock_record.get("holder_name"),
        )

    moves_ok, moves = await running_moves(client, deps.daemon_url, deps.get_json)
    await _require_ok(moves_ok, moves, deps, "motor_self_test_state_unavailable", "Running move state is unavailable")
    if _move_ids(moves):
        _raise(409, "motor_self_test_blocked", "Another robot move is already running", reason="running_move")

    if runtime.cancel_event is not None and runtime.cancel_event.is_set():
        _raise(409, "motor_self_test_cancelled", "Motor self-test was cancelled")
    return original_mode, _record(motors)


async def _read_baseline(client: httpx.AsyncClient, deps: MotorSelfTestDependencies) -> dict[str, Any]:
    state_ok, state = await look_state(client, deps.daemon_url, STATE_QUERY, deps.get_json)
    await _require_ok(state_ok, state, deps, "motor_self_test_state_unavailable", "Robot pose is unavailable")
    record = _record(state)
    pose = _pose_from_state(record)
    body_yaw = _number(record.get("body_yaw"))
    antennas = _antennas_from_state(record)
    if pose is None or body_yaw is None or antennas is None:
        _raise(503, "motor_self_test_state_unavailable", "Robot pose payload is incomplete")
    if any(abs(value) > ANTENNA_LIMIT + ANTENNA_BASELINE_TOLERANCE for value in antennas):
        _raise(409, "motor_self_test_blocked", "Antenna baseline is outside the safe self-test range", reason="antenna_baseline")
    return {
        "head_pose": pose,
        "body_yaw": body_yaw,
        "antennas": antennas,
    }


def _targets(baseline: dict[str, Any]) -> list[tuple[str, dict[str, Any]]]:
    pose = dict(baseline["head_pose"])
    body = float(baseline["body_yaw"])
    antennas = list(baseline["antennas"])
    body_positive = _clamp(body + BODY_DELTA, -BODY_LIMIT, BODY_LIMIT)
    body_negative = _clamp(body - BODY_DELTA, -BODY_LIMIT, BODY_LIMIT)
    yaw_low = max(-pi, body - HEAD_BODY_DELTA_LIMIT)
    yaw_high = min(pi, body + HEAD_BODY_DELTA_LIMIT)
    yaw_positive = _clamp(float(pose["yaw"]) + HEAD_YAW_DELTA, yaw_low, yaw_high)
    yaw_negative = _clamp(float(pose["yaw"]) - HEAD_YAW_DELTA, yaw_low, yaw_high)
    pitch_positive = _clamp(float(pose["pitch"]) + HEAD_PITCH_DELTA, -HEAD_PITCH_LIMIT, HEAD_PITCH_LIMIT)
    pitch_negative = _clamp(float(pose["pitch"]) - HEAD_PITCH_DELTA, -HEAD_PITCH_LIMIT, HEAD_PITCH_LIMIT)

    def head(**changes: float) -> dict[str, float]:
        target = dict(pose)
        target.update(changes)
        return target

    right_target = [antennas[0], antennas[1]]
    right_target[0] = _inward_antenna(float(antennas[0]))
    left_target = [antennas[0], antennas[1]]
    left_target[1] = _inward_antenna(float(antennas[1]))
    return [
        ("body_right", {"body_yaw": body_positive, "duration": 0.45}),
        ("body_left", {"body_yaw": body_negative, "duration": 0.45}),
        ("body_center", {"body_yaw": body, "duration": 0.45}),
        ("head_right", {"head_pose": head(yaw=yaw_positive), "duration": 0.35}),
        ("head_left", {"head_pose": head(yaw=yaw_negative), "duration": 0.35}),
        ("head_up", {"head_pose": head(pitch=pitch_positive), "duration": 0.35}),
        ("head_down", {"head_pose": head(pitch=pitch_negative), "duration": 0.35}),
        ("head_center", {"head_pose": pose, "duration": 0.35}),
        ("right_antenna", {"antennas": right_target, "duration": 0.30}),
        ("right_antenna_center", {"antennas": antennas, "duration": 0.30}),
        ("left_antenna", {"antennas": left_target, "duration": 0.30}),
        ("left_antenna_center", {"antennas": antennas, "duration": 0.30}),
    ]


def _goto_payload(target: dict[str, Any]) -> dict[str, Any]:
    return {
        **({"head_pose": target["head_pose"]} if "head_pose" in target else {}),
        **({"antennas": target["antennas"]} if "antennas" in target else {}),
        **({"body_yaw": target["body_yaw"]} if "body_yaw" in target else {}),
        "duration": target["duration"],
        "interpolation": "minjerk",
    }


async def _check_cancelled(runtime: MotorSelfTestRuntime) -> None:
    if runtime.cancel_event is not None and runtime.cancel_event.is_set():
        _raise(409, "motor_self_test_cancelled", "Motor self-test was cancelled")


async def _execute_target(
    client: httpx.AsyncClient,
    runtime: MotorSelfTestRuntime,
    deps: MotorSelfTestDependencies,
    name: str,
    target: dict[str, Any],
) -> dict[str, Any]:
    await _check_cancelled(runtime)
    payload = _goto_payload(target)
    ok, response = await goto_target(client, deps.daemon_url, payload, deps.post_json)
    if not ok:
        _raise(502, "motor_self_test_move_failed", f"Motion step failed: {name}", step=name, upstream=deps.error_formatter(response))
    move_uuid = _move_uuid(response)
    if move_uuid is None:
        _raise(502, "motor_self_test_move_failed", f"Motion step returned no UUID: {name}", step=name)
    runtime.current_move_uuid = move_uuid
    deadline = time.monotonic() + float(target["duration"]) + deps.move_timeout_margin
    try:
        while True:
            await _check_cancelled(runtime)
            running_ok, running = await running_moves(client, deps.daemon_url, deps.get_json)
            if not running_ok:
                _raise(502, "motor_self_test_move_failed", f"Cannot observe motion step: {name}", step=name, upstream=deps.error_formatter(running))
            if move_uuid not in _move_ids(running):
                return {"name": name, "uuid": move_uuid, "target": payload}
            if time.monotonic() >= deadline:
                await stop_move(client, deps.daemon_url, move_uuid, deps.post_json)
                _raise(502, "motor_self_test_move_failed", f"Motion step timed out: {name}", step=name)
            await deps.sleep(deps.poll_interval)
    finally:
        if runtime.current_move_uuid == move_uuid:
            runtime.current_move_uuid = None


async def _set_motor_mode(
    client: httpx.AsyncClient,
    deps: MotorSelfTestDependencies,
    mode: str,
) -> None:
    ok, response = await set_motors_mode(client, deps.daemon_url, mode, deps.post_json)
    if not ok:
        _raise(502, "motor_self_test_cleanup_failed", f"Failed to set motor mode to {mode}", upstream=deps.error_formatter(response))


async def _restore_pose(
    client: httpx.AsyncClient,
    runtime: MotorSelfTestRuntime,
    deps: MotorSelfTestDependencies,
    baseline: dict[str, Any],
) -> dict[str, Any]:
    return await _execute_target(
        client,
        runtime,
        deps,
        "restore_pose",
        {
            "head_pose": baseline["head_pose"],
            "body_yaw": baseline["body_yaw"],
            "antennas": baseline["antennas"],
            "duration": 0.50,
        },
    )


async def run_motor_self_test(
    client: httpx.AsyncClient,
    runtime: MotorSelfTestRuntime,
    deps: MotorSelfTestDependencies,
) -> dict[str, Any]:
    if runtime.active or runtime.lock.locked():
        _raise(409, "motor_self_test_busy", "A motor self-test is already running")
    async with runtime.lock:
        runtime.active = True
        runtime.cancel_event = asyncio.Event()
        runtime.started_at = time.monotonic()
        original_mode: str | None = None
        baseline: dict[str, Any] | None = None
        self_test_started = False
        steps: list[dict[str, Any]] = []
        try:
            original_mode, _ = await _preflight(client, runtime, deps)
            self_test_started = True
            if original_mode == "disabled":
                await _set_motor_mode(client, deps, "enabled")
            baseline = await _read_baseline(client, deps)
            for name, target in _targets(baseline):
                steps.append(await _execute_target(client, runtime, deps, name, target))
            steps.append(await _restore_pose(client, runtime, deps, baseline))
            if original_mode == "disabled":
                await _set_motor_mode(client, deps, "disabled")
            return {
                "ok": True,
                "steps": steps,
                "restored": {"pose": True, "motorMode": original_mode},
                "durationMs": int((time.monotonic() - (runtime.started_at or time.monotonic())) * 1000),
            }
        except HTTPException as exc:
            code = _record(exc.detail).get("code")
            cleanup_errors: list[str] = []
            cancelled = code == "motor_self_test_cancelled"
            if baseline is not None and not cancelled:
                try:
                    await _restore_pose(client, runtime, deps, baseline)
                except HTTPException as cleanup_exc:
                    cleanup_errors.append(str(cleanup_exc.detail))
            if self_test_started:
                try:
                    await _set_motor_mode(client, deps, "disabled")
                except HTTPException as cleanup_exc:
                    cleanup_errors.append(str(cleanup_exc.detail))
            if cleanup_errors:
                _raise(
                    502,
                    "motor_self_test_cleanup_failed",
                    "Motor self-test failed and cleanup was incomplete",
                    cause=exc.detail,
                    cleanupErrors=cleanup_errors,
                )
            raise
        finally:
            runtime.active = False
            runtime.cancel_event = None
            runtime.current_move_uuid = None
            runtime.started_at = None


async def cancel_motor_self_test(
    client: httpx.AsyncClient,
    runtime: MotorSelfTestRuntime,
    deps: MotorSelfTestDependencies,
    reason: str,
) -> dict[str, Any]:
    if not runtime.active and runtime.cancel_event is None and runtime.current_move_uuid is None:
        return {
            "ok": True,
            "active": False,
            "reason": reason,
            "stoppedUuid": None,
            "motorMode": None,
        }
    if runtime.cancel_event is not None:
        runtime.cancel_event.set()
    stopped_uuid = runtime.current_move_uuid
    stop_payload: Any = None
    if stopped_uuid:
        _, stop_payload = await stop_move(client, deps.daemon_url, stopped_uuid, deps.post_json)
    disable_ok, disable_payload = await set_motors_mode(client, deps.daemon_url, "disabled", deps.post_json)
    return {
        "ok": disable_ok,
        "active": runtime.active,
        "reason": reason,
        "stoppedUuid": stopped_uuid,
        "stop": stop_payload,
        "motorMode": "disabled" if disable_ok else None,
        "disable": disable_payload,
    }
