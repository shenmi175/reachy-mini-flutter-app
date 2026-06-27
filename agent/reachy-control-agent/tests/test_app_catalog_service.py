from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.app_catalog import (  # noqa: E402
    build_app_catalog,
    build_app_catalog_from_payloads,
    initial_app_catalog_cache,
)


class AppCatalogServiceTests(unittest.IsolatedAsyncioTestCase):
    def test_build_app_catalog_from_payloads_uses_cache_and_fixed_meta_time(self) -> None:
        cache = initial_app_catalog_cache()
        first = build_app_catalog_from_payloads(
            True,
            {"name": "reachy_mini_testbench", "state": "running"},
            True,
            [{"name": "reachy_mini_testbench"}],
            cache,
            now_ms=1000,
        )
        second = build_app_catalog_from_payloads(
            False,
            {"error": "current timeout"},
            False,
            {"detail": "installed timeout"},
            cache,
            now_ms=1750,
        )

        self.assertEqual(first["meta"]["current"]["source"], "daemon")
        self.assertEqual(second["current"]["name"], "reachy_mini_testbench")
        self.assertEqual(second["meta"]["current"]["source"], "cache")
        self.assertEqual(second["meta"]["current"]["ageMs"], 750)
        self.assertEqual([error["code"] for error in second["errors"]], ["current_app_unavailable", "installed_apps_unavailable"])

    async def test_build_app_catalog_falls_back_to_cache_with_stale_meta(self) -> None:
        cache = initial_app_catalog_cache()
        responses = [
            (True, {"name": "reachy_mini_testbench", "state": "running"}),
            (True, [{"name": "reachy_mini_testbench"}]),
            (False, {"error": "current timeout"}),
            (False, {"detail": "installed timeout"}),
        ]
        urls: list[str] = []

        async def fake_get_json(_client: object, url: str) -> tuple[bool, Any]:
            urls.append(url)
            return responses.pop(0)

        first = await build_app_catalog(object(), "http://daemon", fake_get_json, cache)  # type: ignore[arg-type]
        second = await build_app_catalog(object(), "http://daemon", fake_get_json, cache)  # type: ignore[arg-type]

        self.assertEqual(first["current"]["name"], "reachy_mini_testbench")
        self.assertEqual(second["current"]["name"], "reachy_mini_testbench")
        self.assertTrue(second["stale"]["current"])
        self.assertEqual(second["meta"]["current"]["source"], "cache")
        self.assertEqual([error["message"] for error in second["errors"]], ["current timeout", "installed timeout"])
        self.assertEqual(
            urls,
            [
                "http://daemon/api/apps/current-app-status",
                "http://daemon/api/apps/list-available/installed",
                "http://daemon/api/apps/current-app-status",
                "http://daemon/api/apps/list-available/installed",
            ],
        )


if __name__ == "__main__":
    unittest.main()
