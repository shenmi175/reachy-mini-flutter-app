from __future__ import annotations

import asyncio
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.testclient import TestClient  # noqa: E402

import reachy_control_agent.app as app_module  # noqa: E402


class FakeBluetoothAudio:
    def __init__(self) -> None:
        self.default_route_id = ""
        self.actions: list[tuple[str, str]] = []
        self.pairing_stopped = False
        self.connected_disconnected = False

    async def bluetooth_status(self) -> dict[str, Any]:
        return {
            "available": True,
            "controller": {"powered": True, "discoverable": False, "pairable": False},
            "pairing": {"active": False, "secondsRemaining": 0},
            "backend": {"mode": "bluealsa", "strategy": "agent-diagnostics-official-daemon"},
            "errors": [],
        }

    async def bluetooth_devices(self) -> dict[str, Any]:
        return {"devices": [{"address": "11:22:33:44:55:66", "name": "Phone", "connected": True}], "errors": []}

    async def start_pairing(self, duration_seconds: int = 120) -> dict[str, Any]:
        return {"ok": True, "pairing": {"active": True, "secondsRemaining": duration_seconds}, "errors": []}

    async def stop_pairing(self) -> dict[str, Any]:
        self.pairing_stopped = True
        return {"ok": True, "pairing": {"active": False, "secondsRemaining": 0}, "errors": []}

    async def device_action(self, action: str, address: str) -> dict[str, Any]:
        self.actions.append((action, address))
        return {"ok": True, "action": action, "address": address}

    async def audio_routes(self) -> dict[str, Any]:
        return {
            "backend": {"mode": "bluealsa", "strategy": "agent-diagnostics-official-daemon"},
            "routes": [{"id": "bluealsa-reachy-speaker", "name": "Bluetooth A2DP diagnostics", "default": False, "available": False, "kind": "diagnostic-only", "isReachySpeaker": True}],
            "mixer": {"running": False, "available": True},
            "audiblePathReady": False,
            "errors": [],
        }

    async def audio_diagnostics(self) -> dict[str, Any]:
        return {
            "ok": False,
            "mixer": {"running": False, "available": True},
            "activeStream": None,
            "audiblePathReady": False,
            "errors": [{"code": "bluetooth_connected_no_audio_stream", "message": "no stream"}],
        }

    async def set_default_audio_route(self, route_id: str) -> dict[str, Any]:
        self.default_route_id = route_id
        return {"ok": False, "routeId": route_id, "error": "unsupported_route"}

    async def disconnect_connected_devices(self) -> dict[str, Any]:
        self.connected_disconnected = True
        return {"ok": True, "devices": [{"address": "11:22:33:44:55:66"}], "errors": []}


class ControlAgentBluetoothEndpointTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_service_present = "bluetooth_audio" in vars(app_module)
        self.original_service = vars(app_module).get("bluetooth_audio")
        self.original_runtime_mode_present = "runtime_mode" in vars(app_module)
        self.original_runtime_mode = vars(app_module).get("runtime_mode")
        self.fake_service = FakeBluetoothAudio()
        app_module.bluetooth_audio = self.fake_service

        async def active_runtime() -> str:
            return "active"

        app_module.runtime_mode = active_runtime
        self.client = TestClient(app_module.app)

    def tearDown(self) -> None:
        if self.original_service_present:
            app_module.bluetooth_audio = self.original_service
        elif "bluetooth_audio" in vars(app_module):
            delattr(app_module, "bluetooth_audio")
        if self.original_runtime_mode_present:
            app_module.runtime_mode = self.original_runtime_mode
        elif "runtime_mode" in vars(app_module):
            delattr(app_module, "runtime_mode")

    def test_retired_v1_bluetooth_read_endpoints_are_not_main_paths(self) -> None:
        status = self.client.get("/api/v1/bluetooth/status")
        devices = self.client.get("/api/v1/bluetooth/devices")
        self.assertEqual(status.status_code, 404)
        self.assertEqual(devices.status_code, 404)

    def test_v2_bluetooth_audio_read_endpoints_return_envelopes(self) -> None:
        bluetooth_status = self.client.get("/api/v2/bluetooth/status")
        bluetooth_devices = self.client.get("/api/v2/bluetooth/devices")
        audio_routes = self.client.get("/api/v2/audio/routes")
        audio_diagnostics = self.client.get("/api/v2/audio/diagnostics")

        self.assertEqual(bluetooth_status.status_code, 200)
        self.assertTrue(bluetooth_status.json()["ok"])
        self.assertEqual(bluetooth_status.json()["meta"]["module"], "bluetooth")
        self.assertEqual(bluetooth_status.json()["data"]["backend"]["mode"], "bluealsa")
        self.assertEqual(bluetooth_devices.status_code, 200)
        self.assertEqual(bluetooth_devices.json()["meta"]["module"], "bluetooth")
        self.assertEqual(bluetooth_devices.json()["data"]["devices"][0]["address"], "11:22:33:44:55:66")
        self.assertEqual(audio_routes.status_code, 200)
        self.assertTrue(audio_routes.json()["ok"])
        self.assertEqual(audio_routes.json()["meta"]["module"], "audio")
        self.assertEqual(audio_routes.json()["data"]["routes"][0]["id"], "bluealsa-reachy-speaker")
        self.assertEqual(audio_diagnostics.status_code, 200)
        self.assertEqual(audio_diagnostics.json()["meta"]["module"], "audio")
        self.assertEqual(audio_diagnostics.json()["data"]["errors"][0]["code"], "bluetooth_connected_no_audio_stream")

    def test_v2_pairing_start_command_defaults_to_120_seconds(self) -> None:
        response = self.client.post("/api/v2/commands", json={"id": "bluetooth.pairing_start", "params": {}})
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["data"]["commandId"], "bluetooth.pairing_start")
        self.assertEqual(body["data"]["data"]["pairing"]["secondsRemaining"], 120)

    def test_v2_command_starts_bluetooth_pairing(self) -> None:
        response = self.client.post(
            "/api/v2/commands",
            json={"id": "bluetooth.pairing_start", "params": {"durationSeconds": 60}},
        )

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "commands")
        self.assertEqual(body["data"]["commandId"], "bluetooth.pairing_start")
        self.assertEqual(body["data"]["data"]["pairing"]["secondsRemaining"], 60)

    def test_retired_v1_bluetooth_control_routes_are_not_control_paths(self) -> None:
        async def deep_standby_runtime() -> str:
            return "deep_standby"

        app_module.runtime_mode = deep_standby_runtime
        blocked = self.client.post("/api/v1/bluetooth/devices/11:22:33:44:55:66/connect")
        allowed = self.client.post("/api/v1/bluetooth/devices/11:22:33:44:55:66/disconnect")
        pairing = self.client.post("/api/v1/bluetooth/pairing/start")
        self.assertEqual(blocked.status_code, 404)
        self.assertEqual(allowed.status_code, 404)
        self.assertEqual(pairing.status_code, 404)
        self.assertEqual(self.fake_service.actions, [])

    def test_v2_command_blocks_bluetooth_connect_but_allows_disconnect_in_deep_standby(self) -> None:
        async def deep_standby_runtime() -> str:
            return "deep_standby"

        app_module.runtime_mode = deep_standby_runtime
        blocked = self.client.post(
            "/api/v2/commands",
            json={"id": "bluetooth.device_connect", "params": {"address": "11:22:33:44:55:66"}},
        )
        allowed = self.client.post(
            "/api/v2/commands",
            json={"id": "bluetooth.device_disconnect", "params": {"address": "11:22:33:44:55:66"}},
        )

        self.assertEqual(blocked.status_code, 200)
        self.assertFalse(blocked.json()["ok"])
        self.assertEqual(blocked.json()["error"]["code"], "command_failed")
        self.assertEqual(blocked.json()["error"]["detail"]["data"]["statusCode"], 409)
        self.assertEqual(allowed.status_code, 200)
        self.assertTrue(allowed.json()["ok"])
        self.assertEqual(allowed.json()["data"]["data"]["action"], "disconnect")
        self.assertEqual(self.fake_service.actions[-1], ("disconnect", "11:22:33:44:55:66"))

    def test_retired_v1_audio_default_route_endpoint_is_not_a_control_path(self) -> None:
        response = self.client.post("/api/v1/audio/routes/default", json={"routeId": "58"})
        self.assertEqual(response.status_code, 404)
        self.assertEqual(self.fake_service.default_route_id, "")

    def test_v2_command_reports_audio_default_route_unsupported(self) -> None:
        response = self.client.post(
            "/api/v2/commands",
            json={"id": "audio.route_default", "params": {"routeId": "58"}},
        )

        self.assertEqual(response.status_code, 200)
        self.assertFalse(response.json()["ok"])
        self.assertEqual(self.fake_service.default_route_id, "58")
        self.assertEqual(response.json()["error"]["code"], "command_failed")
        self.assertEqual(response.json()["error"]["detail"]["data"]["error"], "unsupported_route")

    def test_retired_v1_audio_diagnostics_and_mixer_restart_endpoints_are_not_main_paths(self) -> None:
        diagnostics = self.client.get("/api/v1/audio/diagnostics")
        restart = self.client.post("/api/v1/audio/mixer/restart")
        repair = self.client.post("/api/v1/audio/repair/restart-user-audio")
        self.assertEqual(diagnostics.status_code, 404)
        self.assertEqual(restart.status_code, 404)
        self.assertEqual(repair.status_code, 404)

    def test_live_topic_payload_supports_bluetooth_and_audio(self) -> None:
        data = {"bluetooth": {"available": True}, "audio": {"routes": []}}
        self.assertEqual(app_module.APP_ROUTE_RUNTIME.live_topic_payload(data, "bluetooth"), {"available": True})
        self.assertEqual(app_module.APP_ROUTE_RUNTIME.live_topic_payload(data, "audio"), {"routes": []})

    def test_deep_standby_stops_pairing_and_disconnects_bluetooth_audio(self) -> None:
        runtime = app_module.APP_ROUTE_RUNTIME
        original_sleep_policy_present = "apply_sleep_policy" in vars(runtime)
        original_sleep_policy = vars(runtime).get("apply_sleep_policy")
        original_post_json_present = "post_json" in vars(runtime)
        original_post_json = vars(runtime).get("post_json")
        original_asyncio_present = "asyncio" in vars(app_module)
        original_asyncio = vars(app_module).get("asyncio")

        async def fake_sleep_policy(client: Any, params: dict[str, Any]) -> tuple[bool, Any]:
            return True, {"ok": True}

        async def fake_post_json(client: Any, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            return True, {"url": url, "payload": payload}

        async def fake_sleep(seconds: float) -> None:
            return None

        object.__setattr__(runtime, "apply_sleep_policy", fake_sleep_policy)
        object.__setattr__(runtime, "post_json", fake_post_json)
        app_module.asyncio = SimpleNamespace(sleep=fake_sleep)
        try:
            ok, details = asyncio.run(runtime.deep_standby(object(), {}))
        finally:
            if original_sleep_policy_present:
                object.__setattr__(runtime, "apply_sleep_policy", original_sleep_policy)
            elif "apply_sleep_policy" in vars(runtime):
                delattr(runtime, "apply_sleep_policy")
            if original_post_json_present:
                object.__setattr__(runtime, "post_json", original_post_json)
            elif "post_json" in vars(runtime):
                delattr(runtime, "post_json")
            if original_asyncio_present:
                app_module.asyncio = original_asyncio
            elif "asyncio" in vars(app_module):
                delattr(app_module, "asyncio")

        self.assertTrue(ok)
        self.assertTrue(self.fake_service.pairing_stopped)
        self.assertTrue(self.fake_service.connected_disconnected)
        self.assertIn("bluetooth_disconnect", details)


if __name__ == "__main__":
    unittest.main()
