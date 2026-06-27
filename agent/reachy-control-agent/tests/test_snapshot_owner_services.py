from __future__ import annotations

import asyncio
import sys
import unittest
from dataclasses import replace
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services import (  # noqa: E402
    snapshot_collectors,
    snapshot_compose,
    snapshot_model,
    snapshot_payload,
)


def diagnostic_payload(ok: bool, payload: Any) -> dict[str, Any]:
    return {"ok": ok, "payload": payload}


class SnapshotOwnerServiceTests(unittest.IsolatedAsyncioTestCase):
    def make_dependencies(self, seen_urls: list[str]) -> snapshot_model.SnapshotDependencies:
        async def health() -> dict[str, Any]:
            return {"version": "snapshot-owner-test"}

        async def get_json(_client: object, url: str) -> tuple[bool, Any]:
            seen_urls.append(url)
            if url.endswith("/api/daemon/status"):
                return True, {"robot_name": "Reachy", "state": "running"}
            if url.endswith("/api/state/full"):
                return True, {"pose": {"yaw": 0.1}}
            return True, {"url": url}

        async def camera_catalog(_client: object) -> dict[str, Any]:
            return {"sources": [{"id": "daemon-webrtc"}]}

        async def move_catalog(_client: object) -> dict[str, Any]:
            return {"items": [{"id": "wave"}]}

        async def look_status_payload(_client: object) -> dict[str, Any]:
            return {"ready": True}

        async def app_catalog(_client: object) -> dict[str, Any]:
            return {"apps": []}

        async def bluetooth_status() -> dict[str, Any]:
            return {"available": True}

        async def bluetooth_devices() -> dict[str, Any]:
            return {"devices": [{"name": "speaker"}]}

        async def audio_routes() -> dict[str, Any]:
            return {"routes": [{"id": "reachy-speaker"}]}

        return snapshot_model.SnapshotDependencies(
            daemon_url="http://daemon",
            testbench_url="http://testbench",
            health=health,
            get_json=get_json,  # type: ignore[arg-type]
            camera_catalog=camera_catalog,  # type: ignore[arg-type]
            move_catalog=move_catalog,  # type: ignore[arg-type]
            look_status_payload=look_status_payload,  # type: ignore[arg-type]
            app_catalog=app_catalog,  # type: ignore[arg-type]
            bluetooth_status=bluetooth_status,
            bluetooth_devices=bluetooth_devices,
            audio_routes=audio_routes,
            normalize_robot=lambda status, state: {"name": status.get("robot_name"), "pose": state.get("pose")},
            system_metrics=lambda: {"cpu": {"percent": 1}},
            top_processes=lambda: [{"pid": 1}],
            diagnostic_payload=diagnostic_payload,
        )

    def test_owner_modules_expose_snapshot_build_dependencies(self) -> None:
        self.assertTrue(callable(snapshot_model.SnapshotDependencies))
        self.assertTrue(callable(snapshot_model.CollectorResult))
        self.assertTrue(callable(snapshot_model.SnapshotTasks))
        self.assertTrue(callable(snapshot_collectors.create_snapshot_tasks))
        self.assertTrue(callable(snapshot_collectors.collect_snapshot_data))
        self.assertTrue(callable(snapshot_collectors.safe_collect))
        self.assertTrue(callable(snapshot_compose.compose_snapshot_payload))
        self.assertTrue(callable(snapshot_payload.build_snapshot_payload))

    async def test_payload_owner_builds_snapshot_payload(self) -> None:
        seen_urls: list[str] = []
        payload = await snapshot_payload.build_snapshot_payload(
            object(),  # type: ignore[arg-type]
            self.make_dependencies(seen_urls),
        )

        self.assertEqual(payload["agent"]["version"], "snapshot-owner-test")
        self.assertEqual(payload["robot"]["name"], "Reachy")
        self.assertEqual(payload["camera"]["sources"][0]["id"], "daemon-webrtc")
        self.assertEqual(payload["bluetooth"]["devices"][0]["name"], "speaker")

    async def test_collectors_owner_gathers_snapshot_data_from_expected_urls(self) -> None:
        seen_urls: list[str] = []
        deps = self.make_dependencies(seen_urls)

        tasks = snapshot_collectors.create_snapshot_tasks(object(), deps)  # type: ignore[arg-type]
        data = await snapshot_collectors.collect_snapshot_data(tasks)

        self.assertEqual(data.agent["version"], "snapshot-owner-test")
        self.assertEqual(data.daemon_status_payload["robot_name"], "Reachy")
        self.assertEqual(data.camera["sources"][0]["id"], "daemon-webrtc")
        self.assertEqual(data.bluetooth_devices_payload["devices"][0]["name"], "speaker")
        self.assertIn("http://daemon/api/daemon/status", seen_urls)
        self.assertIn("http://daemon/api/state/full", seen_urls)
        self.assertIn("http://testbench/api/connection_status", seen_urls)

    async def test_compose_owner_merges_devices_and_builds_diagnostics(self) -> None:
        seen_urls: list[str] = []
        deps = self.make_dependencies(seen_urls)
        data = await snapshot_collectors.collect_snapshot_data(
            snapshot_collectors.create_snapshot_tasks(object(), deps)  # type: ignore[arg-type]
        )

        payload = snapshot_compose.compose_snapshot_payload(data, deps)

        self.assertEqual(payload["agent"]["version"], "snapshot-owner-test")
        self.assertEqual(payload["robot"]["name"], "Reachy")
        self.assertEqual(payload["bluetooth"]["devices"][0]["name"], "speaker")
        self.assertEqual(payload["audio"]["routes"][0]["id"], "reachy-speaker")
        self.assertTrue(payload["diagnostics"]["daemon"]["motors"]["ok"])
        self.assertTrue(payload["diagnostics"]["testbench"]["reachable"])
        self.assertTrue(payload["diagnostics"]["continuous_move"]["ok"])
        self.assertIn("collectors", payload["diagnostics"])

    async def test_snapshot_returns_partial_payload_when_bluetooth_devices_times_out(self) -> None:
        async def slow_bluetooth_devices() -> dict[str, Any]:
            await asyncio.sleep(1)
            return {"devices": [{"name": "late"}]}

        seen_urls: list[str] = []
        deps = replace(self.make_dependencies(seen_urls), bluetooth_devices=slow_bluetooth_devices)

        payload = await snapshot_payload.build_snapshot_payload(
            object(),  # type: ignore[arg-type]
            deps,
            timeout_seconds=0.01,
        )

        self.assertEqual(payload["agent"]["version"], "snapshot-owner-test")
        self.assertEqual(payload["robot"]["name"], "Reachy")
        self.assertEqual(payload["bluetooth"]["devices"], [])
        self.assertFalse(payload["diagnostics"]["collectors"]["bluetooth_devices"]["ok"])
        self.assertIn("timed out", payload["diagnostics"]["collectors"]["bluetooth_devices"]["error"])

    async def test_snapshot_returns_partial_payload_when_audio_collector_raises(self) -> None:
        async def broken_audio_routes() -> dict[str, Any]:
            raise ProcessLookupError("pipewire process vanished")

        seen_urls: list[str] = []
        deps = replace(self.make_dependencies(seen_urls), audio_routes=broken_audio_routes)

        payload = await snapshot_payload.build_snapshot_payload(
            object(),  # type: ignore[arg-type]
            deps,
            timeout_seconds=0.05,
        )

        self.assertEqual(payload["agent"]["version"], "snapshot-owner-test")
        self.assertEqual(payload["robot"]["name"], "Reachy")
        self.assertFalse(payload["audio"]["ok"])
        self.assertEqual(payload["audio"]["source"], "audio_routes")
        self.assertFalse(payload["diagnostics"]["collectors"]["audio_routes"]["ok"])
        self.assertIn("pipewire process vanished", payload["diagnostics"]["collectors"]["audio_routes"]["error"])

    async def test_snapshot_returns_partial_payload_when_media_collector_times_out(self) -> None:
        async def get_json(_client: object, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/media/status"):
                await asyncio.sleep(1)
            if url.endswith("/api/daemon/status"):
                return True, {"robot_name": "Reachy", "state": "running"}
            if url.endswith("/api/state/full"):
                return True, {"pose": {"yaw": 0.1}}
            return True, {"url": url}

        seen_urls: list[str] = []
        deps = replace(self.make_dependencies(seen_urls), get_json=get_json)  # type: ignore[arg-type]

        payload = await snapshot_payload.build_snapshot_payload(
            object(),  # type: ignore[arg-type]
            deps,
            timeout_seconds=0.01,
        )

        self.assertEqual(payload["robot"]["name"], "Reachy")
        self.assertFalse(payload["media"]["ok"])
        self.assertEqual(payload["media"]["source"], "media")
        self.assertFalse(payload["diagnostics"]["collectors"]["media"]["ok"])

    async def test_snapshot_returns_degraded_payload_when_daemon_core_fails(self) -> None:
        async def get_json(_client: object, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/daemon/status"):
                return False, {"error": "daemon unavailable"}
            if url.endswith("/api/state/full"):
                return False, {"error": "state unavailable"}
            return True, {"url": url}

        seen_urls: list[str] = []
        deps = replace(self.make_dependencies(seen_urls), get_json=get_json)  # type: ignore[arg-type]

        payload = await snapshot_payload.build_snapshot_payload(
            object(),  # type: ignore[arg-type]
            deps,
            timeout_seconds=0.05,
        )

        self.assertEqual(payload["agent"]["version"], "snapshot-owner-test")
        self.assertIsNone(payload["robot"]["name"])
        self.assertFalse(payload["diagnostics"]["collectors"]["daemon_status"]["ok"])
        self.assertFalse(payload["diagnostics"]["collectors"]["daemon_status"]["optional"])
        self.assertIn("daemon unavailable", payload["diagnostics"]["collectors"]["daemon_status"]["error"])


if __name__ == "__main__":
    unittest.main()
