from __future__ import annotations

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.audio_runtime import BluetoothAudioRuntimeService  # noqa: E402
from reachy_control_agent.services.controlled_commands import CommandOutput  # noqa: E402


class FakeRunner:
    def __init__(self, tools: set[str] | None = None, bluealsa_pcms: str | None = None) -> None:
        self.calls: list[list[str]] = []
        self.tools = tools or {"bluetoothctl", "systemctl"}
        self.bluealsa_pcms = bluealsa_pcms or ""

    def exists(self, command: str) -> bool:
        return command in self.tools

    async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
        self.calls.append(argv)
        if argv == ["bluealsa-cli", "list-pcms"]:
            return CommandOutput(argv, 0, self.bluealsa_pcms)
        if argv == ["systemctl", "is-active", "bluealsa.service"]:
            return CommandOutput(argv, 0, "active\n")
        if argv == ["systemctl", "is-active", "bluealsa-aplay.service"]:
            return CommandOutput(argv, 3, "inactive\n")
        if argv == ["systemctl", "is-enabled", "bluealsa.service"]:
            return CommandOutput(argv, 0, "enabled\n")
        if argv == ["systemctl", "is-enabled", "bluealsa-aplay.service"]:
            return CommandOutput(argv, 1, "disabled\n")
        return CommandOutput(argv, 0, "ok")


class FakeMixer:
    def __init__(self, status: dict | None = None) -> None:
        self._status = status or {"available": True, "running": False, "errors": []}

    async def status(self) -> dict:
        return self._status


class BluetoothAudioRuntimeServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_detect_backend_prefers_bluealsa_when_available(self) -> None:
        runner = FakeRunner(tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"})
        service = BluetoothAudioRuntimeService(runner=runner, mixer=FakeMixer(), now=lambda: 1000.0)  # type: ignore[arg-type]

        backend = await service.detect_audio_backend(
            detect_reachy_speaker_files_fn=lambda: {"alsaDevicePresent": True},
        )

        self.assertEqual(backend["mode"], "bluealsa")
        self.assertEqual([error["code"] for error in backend["errors"]], [])

    async def test_audio_routes_rejects_non_bluealsa_backend(self) -> None:
        service = BluetoothAudioRuntimeService(runner=FakeRunner(), mixer=FakeMixer(), now=lambda: 1000.0)  # type: ignore[arg-type]
        backend = {"mode": "unsupported", "errors": [], "repairActions": []}

        payload = await service.audio_routes(backend)

        self.assertIsNone(payload["defaultRouteId"])
        self.assertIsNone(payload["reachySpeakerRouteId"])
        self.assertEqual(payload["routes"], [])
        self.assertIn("unsupported_audio_backend", [error["code"] for error in payload["errors"]])

    async def test_bluealsa_playback_reports_active_streams(self) -> None:
        runner = FakeRunner(
            tools={"bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioRuntimeService(runner=runner, mixer=FakeMixer(), now=lambda: 1000.0)  # type: ignore[arg-type]

        payload = await service.bluealsa_playback_status()

        self.assertTrue(payload["serviceActive"])
        self.assertFalse(payload["playerActive"])
        self.assertTrue(payload["streamActive"])
        self.assertEqual(payload["activePcms"][0]["address"], "11:22:33:44:55:66")

    async def test_restart_user_audio_uses_supported_service_sets(self) -> None:
        runner = FakeRunner(tools={"bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"})
        service = BluetoothAudioRuntimeService(runner=runner, mixer=FakeMixer(), now=lambda: 1000.0)  # type: ignore[arg-type]

        payload = await service.restart_user_audio()

        self.assertTrue(payload["ok"])
        self.assertIn(["systemctl", "daemon-reload"], runner.calls)
        self.assertIn(["systemctl", "restart", "bluealsa.service"], runner.calls)
        self.assertIn(["systemctl", "disable", "--now", "bluealsa-aplay.service"], runner.calls)
        self.assertIn(["systemctl", "--user", "mask", "--now", "pipewire.service"], runner.calls)
        self.assertIn(["systemctl", "--user", "mask", "--now", "pipewire.socket"], runner.calls)

    async def test_audio_diagnostics_reports_hard_load_risk(self) -> None:
        runner = FakeRunner(
            tools={"bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_C8_68_DE_49_E8_08/a2dpsrc/sink\n",
        )
        mixer = FakeMixer(
            {
                "available": True,
                "running": True,
                "errors": [],
                "activeSources": 2,
                "bluetooth": {
                    "kind": "bluetooth",
                    "running": True,
                    "active": True,
                    "bufferGapCount": 2,
                    "maxBufferGapMs": 620,
                    "eventCounts": {"queue_underrun": 1},
                },
                "webrtc": [{"kind": "webrtc", "running": True, "active": True}],
            }
        )
        service = BluetoothAudioRuntimeService(runner=runner, mixer=mixer, now=lambda: 1000.0)  # type: ignore[arg-type]
        backend = {
            "mode": "bluealsa",
            "tools": {"bluealsa": True},
            "reachySpeaker": {"alsaDevicePresent": True},
            "errors": [],
            "repairActions": [],
        }

        with patch(
            "reachy_control_agent.services.audio_routes.top_processes",
            return_value=[
                {
                    "pid": 100,
                    "name": "python",
                    "cpu_percent": 129.5,
                    "cmdline": ["python", "-m", "reachy_mini.daemon.app.main"],
                }
            ],
        ):
            payload = await service.audio_diagnostics(
                backend,
                [{"address": "C8:68:DE:49:E8:08"}],
            )

        self.assertFalse(payload["ok"])
        self.assertTrue(payload["audioLoadRisk"]["hard"])
        self.assertEqual(payload["audioLoadRisk"]["daemonCpuPercent"], 129.5)
        self.assertTrue(payload["audioLoadRisk"]["webrtcActive"])
        self.assertEqual(payload["audioLoadRisk"]["bluetoothBufferGapCount"], 2)
        self.assertEqual(payload["audioLoadRisk"]["bluetoothQueueUnderrunCount"], 1)
        self.assertIn("audio_load_risk", [error["code"] for error in payload["errors"]])

    async def test_audio_diagnostics_does_not_report_stale_gap_stutter_without_daemon_risk(self) -> None:
        runner = FakeRunner(
            tools={"bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_C8_68_DE_49_E8_08/a2dpsrc/sink\n",
        )
        mixer = FakeMixer(
            {
                "available": True,
                "running": True,
                "errors": [],
                "activeSources": 1,
                "lastBufferGapMs": 11,
                "maxBufferGapMs": 190,
                "queueUnderrunCount": 25,
                "queueOverrunCount": 0,
                "stutterRisk": False,
                "bluetooth": {
                    "kind": "bluetooth",
                    "running": True,
                    "active": True,
                    "lastBufferGapMs": 11,
                    "maxBufferGapMs": 190,
                    "stutterRisk": False,
                    "eventCounts": {"queue_underrun": 25},
                },
                "webrtc": [],
            }
        )
        service = BluetoothAudioRuntimeService(runner=runner, mixer=mixer, now=lambda: 1000.0)  # type: ignore[arg-type]
        backend = {
            "mode": "bluealsa",
            "tools": {"bluealsa": True},
            "reachySpeaker": {"alsaDevicePresent": True},
            "errors": [],
            "repairActions": [],
        }

        with patch(
            "reachy_control_agent.services.audio_routes.top_processes",
            return_value=[
                {
                    "pid": 100,
                    "name": "python",
                    "cpu_percent": 22.0,
                    "cmdline": ["python", "-m", "reachy_mini.daemon.app.main"],
                }
            ],
        ):
            payload = await service.audio_diagnostics(
                backend,
                [{"address": "C8:68:DE:49:E8:08"}],
            )

        self.assertTrue(payload["ok"])
        self.assertFalse(payload["audioLoadRisk"]["hard"])
        self.assertFalse(payload["audioLoadRisk"]["webrtcActive"])
        self.assertEqual(payload["audioLoadRisk"]["daemonCpuPercent"], 22.0)
        self.assertEqual(payload["audioLoadRisk"]["bluetoothLastGapMs"], 11)
        self.assertEqual(payload["audioLoadRisk"]["bluetoothMaxGapMs"], 190)
        self.assertEqual(payload["audioLoadRisk"]["bluetoothQueueUnderrunCount"], 25)
        self.assertNotIn("audio_load_risk", [error["code"] for error in payload["errors"]])

    async def test_audio_diagnostics_reports_current_bluetooth_gap_stutter_without_cpu_or_webrtc(self) -> None:
        runner = FakeRunner(
            tools={"bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_C8_68_DE_49_E8_08/a2dpsrc/sink\n",
        )
        mixer = FakeMixer(
            {
                "available": True,
                "running": True,
                "errors": [],
                "activeSources": 1,
                "lastBufferGapMs": 128,
                "maxBufferGapMs": 190,
                "queueUnderrunCount": 25,
                "queueOverrunCount": 0,
                "stutterRisk": False,
                "bluetooth": {
                    "kind": "bluetooth",
                    "running": True,
                    "active": True,
                    "lastBufferGapMs": 128,
                    "maxBufferGapMs": 190,
                    "stutterRisk": False,
                    "eventCounts": {"queue_underrun": 25},
                },
                "webrtc": [],
            }
        )
        service = BluetoothAudioRuntimeService(runner=runner, mixer=mixer, now=lambda: 1000.0)  # type: ignore[arg-type]
        backend = {
            "mode": "bluealsa",
            "tools": {"bluealsa": True},
            "reachySpeaker": {"alsaDevicePresent": True},
            "errors": [],
            "repairActions": [],
        }

        with patch(
            "reachy_control_agent.services.audio_routes.top_processes",
            return_value=[
                {
                    "pid": 100,
                    "name": "python",
                    "cpu_percent": 22.0,
                    "cmdline": ["python", "-m", "reachy_mini.daemon.app.main"],
                }
            ],
        ):
            payload = await service.audio_diagnostics(
                backend,
                [{"address": "C8:68:DE:49:E8:08"}],
            )

        self.assertFalse(payload["ok"])
        self.assertTrue(payload["audioLoadRisk"]["hard"])
        self.assertEqual(payload["audioLoadRisk"]["bluetoothLastGapMs"], 128)
        self.assertIn("audio_load_risk", [error["code"] for error in payload["errors"]])


if __name__ == "__main__":
    unittest.main()
