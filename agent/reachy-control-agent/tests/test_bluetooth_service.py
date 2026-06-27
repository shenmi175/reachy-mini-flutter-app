from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.bluetooth import (  # noqa: E402
    bluetooth_action_spec,
    latest_passkey,
    normalize_mac_address,
    pairing_prompt_marker,
    parse_bluetoothctl_devices,
    parse_bluetoothctl_info,
    parse_bluetoothctl_show,
)


class BluetoothServiceModelTests(unittest.TestCase):
    def test_bluetooth_service_owns_controller_device_and_pairing_parsers(self) -> None:
        controller = parse_bluetoothctl_show(
            "Controller AA:BB:CC:DD:EE:FF reachy-mini\n"
            "\tName: reachy-mini\n"
            "\tAlias: reachy-mini\n"
            "\tPowered: yes\n"
            "\tDiscoverable: no\n"
            "\tPairable: yes\n",
        )
        devices = parse_bluetoothctl_devices("Device 11:22:33:44:55:66 Phone\nDevice AA-BB-CC-DD-EE-FF Laptop\n")
        details = parse_bluetoothctl_info(
            "Device 11:22:33:44:55:66 (public)\n"
            "\tName: Phone\n"
            "\tPaired: yes\n"
            "\tTrusted: no\n"
            "\tConnected: yes\n"
            "\tUUID: Audio Sink (0000110b-0000-1000-8000-00805f9b34fb)\n"
            "\tBattery Percentage: 0x64 (100)\n",
        )

        self.assertEqual(controller["address"], "AA:BB:CC:DD:EE:FF")
        self.assertTrue(controller["powered"])
        self.assertEqual([device["address"] for device in devices], ["11:22:33:44:55:66", "AA:BB:CC:DD:EE:FF"])
        self.assertEqual(details["name"], "Phone")
        self.assertTrue(details["supportsA2dp"])
        self.assertEqual(details["battery"], 100)

    def test_bluetooth_service_owns_address_action_and_pairing_prompt_helpers(self) -> None:
        command, success_patterns = bluetooth_action_spec("connect")
        prompt = "Confirm passkey 133055 (yes/no):"

        self.assertEqual(normalize_mac_address("aa-bb-cc-dd-ee-ff"), "AA:BB:CC:DD:EE:FF")
        self.assertEqual(command, "connect")
        self.assertIn("connection successful", success_patterns)
        self.assertEqual(latest_passkey(prompt), "133055")
        self.assertEqual(pairing_prompt_marker(prompt), "passkey:133055")
        with self.assertRaises(ValueError):
            normalize_mac_address("not-a-mac")
        with self.assertRaises(ValueError):
            bluetooth_action_spec("scan")


if __name__ == "__main__":
    unittest.main()
