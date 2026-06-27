from __future__ import annotations

import time
from math import cos, pi, sin
from typing import Any

from fastapi import HTTPException

from .look_model import LookSettings, look_settings_or_default


def now_ms() -> int:
    return int(time.time() * 1000)


def neutral_look_target() -> dict[str, float]:
    return {"yaw": 0.0, "pitch": 0.0, "roll": 0.0, "bodyYaw": 0.0, "antenna": 0.0}


def clamp_float(value: Any, low: float, high: float) -> float:
    try:
        numeric = float(value)
    except (TypeError, ValueError):
        numeric = 0.0
    if numeric != numeric:  # NaN
        numeric = 0.0
    return max(low, min(high, numeric))


def clamp_look_target(raw: dict[str, Any], settings: LookSettings | None = None) -> dict[str, float]:
    resolved = look_settings_or_default(settings)
    return {
        key: clamp_float(raw.get(key), limits[0], limits[1])
        for key, limits in resolved.target_limits.items()
    }


def look_target_from_mapping(data: dict[str, Any], settings: LookSettings | None = None) -> dict[str, float]:
    return clamp_look_target(data, settings)


def look_daemon_payload(target: dict[str, float]) -> dict[str, Any]:
    antenna = target["antenna"]
    return {
        "target_head_pose": {
            "x": 0.0,
            "y": 0.0,
            "z": 0.0,
            "roll": target["roll"],
            "pitch": target["pitch"],
            "yaw": target["yaw"],
        },
        "target_body_yaw": target["bodyYaw"],
        "target_antennas": [antenna, -antenna],
    }


def look_error(code: str, message: str, payload: Any | None = None) -> dict[str, Any]:
    error: dict[str, Any] = {"code": code, "message": message, "severity": "error"}
    if payload is not None:
        error["payload"] = payload
    return error


def look_modes_catalog() -> list[dict[str, Any]]:
    return [
        {"id": "sway", "label": "Sway", "description": "Gentle side-to-side body and head sway."},
        {"id": "nod", "label": "Nod", "description": "Slow vertical head nod."},
        {"id": "circle", "label": "Circle", "description": "Circular gaze path."},
        {"id": "breathe", "label": "Breathe", "description": "Subtle breathing motion with antenna movement."},
        {"id": "figure8", "label": "Figure 8", "description": "Eight-shaped gaze path."},
        {"id": "lookAround", "label": "Look Around", "description": "Exploratory idle glance pattern."},
    ]


def read_body_yaw(value: Any) -> float | None:
    if isinstance(value, (int, float)):
        return float(value)
    if isinstance(value, dict):
        for key in ("bodyYaw", "body_yaw", "target_body_yaw"):
            if isinstance(value.get(key), (int, float)):
                return float(value[key])
    return None


def read_antenna_scalar(value: Any) -> float | None:
    if isinstance(value, (int, float)):
        return float(value)
    if isinstance(value, list) and len(value) >= 2:
        left = value[0] if isinstance(value[0], (int, float)) else 0.0
        right = value[1] if isinstance(value[1], (int, float)) else 0.0
        return (float(left) - float(right)) / 2.0
    return None


def look_pose_from_state(value: Any) -> dict[str, float | None]:
    pose = value if isinstance(value, dict) else {}
    return {
        "yaw": pose.get("yaw") if isinstance(pose.get("yaw"), (int, float)) else None,
        "pitch": pose.get("pitch") if isinstance(pose.get("pitch"), (int, float)) else None,
        "roll": pose.get("roll") if isinstance(pose.get("roll"), (int, float)) else None,
        "bodyYaw": read_body_yaw(value),
        "antenna": None,
    }


def normalize_look_state(state: Any) -> dict[str, Any]:
    root = state if isinstance(state, dict) else {}
    present = look_pose_from_state(root.get("head_pose") or root.get("head") or {})
    present["bodyYaw"] = read_body_yaw(root.get("body_yaw"))
    present["antenna"] = read_antenna_scalar(root.get("antennas_position"))
    target = look_pose_from_state(root.get("target_head_pose") or {})
    target["bodyYaw"] = read_body_yaw(root.get("target_body_yaw"))
    target["antenna"] = read_antenna_scalar(root.get("target_antennas") or root.get("target_antenna_positions"))
    return {
        "controlMode": root.get("control_mode"),
        "present": present,
        "daemonTarget": target,
        "timestamp": root.get("timestamp"),
    }


def look_mode_target(mode: str, elapsed: float, amplitude: float = 1.0, speed: float = 1.0, settings: LookSettings | None = None) -> dict[str, float]:
    target = neutral_look_target()
    amp = clamp_float(amplitude, 0.0, 1.0)
    phase = elapsed * speed * 2.0 * pi
    if mode == "sway":
        target["yaw"] = 0.16 * amp * sin(phase)
        target["bodyYaw"] = 0.24 * amp * sin(phase)
        target["roll"] = 0.08 * amp * sin(phase + pi / 4.0)
    elif mode == "nod":
        target["pitch"] = 0.22 * amp * sin(phase)
    elif mode == "circle":
        target["yaw"] = 0.28 * amp * sin(phase)
        target["pitch"] = 0.18 * amp * cos(phase)
    elif mode == "breathe":
        breath = sin(phase)
        target["pitch"] = 0.07 * amp * breath
        target["roll"] = 0.035 * amp * sin(phase * 0.5)
        target["antenna"] = 0.25 * amp * breath
    elif mode == "figure8":
        target["yaw"] = 0.32 * amp * sin(phase)
        target["pitch"] = 0.16 * amp * sin(phase * 2.0)
    elif mode == "lookAround":
        target["yaw"] = 0.38 * amp * sin(phase * 0.55)
        target["pitch"] = 0.13 * amp * sin(phase * 0.9 + pi / 3.0)
        target["antenna"] = 0.18 * amp * sin(phase * 0.45)
    else:
        raise HTTPException(status_code=404, detail=look_error("unknown_mode", f"Unknown look mode: {mode}"))
    return clamp_look_target(target, settings)
