from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.audio_runtime import BluetoothAudioRuntimeService  # noqa: E402
from reachy_control_agent.services.controlled_commands import CommandOutput  # noqa: E402


class FakeRunner:
    def __init__(self, tools: set[str] | None = None, wpctl_status: str | None = None, bluealsa_pcms: str | None = None) -> None:
        self.calls: list[list[str]] = []
        self.tools = tools or {"bluetoothctl", "wpctl", "pw-cli", "pipewire-pulse", "wireplumber", "systemctl"}
        self.wpctl_status = wpctl_status or (
            "Audio\n"
            "  Sinks:\n"
            "  *   45. Built-in Audio Analog Stereo [vol: 0.40]\n"
            "      58. reachymini_audio_sink [vol: 1.00]\n"
            "  Sources:\n"
        )
        self.bluealsa_pcms = bluealsa_pcms or ""

    def exists(self, command: str) -> bool:
        return command in self.tools

    async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
        self.calls.append(argv)
        if argv == ["wpctl", "status"]:
            return CommandOutput(argv, 0, self.wpctl_status)
        if argv == ["bluealsa-cli", "list-pcms"]:
            return CommandOutput(argv, 0, self.bluealsa_pcms)
        if argv in (["systemctl", "is-active", "bluealsa.service"], ["systemctl", "is-active", "bluealsa-aplay.service"]):
            return CommandOutput(argv, 0, "active\n")
        if argv in (["systemctl", "is-enabled", "bluealsa.service"], ["systemctl", "is-enabled", "bluealsa-aplay.service"]):
            return CommandOutput(argv, 0, "enabled\n")
        return CommandOutput(argv, 0, "ok")


class FakeMixer:
    async def status(self) -> dict:
        return {"available": True, "running": False, "errors": []}


class BluetoothAudioRuntimeServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_detect_backend_prefers_bluealsa_when_available(self) -> None:
        runner = FakeRunner(tools={"bluetoothctl", "wpctl", "pw-cli", "pipewire-pulse", "wireplumber", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"})
        service = BluetoothAudioRuntimeService(runner=runner, mixer=FakeMixer(), now=lambda: 1000.0)  # type: ignore[arg-type]

        backend = await service.detect_audio_backend(
            libspa_bluetooth_present_fn=lambda: True,
            detect_reachy_speaker_files_fn=lambda: {"alsaDevicePresent": True},
        )

        self.assertEqual(backend["mode"], "bluealsa")
        self.assertEqual([error["code"] for error in backend["errors"]], [])

    async def test_audio_routes_reports_pipewire_reachy_route(self) -> None:
        service = BluetoothAudioRuntimeService(runner=FakeRunner(), mixer=FakeMixer(), now=lambda: 1000.0)  # type: ignore[arg-type]
        backend = {"mode": "pipewire", "errors": [], "repairActions": []}

        payload = await service.audio_routes(backend)

        self.assertEqual(payload["defaultRouteId"], "45")
        self.assertEqual(payload["reachySpeakerRouteId"], "58")
        self.assertEqual(payload["routes"][1]["id"], "58")

    async def test_bluealsa_playback_reports_active_streams(self) -> None:
        runner = FakeRunner(
            tools={"bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioRuntimeService(runner=runner, mixer=FakeMixer(), now=lambda: 1000.0)  # type: ignore[arg-type]

        payload = await service.bluealsa_playback_status()

        self.assertTrue(payload["serviceActive"])
        self.assertTrue(payload["playerActive"])
        self.assertTrue(payload["streamActive"])
        self.assertEqual(payload["activePcms"][0]["address"], "11:22:33:44:55:66")

    async def test_restart_user_audio_uses_supported_service_sets(self) -> None:
        runner = FakeRunner(tools={"wpctl", "pipewire-pulse", "wireplumber", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"})
        service = BluetoothAudioRuntimeService(runner=runner, mixer=FakeMixer(), now=lambda: 1000.0)  # type: ignore[arg-type]

        payload = await service.restart_user_audio()

        self.assertTrue(payload["ok"])
        self.assertIn(["systemctl", "daemon-reload"], runner.calls)
        self.assertIn(["systemctl", "restart", "bluealsa.service"], runner.calls)
        self.assertIn(["systemctl", "--user", "restart", "pipewire-pulse"], runner.calls)


if __name__ == "__main__":
    unittest.main()
