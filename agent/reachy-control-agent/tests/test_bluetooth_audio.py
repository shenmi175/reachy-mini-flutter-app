from __future__ import annotations

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.bluetooth_audio import (  # noqa: E402
    BluetoothAudioService,
    CommandOutput,
    ControlledCommandRunner,
    latest_passkey,
    pairing_prompt_marker,
    parse_bluetoothctl_devices,
    parse_bluetoothctl_info,
    parse_bluetoothctl_show,
    parse_bluealsa_pcm_list,
    parse_wpctl_status,
)


class FakePairingAgentSession:
    def __init__(self, runner: "FakeRunner") -> None:
        self.runner = runner
        self.running = True
        self.latest_pairing_request = None

    async def close(self, timeout: float = 3.0) -> CommandOutput:
        self.running = False
        self.runner.agent_sessions_closed += 1
        return CommandOutput(["bluetoothctl", "<pairing-agent-session>"], 0, "closed")


class FakeRunner(ControlledCommandRunner):
    def __init__(self, tools: set[str] | None = None, wpctl_status: str | None = None, bluealsa_pcms: str | None = None) -> None:
        self.calls: list[list[str]] = []
        self.agent_sessions_started = 0
        self.agent_sessions_closed = 0
        self.tools = tools or {"bluetoothctl", "wpctl", "pw-cli", "pipewire-pulse", "wireplumber"}
        self.wpctl_status = wpctl_status or (
            "Audio\n"
            "  Sinks:\n"
            "  *   45. Built-in Audio Analog Stereo [vol: 0.40]\n"
            "      58. reachymini_audio_sink [vol: 1.00]\n"
            "  Sources:\n"
            "      46. Built-in Audio Analog Stereo\n"
        )
        self.bluealsa_pcms = bluealsa_pcms or ""

    def exists(self, command: str) -> bool:
        return command in self.tools

    async def start_bluetooth_pairing_agent(self) -> tuple[FakePairingAgentSession | None, CommandOutput]:
        self.agent_sessions_started += 1
        self.calls.append(["bluetoothctl", "<pairing-agent-session>"])
        if "bluetoothctl" not in self.tools:
            return None, CommandOutput(["bluetoothctl", "<pairing-agent-session>"], 127, "", "bluetoothctl missing")
        return FakePairingAgentSession(self), CommandOutput(["bluetoothctl", "<pairing-agent-session>"], 0, "agent registered")

    async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
        self.validate(argv)
        self.calls.append(argv)
        if argv == ["wpctl", "status"]:
            return CommandOutput(argv, 0, self.wpctl_status)
        if argv == ["bluealsa-cli", "list-pcms"]:
            return CommandOutput(argv, 0, self.bluealsa_pcms)
        if argv in (["systemctl", "is-active", "bluealsa.service"], ["systemctl", "is-active", "bluealsa-aplay.service"]):
            return CommandOutput(argv, 0, "active\n")
        if argv in (["systemctl", "is-enabled", "bluealsa.service"], ["systemctl", "is-enabled", "bluealsa-aplay.service"]):
            return CommandOutput(argv, 0, "enabled\n")
        if argv == ["bluetoothctl", "show"]:
            return CommandOutput(argv, 0, "Controller AA:BB:CC:DD:EE:FF reachy-mini\n\tPowered: yes\n\tDiscoverable: yes\n\tPairable: yes\n")
        if argv[:2] == ["bluetoothctl", "devices"]:
            return CommandOutput(argv, 0, "Device 11:22:33:44:55:66 Phone\n")
        if argv[:2] == ["bluetoothctl", "info"]:
            return CommandOutput(
                argv,
                0,
                "\n".join(
                    [
                        "Device 11:22:33:44:55:66 (public)",
                        "\tName: Phone",
                        "\tPaired: yes",
                        "\tTrusted: yes",
                        "\tConnected: yes",
                        "\tUUID: Audio Sink (0000110b-0000-1000-8000-00805f9b34fb)",
                        "\tBattery Percentage: 0x5d (93)",
                    ],
                ),
            )
        return CommandOutput(argv, 0, "ok")


