from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.app_route_runtime import ControlAgentRouteRuntime  # noqa: E402
from reachy_control_agent.app_runtime import create_runtime_state  # noqa: E402
from reachy_control_agent.services.app_catalog import initial_app_catalog_cache  # noqa: E402
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


class AppCatalogRuntimeTests(unittest.IsolatedAsyncioTestCase):
    def make_route_runtime(self, cache: dict[str, dict[str, Any]]) -> ControlAgentRouteRuntime:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())
        runtime.APP_CATALOG_CACHE = cache
        runtime.DAEMON_URL = "http://daemon"
        return runtime

    async def test_app_catalog_reads_runtime_getter_and_cache(self) -> None:
        cache = initial_app_catalog_cache()
        responses = [
            (True, {"name": "reachy_mini_testbench"}),
            (True, [{"name": "reachy_mini_testbench"}]),
            (False, {"error": "current timeout"}),
            (False, {"detail": "installed timeout"}),
        ]
        urls: list[str] = []

        async def fake_get_json(_client: object, url: str) -> tuple[bool, Any]:
            urls.append(url)
            return responses.pop(0)

        runtime = self.make_route_runtime(cache)
        runtime.get_json = fake_get_json  # type: ignore[method-assign]

        first = await runtime.app_catalog(object())  # type: ignore[arg-type]
        second = await runtime.app_catalog(object())  # type: ignore[arg-type]

        self.assertEqual(first["current"]["name"], "reachy_mini_testbench")
        self.assertEqual(second["current"]["name"], "reachy_mini_testbench")
        self.assertTrue(second["stale"]["current"])
        self.assertEqual(runtime.APP_CATALOG_CACHE["current"]["value"]["name"], "reachy_mini_testbench")
        self.assertEqual(
            urls,
            [
                "http://daemon/api/apps/current-app-status",
                "http://daemon/api/apps/list-available/installed",
                "http://daemon/api/apps/current-app-status",
                "http://daemon/api/apps/list-available/installed",
            ],
        )

    def test_app_catalog_meta_uses_runtime_cache(self) -> None:
        runtime = self.make_route_runtime(
            {
                "current": {"value": {"name": "app"}, "updated_at": 100},
                "installed": {"value": [], "updated_at": 0},
            }
        )

        meta = runtime.app_catalog_meta("current", False, 175)

        self.assertEqual(meta["source"], "cache")
        self.assertEqual(meta["ageMs"], 75)

    def test_app_catalog_helpers_are_retired_from_app_module_lazy_exports(self) -> None:
        assert_app_module_names_absent(self, ("app_catalog", "app_catalog_meta", "app_catalog_error_message"))


if __name__ == "__main__":
    unittest.main()
