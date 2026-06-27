from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from reachy_control_agent.routers.commands import create_commands_router  # noqa: E402
from reachy_control_agent.routers.health import create_health_router  # noqa: E402
from reachy_control_agent.routers.snapshot import create_snapshot_router  # noqa: E402


class CoreRoutersTests(unittest.TestCase):
    def setUp(self) -> None:
        self.command_calls: list[tuple[str, dict[str, Any]]] = []

        async def health_provider() -> dict[str, Any]:
            return {"mode": "active", "agent": {"version": "test"}}

        async def snapshot_provider() -> dict[str, Any]:
            return {"timestamp": 123, "robot": {"state": "running"}}

        async def run_command(_client: object, command_id: str, params: dict[str, Any]) -> tuple[bool, Any]:
            self.command_calls.append((command_id, params))
            return command_id != "fail", {"params": params}

        app = FastAPI()
        app.include_router(create_health_router(health_provider))
        app.include_router(create_snapshot_router(snapshot_provider))
        app.include_router(create_commands_router(lambda: run_command))  # type: ignore[arg-type]
        self.client = TestClient(app)

    def test_health_router_serves_v2_envelope_and_retires_v1(self) -> None:
        legacy = self.client.get("/api/v1/health")
        v2 = self.client.get("/api/v2/health")

        self.assertEqual(legacy.status_code, 404)
        self.assertEqual(v2.status_code, 200)
        self.assertTrue(v2.json()["ok"])
        self.assertEqual(v2.json()["meta"]["module"], "health")
        self.assertEqual(v2.json()["data"]["mode"], "active")

    def test_snapshot_router_serves_v2_envelope_and_retires_v1(self) -> None:
        legacy = self.client.get("/api/v1/snapshot")
        v2 = self.client.get("/api/v2/snapshot")

        self.assertEqual(legacy.status_code, 404)
        self.assertEqual(v2.status_code, 200)
        self.assertEqual(v2.json()["meta"]["module"], "snapshot")
        self.assertEqual(v2.json()["data"]["robot"]["state"], "running")

    def test_commands_router_serves_v2_envelope_and_retires_v1(self) -> None:
        legacy = self.client.post("/api/v1/commands", json={"id": "ok", "params": {"a": 1}})
        v2 = self.client.post("/api/v2/commands", json={"id": "ok", "params": {"b": 2}})
        failed = self.client.post("/api/v2/commands", json={"id": "fail", "params": {}})

        self.assertEqual(legacy.status_code, 404)
        self.assertEqual(v2.status_code, 200)
        self.assertTrue(v2.json()["ok"])
        self.assertEqual(v2.json()["meta"]["module"], "commands")
        self.assertEqual(v2.json()["data"]["commandId"], "ok")
        self.assertEqual(failed.status_code, 200)
        self.assertFalse(failed.json()["ok"])
        self.assertEqual(self.command_calls, [("ok", {"b": 2}), ("fail", {})])

    def test_core_openapi_uses_domain_response_models(self) -> None:
        schemas = self.client.get("/openapi.json").json()["components"]["schemas"]

        self.assertIn("HealthEnvelope", schemas)
        self.assertIn("SnapshotEnvelope", schemas)
        self.assertIn("CommandEnvelope", schemas)
        self.assertIn("HealthPayload", schemas)
        self.assertIn("SnapshotPayload", schemas)
        self.assertIn("CommandResultPayload", schemas)


if __name__ == "__main__":
    unittest.main()
