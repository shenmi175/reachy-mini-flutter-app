from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.health import build_health_payload  # noqa: E402


class HealthServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_health_payload_marks_deep_standby_from_daemon_state(self) -> None:
        async def fake_get_json(_client: object, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/daemon/status"):
                return True, {"state": "stopped"}
            return True, {"connected": True}

        payload = await build_health_payload(
            client=object(),  # type: ignore[arg-type]
            get_json=fake_get_json,  # type: ignore[arg-type]
            daemon_url="http://daemon",
            testbench_url="http://testbench",
            version="0.0.test",
            timestamp=123,
        )

        self.assertEqual(payload["mode"], "deep_standby")
        self.assertFalse(payload["degraded"])
        self.assertTrue(payload["daemonReachable"])
        self.assertTrue(payload["testbenchReachable"])

    async def test_health_payload_marks_deep_standby_from_released_media(self) -> None:
        async def fake_get_json(_client: object, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/daemon/status"):
                return True, {"state": "running", "media_released": True}
            return True, {"connected": True}

        payload = await build_health_payload(
            client=object(),  # type: ignore[arg-type]
            get_json=fake_get_json,  # type: ignore[arg-type]
            daemon_url="http://daemon",
            testbench_url="http://testbench",
            version="0.0.test",
            timestamp=123,
        )

        self.assertEqual(payload["mode"], "deep_standby")
        self.assertFalse(payload["degraded"])
        self.assertTrue(payload["daemonReachable"])

    async def test_health_payload_marks_daemon_unreachable(self) -> None:
        async def fake_get_json(_client: object, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/daemon/status"):
                return False, {"error": "offline"}
            return True, {"connected": True}

        payload = await build_health_payload(
            client=object(),  # type: ignore[arg-type]
            get_json=fake_get_json,  # type: ignore[arg-type]
            daemon_url="http://daemon",
            testbench_url="http://testbench",
            version="0.0.test",
            timestamp=123,
        )

        self.assertEqual(payload["mode"], "daemon_unreachable")
        self.assertTrue(payload["degraded"])
        self.assertFalse(payload["daemonReachable"])
        self.assertEqual(payload["issues"][0]["source"], "daemon")

    async def test_health_payload_catches_probe_exceptions(self) -> None:
        async def fake_get_json(_client: object, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/daemon/status"):
                raise RuntimeError("daemon probe exploded")
            return False, {"error": "testbench offline"}

        payload = await build_health_payload(
            client=object(),  # type: ignore[arg-type]
            get_json=fake_get_json,  # type: ignore[arg-type]
            daemon_url="http://daemon",
            testbench_url="http://testbench",
            version="0.0.test",
            timestamp=123,
        )

        self.assertTrue(payload["ok"])
        self.assertEqual(payload["mode"], "daemon_unreachable")
        self.assertTrue(payload["degraded"])
        self.assertFalse(payload["daemonReachable"])
        self.assertFalse(payload["testbenchReachable"])
        self.assertEqual([issue["source"] for issue in payload["issues"]], ["daemon", "testbench"])
        self.assertIn("daemon probe exploded", payload["issues"][0]["error"])
