from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.audio_route import AudioRouteService  # noqa: E402
from reachy_control_agent.services.bluetooth_route import BluetoothRouteService  # noqa: E402


class FakeBluetoothAudioService:
    def __init__(self) -> None:
        self.calls: list[str] = []

    async def audio_routes(self) -> dict[str, Any]:
        self.calls.append("audio_routes")
        return {"routes": [{"id": "58"}], "errors": []}

    async def audio_diagnostics(self) -> dict[str, Any]:
        self.calls.append("audio_diagnostics")
        return {"ok": True, "errors": []}

    async def bluetooth_status(self) -> dict[str, Any]:
        self.calls.append("bluetooth_status")
        return {"available": True, "backend": {"mode": "pipewire"}}

    async def bluetooth_devices(self) -> dict[str, Any]:
        self.calls.append("bluetooth_devices")
        return {"devices": [{"address": "11:22:33:44:55:66"}], "errors": []}


class AudioBluetoothRouteServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_audio_route_service_returns_audio_envelopes(self) -> None:
        backend = FakeBluetoothAudioService()
        service = AudioRouteService(lambda: backend)  # type: ignore[arg-type]

        routes = await service.routes()
        diagnostics = await service.diagnostics()

        self.assertTrue(routes["ok"])
        self.assertEqual(routes["meta"]["module"], "audio")
        self.assertEqual(routes["data"]["routes"][0]["id"], "58")
        self.assertEqual(diagnostics["meta"]["module"], "audio")
        self.assertEqual(backend.calls, ["audio_routes", "audio_diagnostics"])

    async def test_bluetooth_route_service_returns_bluetooth_envelopes(self) -> None:
        backend = FakeBluetoothAudioService()
        service = BluetoothRouteService(lambda: backend)  # type: ignore[arg-type]

        status = await service.status()
        devices = await service.devices()

        self.assertTrue(status["ok"])
        self.assertEqual(status["meta"]["module"], "bluetooth")
        self.assertEqual(status["data"]["backend"]["mode"], "pipewire")
        self.assertEqual(devices["meta"]["module"], "bluetooth")
        self.assertEqual(devices["data"]["devices"][0]["address"], "11:22:33:44:55:66")
        self.assertEqual(backend.calls, ["bluetooth_status", "bluetooth_devices"])


if __name__ == "__main__":
    unittest.main()
