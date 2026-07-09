from __future__ import annotations

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.bluetooth_audio import (  # noqa: E402
    BluetoothAudioService,
    latest_passkey,
    pairing_prompt_marker,
    parse_bluetoothctl_devices,
    parse_bluetoothctl_info,
    parse_bluetoothctl_show,
    parse_bluealsa_pcm_list,
)
from reachy_control_agent.services.controlled_commands import (  # noqa: E402
    CommandOutput,
    ControlledCommandRunner,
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
    def __init__(self, tools: set[str] | None = None, bluealsa_pcms: str | None = None) -> None:
        self.calls: list[list[str]] = []
        self.agent_sessions_started = 0
        self.agent_sessions_closed = 0
        self.tools = tools or {"bluetoothctl"}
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
        if argv == ["bluealsa-cli", "list-pcms"]:
            return CommandOutput(argv, 0, self.bluealsa_pcms)
        if argv == ["systemctl", "is-active", "bluealsa.service"]:
            return CommandOutput(argv, 0, "active\n")
        if argv == ["systemctl", "is-enabled", "bluealsa.service"]:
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


class FakeMediaWorker:
    def __init__(self, *, diagnostics: dict | None = None) -> None:
        self.starts: list[tuple[str, str]] = []
        self.stopped = 0
        self.diagnostics_payload = diagnostics or {
            "ok": True,
            "webRtcReady": True,
            "recordingReady": True,
            "bluetoothReady": True,
            "missing": [],
            "bluetoothMissing": [],
            "h264Encoder": "x264enc",
        }

    async def diagnostics(self) -> dict:
        return self.diagnostics_payload

    async def start_bluetooth_audio(self, *, daemon_url: str, address: str) -> dict:
        self.starts.append((daemon_url, address))
        return {
            "ok": True,
            "kind": "webrtc-audio-bridge",
            "running": True,
            "address": address,
            "bluealsaPcm": f"bluealsa:DEV={address},PROFILE=a2dp",
            "webRtcConnected": True,
            "buffers": 0,
            "bytes": 0,
            "audiblePathReady": False,
        }

    async def stop_bluetooth_audio(self) -> dict:
        self.stopped += 1
        return {"ok": True, "kind": "webrtc-audio-bridge", "running": False}

    async def bluetooth_audio_status(self) -> dict:
        return {
            "ok": bool(self.diagnostics_payload.get("bluetoothReady", True)),
            "kind": "webrtc-audio-bridge",
            "running": False,
            "address": None,
            "bluealsaPcm": None,
            "webRtcConnected": False,
            "buffers": 0,
            "bytes": 0,
            "audiblePathReady": False,
            "workerDiagnostics": self.diagnostics_payload,
            "dependenciesReady": bool(self.diagnostics_payload.get("bluetoothReady", True)),
        }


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
        service = BluetoothAudioService(runner=runner, now=lambda: now, media_worker=FakeMediaWorker())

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
        service = BluetoothAudioService(
            runner=runner,
            now=lambda: 1000.0,
            mixer=FakeMixer({"backend": "daemon-gst-media-server", "available": True, "running": True, "errors": []}),
            media_worker=FakeMediaWorker(),
        )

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
        service = BluetoothAudioService(
            runner=runner,
            now=lambda: 1000.0,
            mixer=FakeMixer({"backend": "daemon-gst-media-server", "available": True, "running": True, "errors": []}),
            media_worker=FakeMediaWorker(),
        )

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
        service = BluetoothAudioService(
            runner=runner,
            now=lambda: 1000.0,
            mixer=FakeMixer({"backend": "daemon-gst-media-server", "available": True, "running": True, "errors": []}),
            media_worker=FakeMediaWorker(),
        )

        started = await service.start_pairing(30)

        self.assertFalse(started["ok"])
        self.assertFalse(started["pairing"]["active"])
        self.assertFalse(started["pairing"]["agentActive"])
        self.assertEqual(runner.agent_sessions_closed, 1)
        self.assertIn(["bluetoothctl", "discoverable", "no"], runner.calls)
        self.assertIn(["bluetoothctl", "pairable", "no"], runner.calls)

    async def test_device_list_includes_connection_details(self) -> None:
        service = BluetoothAudioService(
            runner=FakeRunner(tools={"bluetoothctl", "systemctl"}),
            now=lambda: 1000.0,
            media_worker=FakeMediaWorker(),
        )
        payload = await service.bluetooth_devices()
        self.assertEqual(payload["devices"][0]["address"], "11:22:33:44:55:66")
        self.assertTrue(payload["devices"][0]["connected"])
        self.assertIn("A2DP Sink", payload["devices"][0]["capabilities"])

    async def test_rejects_pipewire_backend_without_bluealsa(self) -> None:
        service = BluetoothAudioService(
            runner=FakeRunner(tools={"bluetoothctl", "systemctl"}),
            now=lambda: 1000.0,
            media_worker=FakeMediaWorker(),
        )
        with (
            patch(
                "reachy_control_agent.bluetooth_audio.detect_reachy_speaker_files",
                return_value={"alsaDevice": "reachymini_audio_sink", "hardware": "Reachy Mini Audio", "alsaDevicePresent": True},
            ),
        ):
            backend = await service.detect_audio_backend()

        self.assertEqual(backend["mode"], "none")
        self.assertEqual(backend["strategy"], "agent-diagnostics-official-daemon")
        self.assertIn("audio_backend_missing", [error["code"] for error in backend["errors"]])
        self.assertIn("bluealsa_missing", [error["code"] for error in backend["errors"]])
        self.assertIn("install_bluealsa_tools", [action["id"] for action in backend["repairActions"]])
        self.assertNotIn("restart_user_audio", [action["id"] for action in backend["repairActions"]])

    async def test_detects_bluealsa_preferred_when_available(self) -> None:
        runner = FakeRunner(tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"})
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=FakeMediaWorker())
        with (
            patch(
                "reachy_control_agent.bluetooth_audio.detect_reachy_speaker_files",
                return_value={"alsaDevice": "reachymini_audio_sink", "hardware": "Reachy Mini Audio", "alsaDevicePresent": True},
            ),
        ):
            backend = await service.detect_audio_backend()

        self.assertEqual(backend["mode"], "bluealsa")
        self.assertEqual([error["code"] for error in backend["errors"]], [])

    async def test_detects_bluealsa_without_pipewire_requirements(self) -> None:
        runner = FakeRunner(tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"})
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=FakeMediaWorker())
        with (
            patch(
                "reachy_control_agent.bluetooth_audio.detect_reachy_speaker_files",
                return_value={"alsaDevice": "reachymini_audio_sink", "hardware": "Reachy Mini Audio", "alsaDevicePresent": True},
            ),
        ):
            backend = await service.detect_audio_backend()

        self.assertEqual(backend["mode"], "bluealsa")
        self.assertNotIn("wpctl_missing", [error["code"] for error in backend["errors"]])
        self.assertNotIn("install_pipewire_tools", [action["id"] for action in backend["repairActions"]])

    async def test_reports_missing_bluealsa_backend(self) -> None:
        service = BluetoothAudioService(runner=FakeRunner(), now=lambda: 1000.0, media_worker=FakeMediaWorker())
        with (
            patch(
                "reachy_control_agent.bluetooth_audio.detect_reachy_speaker_files",
                return_value={"alsaDevice": "reachymini_audio_sink", "hardware": "Reachy Mini Audio", "alsaDevicePresent": True},
            ),
        ):
            backend = await service.detect_audio_backend()

        self.assertEqual(backend["mode"], "none")
        self.assertIn("audio_backend_missing", [error["code"] for error in backend["errors"]])
        actions = {action["id"]: action for action in backend["repairActions"]}
        self.assertIn("install_bluealsa_tools", actions)
        self.assertEqual(actions["install_bluealsa_tools"]["packageHints"], ["bluez-alsa-utils"])

    async def test_audio_routes_reports_missing_reachy_speaker_route(self) -> None:
        runner = FakeRunner(
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=FakeMediaWorker())
        service._cache["backend"] = (1000.0, {"mode": "unsupported", "errors": [], "repairActions": []})
        with patch("reachy_control_agent.services.audio_routes.detect_reachy_output_users", return_value=[]):
            payload = await service.audio_routes()

        self.assertIsNone(payload["reachySpeakerRouteId"])
        self.assertIn("unsupported_audio_backend", [error["code"] for error in payload["errors"]])

    async def test_audio_routes_reports_bluealsa_playback_streams(self) -> None:
        runner = FakeRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(
            runner=runner,
            now=lambda: 1000.0,
            mixer=FakeMixer({"backend": "daemon-gst-media-server", "available": True, "running": True, "bluetooth": {"running": True, "active": True}, "errors": []}),
            media_worker=FakeMediaWorker(),
        )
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
        with patch("reachy_control_agent.services.audio_routes.detect_reachy_output_users", return_value=[]):
            payload = await service.audio_routes()

        self.assertEqual(payload["defaultRouteId"], "bluealsa-reachy-speaker")
        self.assertTrue(payload["routes"][0]["available"])
        self.assertEqual(payload["routes"][0]["kind"], "webrtc-audio-bridge")
        self.assertEqual(payload["routes"][0]["outputPcm"], "plughw:CARD=Audio,DEV=0")
        self.assertEqual(payload["bluetoothBridge"]["kind"], "webrtc-audio-bridge")
        self.assertTrue(payload["playback"]["streamActive"])
        self.assertEqual(payload["playback"]["activePcms"][0]["address"], "11:22:33:44:55:66")
        self.assertEqual(payload["activeStream"]["address"], "11:22:33:44:55:66")
        self.assertFalse(payload["audiblePathReady"])
        self.assertNotIn("unsupported_official_daemon_capability", [error["code"] for error in payload["errors"]])

    async def test_idle_bridge_marks_connected_active_pcm_as_machine_input_ready(self) -> None:
        runner = FakeRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=FakeMediaWorker())

        payload = await service.audio_bridge_status()

        self.assertFalse(payload["running"])
        self.assertEqual(payload["candidateAddress"], "11:22:33:44:55:66")
        self.assertTrue(payload["connected"])
        self.assertTrue(payload["bluealsaPcmActive"])
        self.assertTrue(payload["machineInputReady"])
        self.assertFalse(payload["machinePathReady"])
        self.assertFalse(payload["audiblePathReady"])

    async def test_audio_routes_marks_legacy_direct_speaker_output_conflict_not_audible(self) -> None:
        runner = FakeRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(
            runner=runner,
            now=lambda: 1000.0,
            mixer=FakeMixer({"backend": "daemon-gst-media-server", "available": True, "running": True, "errors": []}),
            media_worker=FakeMediaWorker(),
        )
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

        with patch(
            "reachy_control_agent.services.audio_routes.detect_reachy_output_users",
            return_value=[
                {
                    "pid": 201873,
                    "command": "bluealsa-aplay -S --pcm=plughw:CARD=Audio,DEV=0",
                    "path": "/dev/snd/pcmC0D0p",
                    "ownerKind": "legacy-direct-speaker",
                }
            ],
        ):
            payload = await service.audio_routes()

        self.assertFalse(payload["audiblePathReady"])
        self.assertTrue(payload["outputBusy"])
        self.assertEqual(payload["outputUsers"][0]["ownerKind"], "legacy-direct-speaker")
        errors = {error["code"]: error for error in payload["errors"]}
        self.assertIn("reachy_speaker_output_busy", errors)
        self.assertIn("audio_stream_not_audible", errors)
        self.assertEqual(errors["audio_stream_not_audible"]["severity"], "error")
        self.assertFalse(payload["ok"])

    async def test_audio_diagnostics_marks_active_stream_not_audible(self) -> None:
        runner = FakeRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, mixer=FakeMixer(), media_worker=FakeMediaWorker())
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
        errors = {error["code"]: error for error in payload["errors"]}
        self.assertIn("audio_stream_not_audible", errors)
        self.assertEqual(errors["audio_stream_not_audible"]["severity"], "error")

    async def test_start_audio_bridge_requires_connected_a2dp_device(self) -> None:
        class NoConnectedDeviceRunner(FakeRunner):
            async def run(self, argv: list[str], timeout: float = 5.0) -> CommandOutput:
                if argv == ["bluetoothctl", "devices", "Connected"]:
                    self.validate(argv)
                    self.calls.append(argv)
                    return CommandOutput(argv, 0, "")
                return await super().run(argv, timeout)

        worker = FakeMediaWorker()
        runner = NoConnectedDeviceRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=worker)

        payload = await service.start_audio_bridge("11:22:33:44:55:66", "http://daemon")

        self.assertFalse(payload["ok"])
        self.assertEqual(payload["code"], "bluetooth_audio_device_not_connected")
        self.assertEqual(worker.starts, [])

    async def test_start_audio_bridge_requires_active_bluealsa_pcm(self) -> None:
        worker = FakeMediaWorker()
        runner = FakeRunner(tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"})
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=worker)

        payload = await service.start_audio_bridge("11:22:33:44:55:66", "http://daemon")

        self.assertFalse(payload["ok"])
        self.assertEqual(payload["code"], "bluetooth_audio_pcm_missing")
        self.assertIn("start music playback", payload["message"])
        self.assertEqual(worker.starts, [])

    async def test_start_audio_bridge_requires_worker_dependencies(self) -> None:
        worker = FakeMediaWorker(
            diagnostics={
                "ok": False,
                "webRtcReady": False,
                "recordingReady": False,
                "bluetoothReady": False,
                "missing": ["webrtcsrc"],
                "bluetoothMissing": [],
                "h264Encoder": None,
            }
        )
        runner = FakeRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=worker)

        payload = await service.start_audio_bridge("11:22:33:44:55:66", "http://daemon")

        self.assertFalse(payload["ok"])
        self.assertEqual(payload["code"], "media_webrtc_dependency_missing")
        self.assertEqual(worker.starts, [])

    async def test_start_audio_bridge_calls_worker_with_daemon_url_and_address(self) -> None:
        worker = FakeMediaWorker()
        runner = FakeRunner(
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=worker)

        payload = await service.start_audio_bridge("11:22:33:44:55:66", "http://daemon/")

        self.assertTrue(payload["ok"])
        self.assertTrue(payload["dependenciesReady"])
        self.assertEqual(payload["address"], "11:22:33:44:55:66")
        self.assertEqual(worker.starts, [("http://daemon", "11:22:33:44:55:66")])

    async def test_bluetooth_status_does_not_use_bluealsa_stream_as_connection_source(self) -> None:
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
            tools={"bluetoothctl", "bluealsa", "bluealsa-cli", "systemctl"},
            bluealsa_pcms="/org/bluealsa/hci0/dev_11_22_33_44_55_66/a2dpsrc/sink\n",
        )
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=FakeMediaWorker())
        status = await service.bluetooth_status()

        self.assertEqual(status["connectedDevices"], [])

    async def test_disconnect_connected_devices_uses_allowlisted_disconnect(self) -> None:
        runner = FakeRunner()
        service = BluetoothAudioService(runner=runner, now=lambda: 1000.0, media_worker=FakeMediaWorker())
        payload = await service.disconnect_connected_devices()

        self.assertTrue(payload["ok"])
        self.assertIn(["bluetoothctl", "disconnect", "11:22:33:44:55:66"], runner.calls)


if __name__ == "__main__":
    unittest.main()
