from __future__ import annotations

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any

import httpx
from fastapi import HTTPException

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent.app_route_runtime import ControlAgentRouteRuntime  # noqa: E402
from reachy_control_agent.app_runtime import create_runtime_state  # noqa: E402
from reachy_control_agent.services.camera import first_resolution  # noqa: E402
from reachy_control_agent.services.robot_state import normalize_robot  # noqa: E402
from reachy_control_agent.services.runtime_mode import reject_deep_standby as reject_deep_standby_from_service  # noqa: E402
from reachy_control_agent.services.snapshot_payload import diagnostic_payload  # noqa: E402
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


class AppCoreOwnerTests(unittest.IsolatedAsyncioTestCase):
    async def test_runtime_mode_reads_current_runtime_url_and_getter(self) -> None:
        urls: list[str] = []

        async def fake_get_json(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            urls.append(url)
            if url.endswith("/api/daemon/status"):
                return True, {"state": "stopped"}
            return True, {"released": False}

        patch_module = SimpleNamespace(TIMEOUT=1.0, DAEMON_URL="http://daemon.local", get_json=fake_get_json)
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state(), patch_module=patch_module)  # type: ignore[arg-type]

        mode = await runtime.runtime_mode()

        self.assertEqual(mode, "deep_standby")
        self.assertEqual(urls[0], "http://daemon.local/api/daemon/status")

    async def test_reject_deep_standby_uses_runtime_mode_wrapper(self) -> None:
        async def runtime_mode() -> str:
            return "deep_standby"

        with self.assertRaises(HTTPException) as raised:
            await reject_deep_standby_from_service(runtime_mode, "blocked")

        self.assertEqual(raised.exception.status_code, 409)
        self.assertEqual(raised.exception.detail["code"], "deep_standby")

    async def test_health_uses_runtime_version_urls_and_getter(self) -> None:
        async def fake_get_json(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            if url == "http://daemon/api/daemon/status":
                return True, {"state": "running"}
            if url == "http://testbench/api/connection_status":
                return True, {"connected": True}
            return False, {"error": url}

        patch_module = SimpleNamespace(
            TIMEOUT=1.0,
            DAEMON_URL="http://daemon",
            TESTBENCH_URL="http://testbench",
            __version__="core-test",
            get_json=fake_get_json,
        )
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state(), patch_module=patch_module)  # type: ignore[arg-type]

        payload = await runtime.health()

        self.assertEqual(payload["version"], "core-test")
        self.assertEqual(payload["mode"], "active")
        self.assertTrue(payload["daemonReachable"])
        self.assertTrue(payload["testbenchReachable"])

    async def test_snapshot_composes_runtime_owned_collectors(self) -> None:
        async def fake_get_json(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/daemon/status"):
                return True, {"robot_name": "Reachy", "state": "running"}
            if url.endswith("/api/state/full"):
                return True, {"pose": {"yaw": 0.1}}
            return True, {}

        async def health() -> dict[str, Any]:
            return {"version": "snapshot-test"}

        async def camera_catalog(_client: httpx.AsyncClient) -> dict[str, Any]:
            return {"sources": [{"id": "daemon-webrtc"}]}

        async def move_catalog(_client: httpx.AsyncClient) -> dict[str, Any]:
            return {"items": [{"id": "wave"}]}

        async def look_status_payload(_client: httpx.AsyncClient) -> dict[str, Any]:
            return {"ready": True}

        async def app_catalog(_client: httpx.AsyncClient) -> dict[str, Any]:
            return {"apps": []}

        class BluetoothAudio:
            async def bluetooth_status(self) -> dict[str, Any]:
                return {"enabled": True}

            async def bluetooth_devices(self) -> dict[str, Any]:
                return {"devices": [{"name": "speaker"}]}

            async def audio_routes(self) -> dict[str, Any]:
                return {"routes": []}

        patch_module = SimpleNamespace(
            TIMEOUT=1.0,
            DAEMON_URL="http://daemon",
            TESTBENCH_URL="http://testbench",
            get_json=fake_get_json,
            health=health,
            camera_catalog=camera_catalog,
            move_catalog=move_catalog,
            look_status_payload=look_status_payload,
            app_catalog=app_catalog,
            bluetooth_audio=BluetoothAudio(),
            normalize_robot=lambda status, state: {"name": status.get("robot_name"), "pose": state.get("pose")},
        )
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state(), patch_module=patch_module)  # type: ignore[arg-type]
        runtime.bluetooth_audio = patch_module.bluetooth_audio

        payload = await runtime.snapshot()

        self.assertEqual(payload["agent"]["version"], "snapshot-test")
        self.assertEqual(payload["robot"]["name"], "Reachy")
        self.assertEqual(payload["camera"]["sources"][0]["id"], "daemon-webrtc")
        self.assertEqual(payload["moves"]["items"][0]["id"], "wave")
        self.assertEqual(payload["bluetooth"]["devices"][0]["name"], "speaker")
        self.assertNotIn("system", payload)
        self.assertNotIn("processes", payload)

    async def test_camera_catalog_uses_runtime_daemon_url_and_getter(self) -> None:
        async def fake_get_json(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            if url == "http://daemon/api/camera/specs":
                return True, {"available_resolutions": [{"width": 640, "height": 480, "fps": 30}]}
            if url == "http://daemon/api/media/status":
                return True, {"available": True, "released": False, "no_media": False}
            if url == "http://daemon/api/media/recordings/status":
                return True, {"ok": True, "videoBuffers": 2, "audioBuffers": 1}
            if url == "http://daemon/api/media/stream-quality":
                return True, {"width": 640, "height": 480, "fps": 30}
            self.fail(f"unexpected daemon URL {url}")

        patch_module = SimpleNamespace(DAEMON_URL="http://daemon", get_json=fake_get_json)
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state(), patch_module=patch_module)  # type: ignore[arg-type]

        async with httpx.AsyncClient() as client:
            catalog = await runtime.camera_catalog(client)

        self.assertEqual(catalog["activeCameraId"], "daemon-webrtc")
        self.assertEqual(catalog["sources"][0]["width"], 640)

    def test_core_helper_exports_are_retired_from_app_module_lazy_exports(self) -> None:
        assert_app_module_names_absent(
            self,
            (
                "camera_catalog",
                "first_resolution",
                "normalize_robot",
                "health",
                "diagnostic_payload",
                "snapshot",
                "runtime_mode",
                "reject_deep_standby",
            ),
        )

    async def test_route_runtime_core_methods_keep_old_patch_overrides(self) -> None:
        original_daemon_url_present = "DAEMON_URL" in vars(app_module)
        original_daemon_url = vars(app_module).get("DAEMON_URL")
        original_get_json_present = "get_json" in vars(app_module)
        original_get_json = vars(app_module).get("get_json")
        original_runtime_mode_present = "runtime_mode" in vars(app_module)
        original_runtime_mode = vars(app_module).get("runtime_mode")

        async def fake_get_json(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            if url == "http://daemon/api/camera/specs":
                return True, {"available_resolutions": [{"width": 800, "height": 600, "fps": 25}]}
            if url == "http://daemon/api/media/status":
                return True, {"available": True, "released": False, "no_media": False}
            if url == "http://daemon/api/media/recordings/status":
                return True, {"ok": True, "videoBuffers": 2, "audioBuffers": 1}
            if url == "http://daemon/api/media/stream-quality":
                return True, {"width": 800, "height": 600, "fps": 25}
            self.fail(f"unexpected daemon URL {url}")

        async def active_runtime() -> str:
            return "active"

        try:
            app_module.DAEMON_URL = "http://daemon"
            app_module.get_json = fake_get_json  # type: ignore[assignment]

            self.assertEqual(diagnostic_payload(True, {"value": 1}), {"ok": True, "payload": {"value": 1}})
            self.assertEqual(first_resolution({"available_resolutions": [{"width": 1, "height": 2, "fps": 3}]}), {"width": 1, "height": 2, "fps": 3})
            self.assertIsInstance(normalize_robot({}, {}), dict)
            self.assertTrue(callable(app_module.APP_ROUTE_RUNTIME.health))
            self.assertTrue(callable(app_module.APP_ROUTE_RUNTIME.runtime_mode))

            async with httpx.AsyncClient() as client:
                catalog = await app_module.APP_ROUTE_RUNTIME.camera_catalog(client)
            self.assertEqual(catalog["sources"][0]["width"], 800)

            app_module.runtime_mode = active_runtime  # type: ignore[assignment]
            await app_module.APP_ROUTE_RUNTIME.reject_deep_standby("allowed")
        finally:
            if original_daemon_url_present:
                app_module.DAEMON_URL = original_daemon_url
            elif "DAEMON_URL" in vars(app_module):
                delattr(app_module, "DAEMON_URL")
            if original_get_json_present:
                app_module.get_json = original_get_json
            elif "get_json" in vars(app_module):
                delattr(app_module, "get_json")
            if original_runtime_mode_present:
                app_module.runtime_mode = original_runtime_mode
            elif "runtime_mode" in vars(app_module):
                delattr(app_module, "runtime_mode")


if __name__ == "__main__":
    unittest.main()
