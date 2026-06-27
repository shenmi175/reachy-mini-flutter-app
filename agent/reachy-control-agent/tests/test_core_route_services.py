from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.health_route import HealthRouteService  # noqa: E402
from reachy_control_agent.services.modules_route import ModulesRouteService  # noqa: E402
from reachy_control_agent.services.snapshot_route import SnapshotRouteService  # noqa: E402


class CoreRouteServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_health_route_service_returns_health_envelope(self) -> None:
        calls: list[str] = []

        async def health_provider() -> dict[str, Any]:
            calls.append("health")
            return {"mode": "active", "agent": {"version": "test"}}

        body = await HealthRouteService(health_provider).health()

        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "health")
        self.assertEqual(body["data"]["mode"], "active")
        self.assertEqual(calls, ["health"])

    async def test_snapshot_route_service_returns_snapshot_envelope(self) -> None:
        calls: list[str] = []

        async def snapshot_provider() -> dict[str, Any]:
            calls.append("snapshot")
            return {"timestamp": 123, "robot": {"state": "running"}}

        body = await SnapshotRouteService(snapshot_provider).snapshot()

        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "snapshot")
        self.assertEqual(body["data"]["robot"]["state"], "running")
        self.assertEqual(calls, ["snapshot"])

    async def test_modules_route_service_returns_modules_envelope(self) -> None:
        body = ModulesRouteService().modules()

        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "modules")
        self.assertIn("modules", body["data"])
        self.assertIn("GET /api/v2/health", body["data"]["routes"]["v2"])


if __name__ == "__main__":
    unittest.main()
