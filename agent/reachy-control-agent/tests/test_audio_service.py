from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.audio import (  # noqa: E402
    audio_path_ready,
    build_repair_actions,
    parse_bluealsa_pcm_list,
    parse_wpctl_status,
)


class AudioServiceModelTests(unittest.TestCase):
    def test_audio_service_owns_route_and_bluealsa_parsers(self) -> None:
        routes = parse_wpctl_status(
            "Audio\n"
            "  Sinks:\n"
            "  *   45. Built-in Audio Analog Stereo [vol: 0.40]\n"
            "      58. reachymini_audio_sink [vol: 1.00]\n"
            "  Sources:\n",
        )
        pcms = parse_bluealsa_pcm_list("/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n")

        self.assertEqual(routes[0]["id"], "45")
        self.assertTrue(routes[0]["default"])
        self.assertTrue(routes[1]["isReachySpeaker"])
        self.assertEqual(pcms[0]["address"], "11:22:33:44:55:66")
        self.assertEqual(pcms[0]["profile"], "a2dp")
        self.assertEqual(pcms[0]["direction"], "source")

    def test_audio_service_owns_path_readiness_and_repair_actions(self) -> None:
        ready = audio_path_ready(
            {"reachySpeaker": {"alsaDevicePresent": True}},
            {"serviceActive": True, "playerActive": True, "activePcms": [{"id": "pcm"}]},
            {"running": False},
        )
        actions = build_repair_actions(
            {"systemctl": True, "bluetoothctl": True, "bluealsa": False, "bluealsaAplay": False, "wpctl": True, "pwCli": True, "pipewirePulse": True, "wireplumber": True, "libspaBluetooth": False},
            {"alsaDevicePresent": False},
        )

        self.assertTrue(ready)
        action_ids = [action["id"] for action in actions]
        self.assertIn("restart_user_audio", action_ids)
        self.assertIn("install_bluealsa_tools", action_ids)
        self.assertIn("install_pipewire_bluetooth_spa", action_ids)
        self.assertIn("verify_reachy_alsa_sink", action_ids)


if __name__ == "__main__":
    unittest.main()
