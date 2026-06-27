from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

import httpx

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.live_collectors import LiveCollectorDependencies, LiveCollectors  # noqa: E402


class LiveCollectorsServiceTests(unittest.IsolatedAsyncioTestCase):
    def make_collectors(self, get_payload: tuple[bool, Any] = (True, {"ok": True})) -> LiveCollectors:
        async def get_json(_client: httpx.AsyncClient, _url: str) -> tuple[bool, Any]:
            return get_payload

        async def client_payload(_client: httpx.AsyncClient) -> dict[str, Any]:
            return {"ok": True}

        async def bluetooth_status() -> dict[str, Any]:
            return {"available": True}

        async def bluetooth_devices() -> dict[str, Any]:
            return {"devices": [{"address": "00:11"}]}

        async def audio_routes() -> dict[str, Any]:
            return {"routes": []}

        return LiveCollectors(
            LiveCollectorDependencies(
                daemon_url="http://127.0.0.1:8000",
                timeout=httpx.Timeout(1.0),
                live_robot_status_seconds=1.0,
                get_json=get_json,
                normalize_robot=lambda status, state: {"status": status, "state": state},
                look_status_payload=client_payload,
                system_metrics=lambda: {"cpu": {"percent": 1}},
                camera_catalog=client_payload,
                move_catalog=client_payload,
                top_processes=lambda: [{"pid": 1}],
                app_catalog=client_payload,
                bluetooth_status=bluetooth_status,
                bluetooth_devices=bluetooth_devices,
                audio_routes=audio_routes,
                error_formatter=lambda value: value.get("message", "error") if isinstance(value, dict) else str(value),
            )
        )

    def test_build_registry_uses_intervals_and_expected_topics(self) -> None:
        collectors = self.make_collectors()
        registry = collectors.build_registry({"robot": 0.2, "system": 1.0, "bluetooth": 2.0})
        self.assertEqual(sorted(registry), ["bluetooth", "robot", "system"])
        self.assertEqual(registry["robot"].interval_seconds, 0.2)

    async def test_bluetooth_collector_merges_devices(self) -> None:
        collectors = self.make_collectors()
        payload = await collectors.collect_bluetooth()
        self.assertEqual(payload["available"], True)
        self.assertEqual(payload["devices"], [{"address": "00:11"}])

    async def test_media_collector_formats_error_payload(self) -> None:
        collectors = self.make_collectors((False, {"message": "media unavailable"}))
        with self.assertRaisesRegex(RuntimeError, "media unavailable"):
            await collectors.collect_media()


if __name__ == "__main__":
    unittest.main()
