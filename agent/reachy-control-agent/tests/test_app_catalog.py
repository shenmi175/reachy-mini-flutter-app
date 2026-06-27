from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.app_route_runtime import ControlAgentRouteRuntime  # noqa: E402
from reachy_control_agent.app_runtime import create_runtime_state  # noqa: E402
from reachy_control_agent.services.app_catalog import initial_app_catalog_cache  # noqa: E402


class AppCatalogTests(unittest.IsolatedAsyncioTestCase):
    async def test_app_catalog_uses_stale_cache_when_daemon_read_fails(self) -> None:
        cache = initial_app_catalog_cache()
        responses = [
            (True, {"name": "reachy_mini_testbench", "state": "running"}),
            (True, [{"name": "reachy_mini_testbench", "source": "installed"}]),
            (False, {"error": "current timeout"}),
            (False, {"error": "installed timeout"}),
        ]

        async def fake_get_json(_client: object, _url: str) -> tuple[bool, Any]:
            return responses.pop(0)

        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())
        runtime.APP_CATALOG_CACHE = cache
        runtime.DAEMON_URL = "http://daemon"
        runtime.get_json = fake_get_json  # type: ignore[method-assign]

        first = await runtime.app_catalog(object())  # type: ignore[arg-type]
        second = await runtime.app_catalog(object())  # type: ignore[arg-type]

        self.assertEqual(first["installed"][0]["name"], "reachy_mini_testbench")
        self.assertEqual(second["installed"][0]["name"], "reachy_mini_testbench")
        self.assertTrue(second["stale"]["current"])
        self.assertTrue(second["stale"]["installed"])
        self.assertEqual(second["meta"]["installed"]["source"], "cache")
        self.assertEqual([error["code"] for error in second["errors"]], ["current_app_unavailable", "installed_apps_unavailable"])


if __name__ == "__main__":
    unittest.main()
