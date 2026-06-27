from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.robot_state import normalize_robot  # noqa: E402


class RobotStateServiceTests(unittest.TestCase):
    def test_normalize_robot_combines_status_backend_and_state_pose(self) -> None:
        payload = normalize_robot(
            {
                "robot_name": "Reachy Mini",
                "state": "running",
                "hardware_id": "abc",
                "wlan_ip": "192.168.1.2",
                "version": "1.2.3",
                "backend_status": {"ready": True, "motor_control_mode": "enabled"},
            },
            {
                "head_pose": {"yaw": 0.1},
                "body_yaw": 0.2,
                "antennas_position": [0.1, -0.1],
            },
        )

        self.assertEqual(payload["name"], "Reachy Mini")
        self.assertTrue(payload["ready"])
        self.assertEqual(payload["motor_control_mode"], "enabled")
        self.assertEqual(payload["pose"], {"yaw": 0.1})
        self.assertEqual(payload["body_yaw"], 0.2)
        self.assertEqual(payload["raw"]["head_pose"], {"yaw": 0.1})

    def test_normalize_robot_uses_status_as_raw_when_state_missing(self) -> None:
        status = {"robot_name": "Reachy Mini"}

        payload = normalize_robot(status, None)

        self.assertEqual(payload["name"], "Reachy Mini")
        self.assertEqual(payload["pose"], {})
        self.assertEqual(payload["raw"], status)


if __name__ == "__main__":
    unittest.main()