class FakeMixer:
    def __init__(self, payload: dict | None = None) -> None:
        self.payload = payload or {"backend": "gstreamer", "available": True, "running": False, "errors": []}

    async def status(self) -> dict:
        return self.payload

    async def restart(self) -> dict:
        return {"ok": True, "mixer": {**self.payload, "running": True}}


class BluetoothAudioParserTests(unittest.TestCase):
    def test_parses_bluetooth_controller_status(self) -> None:
        parsed = parse_bluetoothctl_show(
            "Controller AA:BB:CC:DD:EE:FF reachy-mini\n"
            "\tName: reachy-mini\n"
            "\tAlias: reachy-mini\n"
            "\tPowered: yes\n"
            "\tDiscoverable: no\n"
            "\tPairable: yes\n",
        )
        self.assertEqual(parsed["address"], "AA:BB:CC:DD:EE:FF")
        self.assertTrue(parsed["powered"])
        self.assertFalse(parsed["discoverable"])
        self.assertTrue(parsed["pairable"])

    def test_parses_bluetooth_devices_and_info(self) -> None:
        devices = parse_bluetoothctl_devices("Device 11:22:33:44:55:66 Phone\nDevice AA-BB-CC-DD-EE-FF Laptop\n")
        self.assertEqual([device["address"] for device in devices], ["11:22:33:44:55:66", "AA:BB:CC:DD:EE:FF"])

        details = parse_bluetoothctl_info(
            "Device 11:22:33:44:55:66 (public)\n"
            "\tName: Phone\n"
            "\tPaired: yes\n"
            "\tTrusted: no\n"
            "\tConnected: yes\n"
            "\tUUID: Audio Sink (0000110b-0000-1000-8000-00805f9b34fb)\n"
            "\tBattery Percentage: 0x64 (100)\n",
        )
        self.assertEqual(details["name"], "Phone")
        self.assertTrue(details["connected"])
        self.assertTrue(details["supportsA2dp"])
        self.assertEqual(details["battery"], 100)

    def test_parses_pipewire_routes(self) -> None:
        routes = parse_wpctl_status(
            "Audio\n"
            " \u251c\u2500 Sinks:\n"
            " \u2502  *   45. Built-in Audio Analog Stereo [vol: 0.40]\n"
            " \u2502      58. reachymini_audio_sink [vol: 1.00]\n"
            " \u251c\u2500 Sources:\n"
            " \u2502      46. Built-in Audio Analog Stereo\n",
        )
        self.assertEqual(len(routes), 2)
        self.assertEqual(routes[0]["id"], "45")
        self.assertTrue(routes[0]["default"])
        self.assertTrue(routes[1]["isReachySpeaker"])

    def test_parses_bluealsa_pcm_streams(self) -> None:
        pcms = parse_bluealsa_pcm_list("/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n")
        self.assertEqual(pcms[0]["address"], "11:22:33:44:55:66")
        self.assertEqual(pcms[0]["profile"], "a2dp")
        self.assertEqual(pcms[0]["direction"], "source")

    def test_detects_pairing_confirmation_prompts(self) -> None:
        prompt = "Confirm passkey 133055 (yes/no):"
        self.assertEqual(latest_passkey(prompt), "133055")
        self.assertEqual(pairing_prompt_marker(prompt), "passkey:133055")

    def test_rejects_unallowlisted_commands(self) -> None:
        runner = ControlledCommandRunner()
        with self.assertRaises(ValueError):
            runner.validate(["bash", "-lc", "rm -rf /"])
        with self.assertRaises(ValueError):
            runner.validate(["bluetoothctl", "scan", "on"])


class BluetoothAudioServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_pairing_timeout_turns_off_discoverable_and_pairable(self) -> None:
        now = 1000.0
        runner = FakeRunner()
        service = BluetoothAudioService(runner=runner, now=lambda: now)

        started = await service.start_pairing(10)
        self.assertTrue(started["pairing"]["active"])
        self.assertTrue(started["pairing"]["agentActive"])
        self.assertEqual(started["pairing"]["agentCapability"], "DisplayYesNo")
        self.assertEqual(runner.agent_sessions_started, 1)
        now = 1011.0
        status = await service.bluetooth_status()

        self.assertFalse(status["pairing"]["active"])
        self.assertFalse(status["pairing"]["agentActive"])
        self.assertEqual(runner.agent_sessions_closed, 1)
        self.assertIn(["bluetoothctl", "discoverable", "no"], runner.calls)
        self.assertIn(["bluetoothctl", "pairable", "no"], runner.calls)

    async def test_start_pairing_reuses_active_agent_session(self) -> None:
        runner = FakeRunner()
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)

        await service.start_pairing(30)
        restarted = await service.start_pairing(30)

        self.assertTrue(restarted["pairing"]["agentActive"])
        self.assertEqual(runner.agent_sessions_started, 1)

    async def test_start_pairing_does_not_enable_discoverable_when_agent_fails(self) -> None:
        class FailingAgentRunner(FakeRunner):
            async def start_bluetooth_pairing_agent(self) -> tuple[FakePairingAgentSession | None, CommandOutput]:
                self.agent_sessions_started += 1
                self.calls.append(["bluetoothctl", "<pairing-agent-session>"])
                return None, CommandOutput(
                    ["bluetoothctl", "<pairing-agent-session>"],
                    -1,
                    "",
                    "timed out waiting for default pairing agent registration",
                    timed_out=True,
                )

        runner = FailingAgentRunner()
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)

        started = await service.start_pairing(30)

        self.assertFalse(started["ok"])
        self.assertFalse(started["pairing"]["active"])
        self.assertFalse(started["pairing"]["agentActive"])
        self.assertNotIn(["bluetoothctl", "discoverable", "yes"], runner.calls)
        self.assertNotIn(["bluetoothctl", "pairable", "yes"], runner.calls)
        self.assertIn(["bluetoothctl", "discoverable", "no"], runner.calls)
        self.assertIn(["bluetoothctl", "pairable", "no"], runner.calls)

    async def test_start_pairing_cleans_up_when_discoverable_fails(self) -> None:
        class FailingDiscoverableRunner(FakeRunner):
            async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
                if argv == ["bluetoothctl", "discoverable", "yes"]:
                    self.calls.append(argv)
                    return CommandOutput(argv, 1, "", "discoverable failed")
                return await super().run(argv, timeout)

        runner = FailingDiscoverableRunner()
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)

        started = await service.start_pairing(30)

        self.assertFalse(started["ok"])
        self.assertFalse(started["pairing"]["active"])
        self.assertFalse(started["pairing"]["agentActive"])
        self.assertEqual(runner.agent_sessions_closed, 1)
        self.assertIn(["bluetoothctl", "discoverable", "no"], runner.calls)
        self.assertIn(["bluetoothctl", "pairable", "no"], runner.calls)

    async def test_device_list_includes_connection_details(self) -> None:
        service = BluetoothAudioService(runner=FakeRunner(tools={"bluetoothctl", "wpctl", "pw-cli", "pipewire-pulse", "wireplumber", "systemctl"}), now=lambda: 1000.0)
        payload = await service.bluetooth_devices()
        self.assertEqual(payload["devices"][0]["address"], "11:22:33:44:55:66")
        self.assertTrue(payload["devices"][0]["connected"])
        self.assertIn("A2DP Sink", payload["devices"][0]["capabilities"])

    async def test_detects_pipewire_backend_when_required_tools_are_present(self) -> None:
        service = BluetoothAudioService(runner=FakeRunner(tools={"bluetoothctl", "wpctl", "pw-cli", "pipewire-pulse", "wireplumber", "systemctl"}), now=lambda: 1000.0)
        with (
            patch("reachy_control_agent.bluetooth_audio.libspa_bluetooth_present", return_value=True),
            patch(
                "reachy_control_agent.bluetooth_audio.detect_reachy_speaker_files",
                return_value={"alsaDevice": "reachymini_audio_sink", "hardware": "Reachy Mini Audio", "alsaDevicePresent": True},
            ),
        ):
            backend = await service.detect_audio_backend()

        self.assertEqual(backend["mode"], "pipewire")
        self.assertIn("bluealsa_missing", [error["code"] for error in backend["errors"]])
        self.assertIn("install_bluealsa_tools", [action["id"] for action in backend["repairActions"]])
        self.assertIn("restart_user_audio", [action["id"] for action in backend["repairActions"]])
        restart_action = next(action for action in backend["repairActions"] if action["id"] == "restart_user_audio")
        self.assertEqual(restart_action["path"], "/api/v2/commands")
        self.assertEqual(restart_action["commandId"], "audio.repair_restart_user_audio")

    async def test_detects_bluealsa_preferred_when_available(self) -> None:
        runner = FakeRunner(tools={"bluetoothctl", "wpctl", "pw-cli", "pipewire-pulse", "wireplumber", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"})
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)
        with (
            patch("reachy_control_agent.bluetooth_audio.libspa_bluetooth_present", return_value=True),
            patch(
                "reachy_control_agent.bluetooth_audio.detect_reachy_speaker_files",
                return_value={"alsaDevice": "reachymini_audio_sink", "hardware": "Reachy Mini Audio", "alsaDevicePresent": True},
            ),
        ):
            backend = await service.detect_audio_backend()

        self.assertEqual(backend["mode"], "bluealsa")
        self.assertEqual([error["code"] for error in backend["errors"]], [])

    async def test_detects_bluealsa_when_pipewire_is_unavailable(self) -> None:
        runner = FakeRunner(tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"})
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)
        with (
            patch("reachy_control_agent.bluetooth_audio.libspa_bluetooth_present", return_value=False),
            patch(
                "reachy_control_agent.bluetooth_audio.detect_reachy_speaker_files",
                return_value={"alsaDevice": "reachymini_audio_sink", "hardware": "Reachy Mini Audio", "alsaDevicePresent": True},
            ),
        ):
            backend = await service.detect_audio_backend()

        self.assertEqual(backend["mode"], "bluealsa")
        self.assertIn("wpctl_missing", [error["code"] for error in backend["errors"]])
        self.assertIn("install_pipewire_tools", [action["id"] for action in backend["repairActions"]])

    async def test_reports_missing_a2dp_pipewire_profile(self) -> None:
        service = BluetoothAudioService(runner=FakeRunner(), now=lambda: 1000.0)
        with (
            patch("reachy_control_agent.bluetooth_audio.libspa_bluetooth_present", return_value=False),
            patch(
                "reachy_control_agent.bluetooth_audio.detect_reachy_speaker_files",
                return_value={"alsaDevice": "reachymini_audio_sink", "hardware": "Reachy Mini Audio", "alsaDevicePresent": True},
            ),
        ):
            backend = await service.detect_audio_backend()

        self.assertEqual(backend["mode"], "none")
        self.assertIn("a2dp_sink_profile_missing", [error["code"] for error in backend["errors"]])
        actions = {action["id"]: action for action in backend["repairActions"]}
        self.assertIn("install_pipewire_bluetooth_spa", actions)
        self.assertEqual(actions["install_pipewire_bluetooth_spa"]["packageHints"], ["libspa-0.2-bluetooth"])

    async def test_audio_routes_reports_missing_reachy_speaker_route(self) -> None:
        runner = FakeRunner(
            wpctl_status=(
                "Audio\n"
                "  Sinks:\n"
                "  *   45. Built-in Audio Analog Stereo [vol: 0.40]\n"
                "  Sources:\n"
            ),
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)
        service._cache["backend"] = (1000.0, {"mode": "pipewire", "errors": [], "repairActions": []})
        payload = await service.audio_routes()

        self.assertIsNone(payload["reachySpeakerRouteId"])
        self.assertIn("reachy_speaker_route_missing", [error["code"] for error in payload["errors"]])

    async def test_audio_routes_reports_bluealsa_playback_streams(self) -> None:
        runner = FakeRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)
        service._cache["backend"] = (
            1000.0,
            {
                "mode": "bluealsa",
                "tools": {"bluealsa": True},
                "reachySpeaker": {"alsaDevicePresent": True},
                "errors": [],
                "repairActions": [],
            },
        )
        payload = await service.audio_routes()

        self.assertEqual(payload["defaultRouteId"], "bluealsa-reachy-speaker")
        self.assertTrue(payload["routes"][0]["available"])
        self.assertEqual(payload["routes"][0]["outputPcm"], "plughw:CARD=Audio,DEV=0")
        self.assertTrue(payload["playback"]["streamActive"])
        self.assertEqual(payload["playback"]["activePcms"][0]["address"], "11:22:33:44:55:66")
        self.assertEqual(payload["activeStream"]["address"], "11:22:33:44:55:66")
        self.assertTrue(payload["audiblePathReady"])

    async def test_audio_diagnostics_marks_active_stream_not_audible(self) -> None:
        runner = FakeRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, mixer=FakeMixer())
        service._cache["backend"] = (
            1000.0,
            {
                "mode": "bluealsa",
                "tools": {"bluealsa": True},
                "reachySpeaker": {"alsaDevicePresent": False},
                "errors": [],
                "repairActions": [],
            },
        )

        payload = await service.audio_diagnostics()

        self.assertFalse(payload["ok"])
        self.assertEqual(payload["activeStream"]["address"], "11:22:33:44:55:66")
        self.assertFalse(payload["audiblePathReady"])
        self.assertIn("audio_stream_not_audible", [error["code"] for error in payload["errors"]])

    async def test_bluetooth_status_uses_bluealsa_stream_as_connected_fallback(self) -> None:
        class BluealsaStreamRunner(FakeRunner):
            async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
                if argv == ["bluetoothctl", "devices", "Connected"]:
                    self.validate(argv)
                    self.calls.append(argv)
                    return CommandOutput(argv, 0, "")
                if argv[:2] == ["bluetoothctl", "info"]:
                    self.validate(argv)
                    self.calls.append(argv)
                    return CommandOutput(
                        argv,
                        0,
                        "\n".join(
                            [
                                "Device 11:22:33:44:55:66 (public)",
                                "\tName: Phone",
                                "\tPaired: yes",
                                "\tTrusted: yes",
                                "\tConnected: no",
                                "\tUUID: Audio Sink (0000110b-0000-1000-8000-00805f9b34fb)",
                            ],
                        ),
                    )
                return await super().run(argv, timeout)

        runner = BluealsaStreamRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)
        status = await service.bluetooth_status()

        self.assertEqual(status["connectedDevices"][0]["address"], "11:22:33:44:55:66")
        self.assertTrue(status["connectedDevices"][0]["connected"])
        self.assertTrue(status["connectedDevices"][0]["activeAudio"])

    async def test_restart_user_audio_restarts_bluealsa_services_when_available(self) -> None:
        runner = FakeRunner(tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "bluealsa-aplay", "systemctl"})
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)

        payload = await service.restart_user_audio()

        self.assertTrue(payload["ok"])
        self.assertIn(["systemctl", "daemon-reload"], runner.calls)
        self.assertIn(["systemctl", "enable", "--now", "bluealsa.service"], runner.calls)
        self.assertIn(["systemctl", "enable", "--now", "bluealsa-aplay.service"], runner.calls)
        self.assertIn(["systemctl", "restart", "bluealsa.service"], runner.calls)
        self.assertIn(["systemctl", "restart", "bluealsa-aplay.service"], runner.calls)

    async def test_disconnect_connected_devices_uses_allowlisted_disconnect(self) -> None:
        runner = FakeRunner()
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0)
        payload = await service.disconnect_connected_devices()

        self.assertTrue(payload["ok"])
        self.assertIn(["bluetoothctl", "disconnect", "11:22:33:44:55:66"], runner.calls)


if __name__ == "__main__":
    unittest.main()
