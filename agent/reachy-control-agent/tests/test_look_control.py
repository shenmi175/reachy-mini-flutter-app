from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.testclient import TestClient  # noqa: E402

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent.services.look_model import LookRuntime  # noqa: E402
from reachy_control_agent.services.look_static import look_mode_target  # noqa: E402


class LookControlEndpointTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_runtime_mode_present = "runtime_mode" in vars(app_module)
        self.original_runtime_mode = vars(app_module).get("runtime_mode")
        self.original_get_json_present = "get_json" in vars(app_module)
        self.original_get_json = vars(app_module).get("get_json")
        self.original_post_json_present = "post_json" in vars(app_module)
        self.original_post_json = vars(app_module).get("post_json")
        self.original_look_runtime_present = "LOOK_RUNTIME" in vars(app_module)
        self.original_look_runtime = vars(app_module).get("LOOK_RUNTIME")
        app_module.LOOK_RUNTIME = LookRuntime()

        async def active_runtime() -> str:
            return "active"

        async def fake_get_json(_client: object, url: str) -> tuple[bool, Any]:
            if "/api/state/full" in url:
                return True, {"control_mode": "enabled", "head_pose": {"yaw": 0.1, "pitch": 0.2, "roll": 0.0}}
            return True, {}

        self.posted: list[tuple[str, Any]] = []

        async def fake_post_json(_client: object, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            self.posted.append((url, payload))
            return True, {"accepted": True}

        app_module.runtime_mode = active_runtime
        app_module.get_json = fake_get_json
        app_module.post_json = fake_post_json
        self.client = TestClient(app_module.app)

    def tearDown(self) -> None:
        if self.original_runtime_mode_present:
            app_module.runtime_mode = self.original_runtime_mode
        elif "runtime_mode" in vars(app_module):
            delattr(app_module, "runtime_mode")
        if self.original_get_json_present:
            app_module.get_json = self.original_get_json
        elif "get_json" in vars(app_module):
            delattr(app_module, "get_json")
        if self.original_post_json_present:
            app_module.post_json = self.original_post_json
        elif "post_json" in vars(app_module):
            delattr(app_module, "post_json")
        if self.original_look_runtime_present:
            app_module.LOOK_RUNTIME = self.original_look_runtime
        elif "LOOK_RUNTIME" in vars(app_module):
            delattr(app_module, "LOOK_RUNTIME")

    def test_v2_look_target_maps_to_daemon_full_body_target_and_clamps(self) -> None:
        response = self.client.post(
            "/api/v2/commands",
            json={"id": "look.target", "params": {"yaw": 3, "pitch": -3, "roll": 2, "bodyYaw": 2, "antenna": 2}},
        )
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["data"]["commandId"], "look.target")
        self.assertEqual(len(self.posted), 1)
        url, payload = self.posted[0]
        self.assertTrue(url.endswith("/api/move/set_target"))
        self.assertEqual(payload["target_head_pose"]["yaw"], 0.7)
        self.assertEqual(payload["target_head_pose"]["pitch"], -0.5)
        self.assertEqual(payload["target_head_pose"]["roll"], 0.55)
        self.assertEqual(payload["target_body_yaw"], 0.6)
        self.assertEqual(payload["target_antennas"], [0.9, -0.9])
        self.assertEqual(body["data"]["data"]["target"]["antenna"], 0.9)

    def test_v2_command_drives_look_target_through_envelope(self) -> None:
        response = self.client.post(
            "/api/v2/commands",
            json={"id": "look.target", "params": {"yaw": 0.25, "pitch": -0.1, "bodyYaw": 0.2, "antenna": 0.4}},
        )
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "commands")
        self.assertEqual(body["data"]["commandId"], "look.target")
        self.assertEqual(len(self.posted), 1)
        _url, payload = self.posted[0]
        self.assertEqual(payload["target_head_pose"]["yaw"], 0.25)
        self.assertEqual(payload["target_head_pose"]["pitch"], -0.1)
        self.assertEqual(payload["target_body_yaw"], 0.2)
        self.assertEqual(payload["target_antennas"], [0.4, -0.4])

    def test_retired_v1_look_target_route_is_not_a_control_path(self) -> None:
        response = self.client.post("/api/v1/look/target", json={"yaw": 0.1})
        self.assertEqual(response.status_code, 404)
        self.assertEqual(self.posted, [])

    def test_v2_look_command_reports_deep_standby_as_error_envelope(self) -> None:
        async def deep_standby_runtime() -> str:
            return "deep_standby"

        app_module.runtime_mode = deep_standby_runtime
        response = self.client.post("/api/v2/commands", json={"id": "look.target", "params": {"yaw": 0.1}})
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertFalse(body["ok"])
        self.assertEqual(body["error"]["code"], "command_failed")
        self.assertEqual(body["meta"]["module"], "commands")
        self.assertEqual(body["error"]["detail"]["commandId"], "look.target")
        self.assertEqual(body["error"]["detail"]["data"]["statusCode"], 409)
        self.assertEqual(body["error"]["detail"]["data"]["error"]["code"], "deep_standby")
        self.assertEqual(self.posted, [])

    def test_look_modes_catalog_and_generator(self) -> None:
        response = self.client.get("/api/v2/look/modes")
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "look")
        self.assertIn("figure8", [item["id"] for item in body["data"]["modes"]])

        target = look_mode_target("circle", elapsed=0.25, amplitude=1.0, speed=1.0)
        self.assertAlmostEqual(target["yaw"], 0.28, places=2)
        self.assertAlmostEqual(target["pitch"], 0.0, places=2)

    def test_stop_mode_is_safe_in_deep_standby(self) -> None:
        async def deep_standby_runtime() -> str:
            return "deep_standby"

        app_module.runtime_mode = deep_standby_runtime
        response = self.client.post("/api/v2/commands", json={"id": "look.mode.stop", "params": {}})
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["data"]["commandId"], "look.mode.stop")
        self.assertEqual(body["data"]["data"]["reason"], "look_mode_stop")


if __name__ == "__main__":
    unittest.main()
