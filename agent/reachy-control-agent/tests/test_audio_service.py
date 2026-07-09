from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.audio import (  # noqa: E402
    audio_path_ready,
    build_repair_actions,
    parse_bluealsa_pcm_list,
)


class AudioServiceModelTests(unittest.TestCase):
    def test_audio_service_owns_route_and_bluealsa_parsers(self) -> None:
        pcms = parse_bluealsa_pcm_list("/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n")

        self.assertEqual(pcms[0]["address"], "11:22:33:44:55:66")
        self.assertEqual(pcms[0]["profile"], "a2dp")
        self.assertEqual(pcms[0]["direction"], "source")

    def test_audio_service_owns_path_readiness_and_repair_actions(self) -> None:
        ready = audio_path_ready(
            {"reachySpeaker": {"alsaDevicePresent": True}},
            {"serviceActive": True, "playerActive": False, "activePcms": [{"id": "pcm"}]},
            {"supported": True, "running": True, "bluetooth": {"running": True, "active": True}},
        )
        actions = build_repair_actions(
            {"systemctl": True, "bluetoothctl": True, "bluealsa": False},
            {"alsaDevicePresent": False},
        )

        self.assertTrue(ready)
        action_ids = [action["id"] for action in actions]
        self.assertNotIn("restart_user_audio", action_ids)
        self.assertIn("install_bluealsa_tools", action_ids)
        self.assertIn("verify_reachy_alsa_sink", action_ids)

    def test_audio_path_not_ready_when_official_daemon_mixer_is_unsupported(self) -> None:
        ready = audio_path_ready(
            {"reachySpeaker": {"alsaDevicePresent": True}},
            {"serviceActive": True, "playerActive": False, "activePcms": [{"id": "pcm"}]},
            {"running": True, "bluetooth": {"running": True, "active": True}},
            [{"pid": 42, "ownerKind": "daemon-media", "command": "reachy_mini.daemon"}],
        )

        self.assertFalse(ready)

    def test_audio_path_not_ready_when_legacy_direct_speaker_holds_output_pcm(self) -> None:
        ready = audio_path_ready(
            {"reachySpeaker": {"alsaDevicePresent": True}},
            {"serviceActive": True, "playerActive": False, "activePcms": [{"id": "pcm"}]},
            {"supported": True, "running": True, "bluetooth": {"running": True, "active": True}},
            [{"pid": 42, "ownerKind": "legacy-direct-speaker", "command": "bluealsa-aplay"}],
        )

        self.assertFalse(ready)


if __name__ == "__main__":
    unittest.main()
