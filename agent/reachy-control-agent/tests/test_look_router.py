from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from reachy_control_agent.routers.look import create_look_router  # noqa: E402


class LookRouterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.calls: list[tuple[str, Any]] = []

        async def status_provider() -> dict[str, Any]:
            self.calls.append(("status", None))
            return {"available": True}

        def modes_provider() -> dict[str, Any]:
            self.calls.append(("modes", None))
            return {"modes": [{"id": "sway"}]}

        app = FastAPI()
        app.include_router(
            create_look_router(
                status_provider,
                modes_provider,
            )
        )
        self.client = TestClient(app)

    def test_v2_status_and_modes_return_envelopes(self) -> None:
        status = self.client.get("/api/v2/look/status")
        modes = self.client.get("/api/v2/look/modes")

        self.assertEqual(status.status_code, 200)
        self.assertTrue(status.json()["ok"])
        self.assertEqual(status.json()["meta"]["module"], "look")
        self.assertEqual(status.json()["data"]["available"], True)
        self.assertEqual(modes.status_code, 200)
        self.assertTrue(modes.json()["ok"])
        self.assertEqual(modes.json()["meta"]["module"], "look")
        self.assertEqual(modes.json()["data"]["modes"][0]["id"], "sway")
        self.assertEqual(self.calls, [("status", None), ("modes", None)])

    def test_legacy_look_action_routes_are_retired(self) -> None:
        target = self.client.post("/api/v1/look/target", json={"yaw": 0.2})
        manual_stop = self.client.post("/api/v1/look/stop")
        mode_start = self.client.post("/api/v1/look/modes/sway/start")
        mode_stop = self.client.post("/api/v1/look/modes/stop")

        self.assertEqual(target.status_code, 404)
        self.assertEqual(manual_stop.status_code, 404)
        self.assertEqual(mode_start.status_code, 404)
        self.assertEqual(mode_stop.status_code, 404)
        self.assertEqual(self.calls, [])

    def test_look_openapi_uses_domain_response_models(self) -> None:
        schemas = self.client.get("/openapi.json").json()["components"]["schemas"]

        self.assertIn("LookStatusEnvelope", schemas)
        self.assertIn("LookModesEnvelope", schemas)
        self.assertIn("LookStatusPayload", schemas)
        self.assertIn("LookModesPayload", schemas)


if __name__ == "__main__":
    unittest.main()
