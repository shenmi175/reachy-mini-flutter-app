from __future__ import annotations

from typing import Any


def normalize_robot(status: Any, state: Any) -> dict[str, Any]:
    status_dict = status if isinstance(status, dict) else {}
    state_dict = state if isinstance(state, dict) else {}
    backend = status_dict.get("backend_status") if isinstance(status_dict.get("backend_status"), dict) else {}
    return {
        "name": status_dict.get("robot_name"),
        "state": status_dict.get("state"),
        "ready": backend.get("ready"),
        "motor_control_mode": backend.get("motor_control_mode"),
        "hardware_id": status_dict.get("hardware_id"),
        "wlan_ip": status_dict.get("wlan_ip"),
        "version": status_dict.get("version"),
        "pose": state_dict.get("head_pose") or state_dict.get("head") or state_dict.get("pose") or {},
        "body_yaw": state_dict.get("body_yaw"),
        "antennas_position": state_dict.get("antennas_position"),
        "raw": state_dict or status_dict,
    }
