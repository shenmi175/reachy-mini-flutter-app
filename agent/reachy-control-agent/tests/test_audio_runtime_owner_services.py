from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services import audio_backend, audio_playback, audio_routes  # noqa: E402
from reachy_control_agent.services.controlled_commands import CommandOutput  # noqa: E402


class FakeRunner:
    def __init__(
        self,
        tools: set[str] | None = None,
        wpctl_status: str | None = None,
        bluealsa_pcms: str | None = None,
        command_status: int = 0,
    ) -> None:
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
        self.command_status = command_status

    def exists(self, command: str) -> bool:
        return command in self.tools

    async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
        self.calls.append(argv)
        if argv == ["wpctl", "status"]:
            return CommandOutput(argv, self.command_status, self.wpctl_status, "failed" if self.command_status else "")
        if argv == ["bluealsa-cli", "list-pcms"]:
            return CommandOutput(argv, 0, self.bluealsa_pcms)
        if argv in (["systemctl", "is-active", "bluealsa.service"], ["systemctl", "is-active", "bluealsa-aplay.service"]):
            return CommandOutput(argv, 0, "active\n")
        if argv in (["systemctl", "is-enabled", "bluealsa.service"], ["systemctl", "is-enabled", "bluealsa-aplay.service"]):
            return CommandOutput(argv, 0, "enabled\n")
        return CommandOutput(argv, self.command_status, "ok" if self.command_status == 0 else "", "failed" if self.command_status else "")


class FakeMixer:
    def __init__(self, status: dict[str, Any] | None = None) -> None:
        self._status = status or {"available": True, "running": False, "errors": []}

    async def status(self) -> dict[str, Any]:
        return self._status


async def _playback_status() -> dict[str, Any]:
    return {
        "serviceActive": True,
        "playerActive": True,
        "activePcms": [{"address": "11:22:33:44:55:66", "profile": "a2dp"}],
        "errors": [],
    }


class AudioRuntimeOwnerServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_backend_owner_detects_pipewire_fallback_with_repair_actions(self) -> None:
        runner = FakeRunner(tools={"bluetoothctl", "wpctl", "pw-cli", "pipewire-pulse", "wireplumber"})

        backend = await audio_backend.detect_audio_backend(
            runner,  # type: ignore[arg-type]
            libspa_bluetooth_present_fn=lambda: True,
            detect_reachy_speaker_files_fn=lambda: {"alsaDevicePresent": True},
        )

        self.assertEqual(backend["mode"], "pipewire")
        self.assertIn("bluealsa_unavailable", [error["code"] for error in backend["errors"]])
        self.assertIn("install_bluealsa_tools", [action["id"] for action in backend["repairActions"]])

    async def test_playback_owner_reports_bluealsa_streams(self) -> None:
        runner = FakeRunner(
            tools={"bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )

        playback = await audio_playback.bluealsa_playback_status(runner)  # type: ignore[arg-type]

        self.assertTrue(playback["serviceActive"])
        self.assertTrue(playback["playerActive"])
        self.assertTrue(playback["streamActive"])
        self.assertEqual(playback["activePcms"][0]["address"], "11:22:33:44:55:66")

    async def test_routes_owner_builds_pipewire_route_payload(self) -> None:
        runner = FakeRunner()
        backend = {"mode": "pipewire", "errors": [], "repairActions": []}

        payload = await audio_routes.audio_routes(
            runner=runner,  # type: ignore[arg-type]
            mixer=FakeMixer(),
            backend=backend,
            playback_status=_playback_status,
            timestamp_ms=lambda: 123000,
        )

        self.assertEqual(payload["defaultRouteId"], "45")
        self.assertEqual(payload["reachySpeakerRouteId"], "58")
        self.assertEqual(payload["timestamp"], 123000)
        self.assertEqual(payload["routes"][1]["name"], "reachymini_audio_sink")

    async def test_routes_owner_sets_pipewire_default_route(self) -> None:
        runner = FakeRunner()
        routes = {
            "routes": [
                {"id": "58", "name": "reachymini_audio_sink", "kind": "pipewire-sink", "isReachySpeaker": True},
            ]
        }

        payload = await audio_routes.set_default_audio_route(
            runner=runner,  # type: ignore[arg-type]
            route_id="reachy-speaker",
            routes=routes,
            timestamp_ms=lambda: 123000,
        )

        self.assertTrue(payload["ok"])
        self.assertEqual(payload["routeId"], "58")
        self.assertIn(["wpctl", "set-default", "58"], runner.calls)


if __name__ == "__main__":
    unittest.main()
