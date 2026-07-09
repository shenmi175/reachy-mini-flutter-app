from __future__ import annotations

import re
import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.testclient import TestClient  # noqa: E402

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent.services.live_topics import LiveTopicState  # noqa: E402


class V2ContractTests(unittest.TestCase):
    def setUp(self) -> None:
        self.client = TestClient(app_module.app)
        self.route_runtime = app_module.APP_ROUTE_RUNTIME
        self.original_run_command_present = "run_command" in vars(self.route_runtime)
        self.original_run_command = vars(self.route_runtime).get("run_command")
        self.original_states_present = "LIVE_TOPIC_STATES" in vars(app_module)
        self.original_states = vars(app_module).get("LIVE_TOPIC_STATES")

    def tearDown(self) -> None:
        if self.original_run_command_present:
            object.__setattr__(self.route_runtime, "run_command", self.original_run_command)
        elif "run_command" in vars(self.route_runtime):
            delattr(self.route_runtime, "run_command")
        if self.original_states_present:
            app_module.LIVE_TOPIC_STATES = self.original_states
        elif "LIVE_TOPIC_STATES" in vars(app_module):
            delattr(app_module, "LIVE_TOPIC_STATES")

    def assert_meta_contract(self, meta: dict[str, Any], module: str) -> None:
        self.assertEqual(meta["module"], module)
        self.assertEqual(meta["source"], "control-agent")
        self.assertIsInstance(meta["ts"], int)
        self.assertIsInstance(meta["version"], str)
        self.assertTrue(meta["version"])

    def test_modules_returns_envelope(self) -> None:
        response = self.client.get("/api/v2/modules")
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assert_meta_contract(body["meta"], "modules")
        self.assertIn("modules", body["data"])
        expected_v2_routes = {
            "GET /api/v2/health",
            "GET /api/v2/snapshot",
            "GET /api/v2/modules",
            "GET /api/v2/operations/{operation_id}",
            "GET /api/v2/cameras",
            "GET /api/v2/cameras/stream",
            "GET /api/v2/media/library/config",
            "PUT /api/v2/media/library/config",
            "GET /api/v2/media/library/status",
            "GET /api/v2/media/library/files",
            "GET /api/v2/media/library/summary",
            "POST /api/v2/media/library/captures",
            "POST /api/v2/media/camera/captures",
            "GET /api/v2/media/camera/frame",
            "POST /api/v2/media/recordings/start",
            "POST /api/v2/media/recordings/stop",
            "GET /api/v2/media/recordings/status",
            "GET /api/v2/media/stream-quality",
            "GET /api/v2/media/library/files/{file_id}/thumbnail",
            "GET /api/v2/media/library/files/{file_id}/download",
            "POST /api/v2/media/library/files/{file_id}/archive",
            "DELETE /api/v2/media/library/files/{file_id}",
            "GET /api/v2/nas/config",
            "PUT /api/v2/nas/config",
            "GET /api/v2/nas/status",
            "POST /api/v2/nas/discover",
            "POST /api/v2/nas/mount",
            "POST /api/v2/nas/unmount",
            "POST /api/v2/nas/test",
            "GET /api/v2/moves",
            "GET /api/v2/moves/sim/{move_type}/{name}",
            "GET /api/v2/moves/audio/emotion/{name}",
            "GET /api/v2/model/urdf/{path:path}",
            "GET /api/v2/look/status",
            "GET /api/v2/look/modes",
            "GET /api/v2/bluetooth/status",
            "GET /api/v2/bluetooth/devices",
            "GET /api/v2/audio/routes",
            "GET /api/v2/audio/diagnostics",
            "GET /api/v2/logs/recent",
            "GET /api/v2/metrics/catalog",
            "GET /api/v2/metrics/summary",
            "GET /api/v2/metrics/recent",
            "POST /api/v2/commands",
            "COMMAND media.camera_runtime.start",
            "COMMAND media.camera_runtime.stop",
            "COMMAND media.camera_runtime.status",
            "COMMAND media.webrtc_ptt.start",
            "COMMAND media.webrtc_ptt.stop",
            "WS /ws/v2/live",
            "WS /ws/v2/daemon-webrtc",
        }
        self.assertEqual(set(body["data"]["routes"]["v2"]), expected_v2_routes)
        self.assertEqual(body["data"]["routes"]["legacy"], [])
        modules_by_id = {module["id"]: module for module in body["data"]["modules"]}
        expected_modules = {
            "health",
            "snapshot",
            "modules",
            "operations",
            "commands",
            "logs",
            "metrics",
            "live",
            "webrtc",
            "look",
            "media",
            "nas",
            "moves",
            "bluetooth",
            "audio",
        }
        self.assertEqual(set(modules_by_id), expected_modules)
        for module_id in expected_modules:
            with self.subTest(module_id=module_id):
                self.assertEqual(modules_by_id[module_id]["status"], "v2-owned")

    def test_modules_route_registry_matches_router_declarations(self) -> None:
        response = self.client.get("/api/v2/modules")
        self.assertEqual(response.status_code, 200)
        advertised = {
            route
            for route in response.json()["data"]["routes"]["v2"]
            if not route.startswith("COMMAND ")
        }

        package = Path(__file__).resolve().parents[1] / "reachy_control_agent"
        declared: set[str] = set()
        for path in sorted((package / "routers").glob("*.py")):
            source = path.read_text(encoding="utf-8")
            for method, route in re.findall(r"@router\.(get|post|put|delete|websocket)\(\"([^\"]+)\"", source):
                label = "WS" if method == "websocket" else method.upper()
                declared.add(f"{label} {route}")

        self.assertEqual(advertised, declared)

    def test_modules_openapi_uses_modules_schema(self) -> None:
        schemas = self.client.get("/openapi.json").json()["components"]["schemas"]

        self.assertIn("ModulesEnvelope", schemas)
        self.assertIn("ModulesPayload", schemas)
        self.assertIn("ModuleDescriptor", schemas)
        self.assertIn("ModuleRoutes", schemas)

    def test_command_success_returns_envelope(self) -> None:
        async def fake_run_command(_client: object, command_id: str, params: dict[str, Any]) -> tuple[bool, Any]:
            return True, {"id": command_id, "params": params}

        object.__setattr__(self.route_runtime, "run_command", fake_run_command)
        response = self.client.post("/api/v2/commands", json={"id": "stop", "params": {"scope": "all"}})
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assert_meta_contract(body["meta"], "commands")
        self.assertEqual(body["data"]["commandId"], "stop")
        self.assertNotIn("error", body)

    def test_commands_openapi_uses_command_schema(self) -> None:
        schemas = self.client.get("/openapi.json").json()["components"]["schemas"]

        self.assertIn("CommandRequestV2", schemas)
        self.assertIn("CommandEnvelope", schemas)
        self.assertIn("CommandResultPayload", schemas)

    def test_command_failure_returns_error_envelope(self) -> None:
        async def fake_run_command(_client: object, command_id: str, params: dict[str, Any]) -> tuple[bool, Any]:
            return False, {"id": command_id, "params": params, "reason": "blocked"}

        object.__setattr__(self.route_runtime, "run_command", fake_run_command)
        response = self.client.post("/api/v2/commands", json={"id": "deep_standby", "params": {}})
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertFalse(body["ok"])
        self.assertEqual(body["error"]["code"], "command_failed")
        self.assertEqual(body["error"]["message"], "Command failed")
        self.assertEqual(body["error"]["detail"]["commandId"], "deep_standby")
        self.assert_meta_contract(body["meta"], "commands")
        self.assertNotIn("data", body)

    def test_live_websocket_frames_use_v2_contract_shape(self) -> None:
        async def collect_robot() -> dict[str, Any]:
            return {"mode": "active"}

        async def collect_media() -> dict[str, Any]:
            raise RuntimeError("media unavailable")

        app_module.LIVE_TOPIC_STATES = {
            "robot": LiveTopicState("robot", 0.0, collect_robot),
            "media": LiveTopicState("media", 0.0, collect_media),
        }

        with self.client.websocket_connect("/ws/v2/live?topics=robot") as websocket:
            initial = websocket.receive_json()
            self.assertEqual(set(initial), {"type", "timestamp", "payload"})
            self.assertEqual(initial["type"], "snapshot")
            self.assertIsInstance(initial["timestamp"], int)
            self.assertEqual(initial["payload"]["agent"]["ok"], True)
            self.assertEqual(initial["payload"]["agent"]["liveTopics"], ["robot"])

            update = websocket.receive_json()
            self.assertEqual(set(update), {"type", "topic", "timestamp", "payload"})
            self.assertEqual(update["type"], "update")
            self.assertEqual(update["topic"], "robot")
            self.assertIsInstance(update["timestamp"], int)
            self.assertEqual(update["payload"]["mode"], "active")

        with self.client.websocket_connect("/ws/v2/live?topics=media") as websocket:
            self.assertEqual(websocket.receive_json()["type"], "snapshot")
            error = websocket.receive_json()
            self.assertEqual(set(error), {"type", "topic", "timestamp", "payload"})
            self.assertEqual(error["type"], "error")
            self.assertEqual(error["topic"], "media")
            self.assertIsInstance(error["timestamp"], int)
            self.assertIn("media unavailable", error["payload"]["error"])
