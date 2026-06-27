from __future__ import annotations

import importlib
import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from reachy_control_agent.routers.audio import create_audio_router  # noqa: E402
from reachy_control_agent.routers.bluetooth import create_bluetooth_router  # noqa: E402


class FakeBluetoothAudioService:
    def __init__(self) -> None:
        self.actions: list[tuple[str, Any]] = []

    async def bluetooth_status(self) -> dict[str, Any]:
        self.actions.append(("bluetooth_status", None))
        return {"available": True, "backend": {"mode": "pipewire"}}

    async def bluetooth_devices(self) -> dict[str, Any]:
        self.actions.append(("bluetooth_devices", None))
        return {"devices": [{"address": "11:22:33:44:55:66", "connected": True}], "errors": []}

    async def start_pairing(self, duration_seconds: int = 120) -> dict[str, Any]:
        self.actions.append(("start_pairing", duration_seconds))
        return {"ok": True, "pairing": {"active": True, "secondsRemaining": duration_seconds}}

    async def stop_pairing(self) -> dict[str, Any]:
        self.actions.append(("stop_pairing", None))
        return {"ok": True, "pairing": {"active": False}}

    async def device_action(self, action: str, address: str) -> dict[str, Any]:
        self.actions.append(("device_action", {"action": action, "address": address}))
        return {"ok": True, "action": action, "address": address}

    async def audio_routes(self) -> dict[str, Any]:
        self.actions.append(("audio_routes", None))
        return {"routes": [{"id": "58", "name": "reachymini_audio_sink"}], "errors": []}

    async def audio_diagnostics(self) -> dict[str, Any]:
        self.actions.append(("audio_diagnostics", None))
        return {"ok": True, "errors": []}

    async def set_default_audio_route(self, route_id: str) -> dict[str, Any]:
        self.actions.append(("set_default_audio_route", route_id))
        return {"ok": True, "routeId": route_id}

    async def restart_bluetooth_mixer(self) -> dict[str, Any]:
        self.actions.append(("restart_bluetooth_mixer", None))
        return {"ok": True, "mixer": {"running": True}}

    async def restart_user_audio(self) -> dict[str, Any]:
        self.actions.append(("restart_user_audio", None))
        return {"ok": True, "errors": []}


class BluetoothRouterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.service = FakeBluetoothAudioService()
        self.guards: list[str] = []

        async def reject_deep_standby(message: str) -> None:
            self.guards.append(message)

        app = FastAPI()
        app.include_router(create_bluetooth_router(lambda: self.service))
        self.client = TestClient(app)

    def test_bluetooth_router_owns_v2_status_and_devices(self) -> None:
        status = self.client.get("/api/v2/bluetooth/status")
        devices = self.client.get("/api/v2/bluetooth/devices")

        self.assertEqual(status.status_code, 200)
        self.assertTrue(status.json()["ok"])
        self.assertEqual(status.json()["meta"]["module"], "bluetooth")
        self.assertEqual(devices.json()["data"]["devices"][0]["address"], "11:22:33:44:55:66")
        self.assertEqual(self.guards, [])
        self.assertEqual(
            self.service.actions,
            [
                ("bluetooth_status", None),
                ("bluetooth_devices", None),
            ],
        )

    def test_legacy_bluetooth_action_routes_are_retired(self) -> None:
        pairing = self.client.post("/api/v1/bluetooth/pairing/start", json={"durationSeconds": 60})
        connect = self.client.post("/api/v1/bluetooth/devices/11:22:33:44:55:66/connect")
        disconnect = self.client.post("/api/v1/bluetooth/devices/11:22:33:44:55:66/disconnect")

        self.assertEqual(pairing.status_code, 404)
        self.assertEqual(connect.status_code, 404)
        self.assertEqual(disconnect.status_code, 404)
        self.assertEqual(self.guards, [])
        self.assertEqual(self.service.actions, [])

    def test_bluetooth_openapi_uses_domain_response_models(self) -> None:
        schemas = self.client.get("/openapi.json").json()["components"]["schemas"]

        self.assertIn("BluetoothStatusEnvelope", schemas)
        self.assertIn("BluetoothDevicesEnvelope", schemas)
        self.assertIn("BluetoothStatusPayload", schemas)
        self.assertIn("BluetoothDevicesPayload", schemas)


class AudioRouterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.service = FakeBluetoothAudioService()
        self.guards: list[str] = []

        async def reject_deep_standby(message: str) -> None:
            self.guards.append(message)

        app = FastAPI()
        app.include_router(create_audio_router(lambda: self.service))
        self.client = TestClient(app)

    def test_audio_router_owns_v2_routes_and_diagnostics(self) -> None:
        routes = self.client.get("/api/v2/audio/routes")
        diagnostics = self.client.get("/api/v2/audio/diagnostics")

        self.assertEqual(routes.status_code, 200)
        self.assertEqual(routes.json()["meta"]["module"], "audio")
        self.assertEqual(routes.json()["data"]["routes"][0]["id"], "58")
        self.assertEqual(diagnostics.json()["meta"]["module"], "audio")
        self.assertEqual(self.guards, [])
        self.assertEqual(
            self.service.actions,
            [
                ("audio_routes", None),
                ("audio_diagnostics", None),
            ],
        )

    def test_legacy_audio_control_routes_are_retired(self) -> None:
        default_route = self.client.post("/api/v1/audio/routes/default", json={"routeId": "58"})
        mixer = self.client.post("/api/v1/audio/mixer/restart")
        repair = self.client.post("/api/v1/audio/repair/restart-user-audio")

        self.assertEqual(default_route.status_code, 404)
        self.assertEqual(mixer.status_code, 404)
        self.assertEqual(repair.status_code, 404)
        self.assertEqual(self.guards, [])
        self.assertEqual(self.service.actions, [])

    def test_audio_openapi_uses_domain_response_models(self) -> None:
        schemas = self.client.get("/openapi.json").json()["components"]["schemas"]

        self.assertIn("AudioRoutesEnvelope", schemas)
        self.assertIn("AudioDiagnosticsEnvelope", schemas)
        self.assertIn("AudioRoutesPayload", schemas)
        self.assertIn("AudioDiagnosticsPayload", schemas)


class BluetoothAudioCompatibilityRouterTests(unittest.TestCase):
    def test_compatibility_router_is_removed(self) -> None:
        with self.assertRaises(ModuleNotFoundError):
            importlib.import_module("reachy_control_agent.routers.bluetooth_audio")


if __name__ == "__main__":
    unittest.main()
