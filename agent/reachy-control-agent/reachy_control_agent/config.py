from __future__ import annotations

import os
from pathlib import Path

import httpx

DAEMON_URL = os.getenv("REACHY_DAEMON_URL", "http://127.0.0.1:8000").rstrip("/")
DAEMON_WEBRTC_URL = os.getenv("REACHY_DAEMON_WEBRTC_URL", "").rstrip("/")
TESTBENCH_URL = os.getenv("REACHY_TESTBENCH_URL", "http://127.0.0.1:8042").rstrip("/")
HOST = os.getenv("REACHY_CONTROL_AGENT_HOST", "0.0.0.0")
PORT = int(os.getenv("REACHY_CONTROL_AGENT_PORT", "8044"))
POLL_SECONDS = float(os.getenv("REACHY_CONTROL_AGENT_POLL_SECONDS", "1.0"))
TIMEOUT = httpx.Timeout(3.0, connect=1.0)
SNAPSHOT_COLLECTOR_TIMEOUT_SECONDS = float(os.getenv("REACHY_CONTROL_AGENT_SNAPSHOT_COLLECTOR_TIMEOUT_SECONDS", "3.0"))

EMOTION_DATASET = "pollen-robotics/reachy-mini-emotions-library"
DANCE_DATASET = "pollen-robotics/reachy-mini-dances-library"
REFERENCE_MOVE_COUNTS = {"emotion": 81, "dance": 20}
MOVE_DATASET_ROOTS = [Path.home() / ".cache" / "huggingface" / "hub"]
SIM_MOTION_ROOTS = [
    Path.home() / "hello_world" / "static" / "sim_motions",
    Path("/opt/reachy/hello_world/static/sim_motions"),
]
URDF_ROOTS = [
    *(Path(item) for item in os.getenv("REACHY_CONTROL_AGENT_URDF_ROOTS", "").split(os.pathsep) if item.strip()),
    Path("/venvs/src/reachy_mini/src/reachy_mini/descriptions/reachy_mini/urdf"),
    Path("/opt/reachy/src/reachy_mini/src/reachy_mini/descriptions/reachy_mini/urdf"),
    Path.home() / "reachy_mini" / "src" / "reachy_mini" / "descriptions" / "reachy_mini" / "urdf",
]

LIVE_TOPIC_IDLE_SECONDS = 0.05
LIVE_ROBOT_STATUS_SECONDS = 1.0
LIVE_TOPIC_COLLECT_TIMEOUT_SECONDS = 2.5
LIVE_TOPIC_ALIASES = {"stats": "system"}
LIVE_TOPIC_INTERVALS = {
    "robot": 0.2,
    "look": 0.2,
    "system": 1.0,
    "media": 2.0,
    "camera": 5.0,
    "moves": 5.0,
    "processes": 5.0,
    "apps": 5.0,
    "bluetooth": 2.0,
    "audio": 3.0,
    "events": 5.0,
    "vision-metadata": 5.0,
}

LOOK_TARGET_LIMITS = {
    "yaw": (-0.7, 0.7),
    "pitch": (-0.5, 0.5),
    "roll": (-0.55, 0.55),
    "bodyYaw": (-0.6, 0.6),
    "antenna": (-0.9, 0.9),
}
LOOK_MODE_HZ = float(os.getenv("REACHY_CONTROL_AGENT_LOOK_MODE_HZ", "12"))
LOOK_STATE_QUERY = (
    "/api/state/full?with_control_mode=true&with_head_pose=true&with_target_head_pose=true"
    "&with_body_yaw=true&with_target_body_yaw=true&with_antenna_positions=true&with_target_antenna_positions=true"
)
LOOK_MODE_IDS = ("sway", "nod", "circle", "breathe", "figure8", "lookAround")


def config_export_names() -> frozenset[str]:
    return frozenset(name for name in globals() if name.isupper())
