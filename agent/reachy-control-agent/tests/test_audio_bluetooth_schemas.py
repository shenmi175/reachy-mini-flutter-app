from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.schemas.audio import (  # noqa: E402
    AudioDiagnosticsEnvelope,
    AudioRoutesEnvelope,
    audio_diagnostics_payload,
    audio_routes_payload,
)
from reachy_control_agent.schemas.bluetooth import (  # noqa: E402
    BluetoothDevicesEnvelope,
    BluetoothStatusEnvelope,
    bluetooth_devices_payload,
    bluetooth_status_payload,
)


class AudioBluetoothSchemasTests(unittest.TestCase):
    def test_audio_routes_payload_keeps_route_and_extension_fields(self) -> None:
        payload = audio_routes_payload(
            {
                "routes": [{"id": "58", "name": "reachymini_audio_sink", "custom": "route"}],
                "defaultRouteId": "58",
                "audiblePathReady": True,
                "customAudio": {"source": "test"},
            }
        )

        self.assertEqual(payload["routes"][0]["id"], "58")
        self.assertEqual(payload["routes"][0]["custom"], "route")
        self.assertEqual(payload["defaultRouteId"], "58")
        self.assertTrue(payload["audiblePathReady"])
        self.assertEqual(payload["customAudio"]["source"], "test")

    def test_audio_diagnostics_payload_keeps_connected_devices(self) -> None:
        payload = audio_diagnostics_payload(
            {
                "ok": True,
                "connectedDevices": [{"address": "11:22:33:44:55:66", "activeAudio": True}],
                "activeStream": {"id": "pcm0"},
            }
        )

        self.assertTrue(payload["ok"])
        self.assertEqual(payload["connectedDevices"][0]["address"], "11:22:33:44:55:66")
        self.assertEqual(payload["activeStream"]["id"], "pcm0")

    def test_bluetooth_status_payload_keeps_pairing_and_devices(self) -> None:
        payload = bluetooth_status_payload(
            {
                "available": True,
                "pairing": {"active": True, "secondsRemaining": 30},
                "connectedDevices": [{"address": "11:22:33:44:55:66", "connected": True}],
                "controllerExtra": "kept",
            }
        )

        self.assertTrue(payload["available"])
        self.assertTrue(payload["pairing"]["active"])
        self.assertEqual(payload["connectedDevices"][0]["address"], "11:22:33:44:55:66")
        self.assertEqual(payload["controllerExtra"], "kept")

    def test_bluetooth_devices_payload_keeps_device_details(self) -> None:
        payload = bluetooth_devices_payload(
            {
                "devices": [{"address": "11:22:33:44:55:66", "name": "Phone", "battery": 80}],
                "timestamp": 123,
            }
        )

        self.assertEqual(payload["devices"][0]["name"], "Phone")
        self.assertEqual(payload["devices"][0]["battery"], 80)
        self.assertEqual(payload["timestamp"], 123)

    def test_audio_and_bluetooth_envelopes_use_typed_payloads(self) -> None:
        audio_routes = AudioRoutesEnvelope(ok=True, data={"routes": [{"id": "58"}]}, meta={"ts": 1, "module": "audio"})
        audio_diagnostics = AudioDiagnosticsEnvelope(ok=True, data={"ok": True}, meta={"ts": 1, "module": "audio"})
        bluetooth_status = BluetoothStatusEnvelope(ok=True, data={"available": True}, meta={"ts": 1, "module": "bluetooth"})
        bluetooth_devices = BluetoothDevicesEnvelope(ok=True, data={"devices": [{"address": "11:22:33:44:55:66"}]}, meta={"ts": 1, "module": "bluetooth"})

        self.assertEqual(audio_routes.data.routes[0].id, "58")
        self.assertTrue(audio_diagnostics.data.ok)
        self.assertTrue(bluetooth_status.data.available)
        self.assertEqual(bluetooth_devices.data.devices[0].address, "11:22:33:44:55:66")


if __name__ == "__main__":
    unittest.main()
