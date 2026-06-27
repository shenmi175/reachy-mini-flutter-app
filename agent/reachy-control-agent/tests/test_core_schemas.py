from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.schemas.health import HealthEnvelope, health_payload  # noqa: E402
from reachy_control_agent.schemas.modules import ModulesEnvelope, modules_payload  # noqa: E402
from reachy_control_agent.schemas.snapshot import SnapshotEnvelope, snapshot_payload  # noqa: E402


class CoreSchemasTests(unittest.TestCase):
    def test_health_payload_preserves_known_and_extension_fields(self) -> None:
        payload = health_payload(
            {
                "mode": "active",
                "agent": {"version": "test"},
                "customReadiness": {"source": "test"},
            }
        )

        self.assertEqual(payload["mode"], "active")
        self.assertEqual(payload["agent"]["version"], "test")
        self.assertEqual(payload["customReadiness"]["source"], "test")

    def test_snapshot_payload_preserves_domain_blocks(self) -> None:
        payload = snapshot_payload(
            {
                "timestamp": 123,
                "robot": {"state": "running"},
                "features": {"media": True},
                "customBlock": {"ok": True},
            }
        )

        self.assertEqual(payload["timestamp"], 123)
        self.assertEqual(payload["robot"]["state"], "running")
        self.assertTrue(payload["features"]["media"])
        self.assertTrue(payload["customBlock"]["ok"])

    def test_modules_payload_validates_registry_shape(self) -> None:
        payload = modules_payload(
            {
                "modules": [{"id": "health", "status": "v2-owned"}],
                "routes": {"v2": ["GET /api/v2/health"], "legacy": []},
            }
        )

        self.assertEqual(payload["modules"][0]["id"], "health")
        self.assertEqual(payload["routes"]["v2"], ["GET /api/v2/health"])

    def test_core_envelopes_expose_typed_data_models(self) -> None:
        health = HealthEnvelope(ok=True, data={"mode": "active"}, meta={"ts": 1, "module": "health"})
        snapshot = SnapshotEnvelope(ok=True, data={"robot": {"state": "running"}}, meta={"ts": 1, "module": "snapshot"})
        modules = ModulesEnvelope(
            ok=True,
            data={"modules": [{"id": "health", "status": "v2-owned"}], "routes": {"v2": [], "legacy": []}},
            meta={"ts": 1, "module": "modules"},
        )

        self.assertEqual(health.data.mode, "active")
        self.assertEqual(snapshot.data.robot["state"], "running")
        self.assertEqual(modules.data.modules[0].id, "health")


if __name__ == "__main__":
    unittest.main()
