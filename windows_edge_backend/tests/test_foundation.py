from __future__ import annotations

import asyncio
import json
import os
import subprocess
import sys
import time
import unittest
from dataclasses import replace
from datetime import UTC, datetime
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import AsyncMock, MagicMock, patch

import httpx
from fastapi.testclient import TestClient

from windows_edge_backend.app import (
    _enter_bluetooth_mode,
    _livekit_ws_url_for_client,
    _reconcile_network_binding,
    create_app,
)
from windows_edge_backend.config import ConfigValidationError, EdgeBackendConfig
from windows_edge_backend.log_store import InMemoryLogStore
from windows_edge_backend.media_services import (
    BridgeRecordingState,
    EdgeBridgeRecorder,
    ExternalProcessBridge,
    MediaServiceError,
    _daemon_ice_process_env,
    capture_screenshot,
    delete_media_file,
    media_library_files,
)
from windows_edge_backend.process_containment import (
    ProcessContainment,
    RuntimeIdentityFile,
    cleanup_matching_orphans,
)
from windows_edge_backend.robot_services import (
    BluetoothOrchestrator,
    DaemonMediaCoordinator,
    probe_agent_snapshot,
    probe_robot_audio_status,
    probe_robot_connections,
)
from windows_edge_backend.status_aggregator import (
    _audio_mode,
    _capabilities,
    _media_mode,
    _media_overall,
    _media_pipeline,
)


class WindowsEdgeBackendFoundationTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        media_root = Path(self.temp_dir.name) / "media"
        media_root.mkdir()
        latest_frame = Path(self.temp_dir.name) / "latest.jpg"
        latest_frame.write_bytes(b"fake-jpeg")
        self.config = EdgeBackendConfig(
            robot_daemon_url="http://127.0.0.1:1",
            machine_agent_url="http://127.0.0.1:2",
            livekit_port=3,
            livekit_api_key="test-key",
            livekit_api_secret="test-secret",
            livekit_room="reachy-test",
            daemon_ice_policy="all",
            media_root=str(media_root),
            latest_frame_path=str(latest_frame),
            runtime_state_path=str(Path(self.temp_dir.name) / "runtime.json"),
            bridge_working_directory=self.temp_dir.name,
            status_probe_timeout_ms=250,
            log_retention_limit=20,
        )
        media_action_patch = patch(
            "windows_edge_backend.robot_services.daemon_media_action",
            AsyncMock(return_value={"action": "release", "result": {"status": "ok"}}),
        )
        media_action_patch.start()
        self.addCleanup(media_action_patch.stop)
        self.app = create_app(
            config=self.config,
            log_store=InMemoryLogStore(max_size=20),
        )
        self.client = TestClient(self.app)
        self.client.__enter__()
        self.addCleanup(self.client.__exit__, None, None, None)

    def test_health_returns_request_id_envelope(self) -> None:
        response = self.client.get("/api/v1/health", headers={"X-Request-ID": "req-health-1"})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.headers["X-Request-ID"], "req-health-1")
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["request_id"], "req-health-1")
        self.assertEqual(body["error"], None)
        self.assertEqual(body["data"]["service"], "windows-edge-backend")
        self.assertEqual(body["data"]["checks"]["mediaPipeline"], "blocked")

    def test_status_and_media_status_share_canonical_revision(self) -> None:
        started = time.perf_counter()
        response = self.client.get("/api/v1/status")
        elapsed = time.perf_counter() - started
        media = self.client.get("/api/v1/media/status").json()["data"]

        self.assertEqual(response.status_code, 200)
        data = response.json()["data"]
        self.assertEqual(data["connections"]["robotDaemon"]["state"], "offline")
        self.assertEqual(data["connections"]["machineAgent"]["state"], "offline")
        self.assertFalse(data["media"]["video"]["daemonAvailable"])
        self.assertEqual(data["media"]["audio"]["state"], "offline")
        self.assertFalse(data["media"]["audio"]["agentAvailable"])
        self.assertEqual(data["media"]["liveKit"]["room"], "reachy-test")
        self.assertEqual(data["media"]["fallbackJpeg"], "screenshot_only")
        self.assertEqual(media["revision"], data["revision"])
        self.assertEqual(media["observedAt"], data["observedAt"])
        self.assertLess(elapsed, 2.0)

    def test_config_get_is_read_only_and_sanitized(self) -> None:
        initial = self.client.get("/api/v1/config").json()["data"]
        self.assertEqual(initial["schemaVersion"], 2)
        self.assertEqual(initial["liveKitPort"], 3)
        self.assertFalse(initial["mediaPipeline"]["enabled"])
        self.assertTrue(initial["liveKitApiSecretConfigured"])
        self.assertEqual(initial["bridgeSource"], "daemon")
        self.assertEqual(initial["bridgeLeaseTtlSeconds"], 45)
        self.assertEqual(initial["bridgeLeaseReapIntervalSeconds"], 5)
        self.assertEqual(initial["configHash"], self.config.config_hash)
        self.assertNotIn("liveKitApiKey", initial)
        self.assertNotIn("liveKitApiSecret", initial)
        self.assertEqual(self.client.put("/api/v1/config", json={}).status_code, 405)

    def test_toml_config_is_validated_at_load_time(self) -> None:
        path = Path(self.temp_dir.name) / "bad.toml"
        path.write_text('schema_version = 1\n[robot]\ndaemon_url = "not-a-url"\n', encoding="utf-8")

        with self.assertRaisesRegex(ValueError, "schema version 2"):
            EdgeBackendConfig.from_toml(path)

    def test_schema_v2_rejects_legacy_fixed_address_keys(self) -> None:
        path = Path(self.temp_dir.name) / "legacy-address.toml"
        path.write_text(
            'schema_version = 2\n[robot]\ndaemon_url = "http://192.168.1.108:8000"\n',
            encoding="utf-8",
        )

        with self.assertRaises(ConfigValidationError) as raised:
            EdgeBackendConfig.from_toml(path)

        self.assertEqual(raised.exception.code, "edge_config_legacy_key")
        self.assertEqual(raised.exception.detail["sections"], ["robot"])

    def test_native_network_rebind_never_invokes_docker(self) -> None:
        network = {
            "fingerprint": "robot-1|192.168.1.108|192.168.1.104",
            "localIpv4": "192.168.1.104",
            "selectedHardwareId": "robot-1",
            "robotIpv4": "192.168.1.108",
        }
        with patch("asyncio.create_subprocess_exec", AsyncMock()) as spawn:
            asyncio.run(_reconcile_network_binding(self.app, network))

        spawn.assert_not_awaited()
        state_path = Path(self.config.runtime_state_path).with_name(
            "network-binding.json"
        )
        persisted = json.loads(state_path.read_text(encoding="utf-8"))
        self.assertEqual(persisted["fingerprint"], network["fingerprint"])
        self.assertEqual(persisted["localIpv4"], "192.168.1.104")

    def test_daemon_ice_policy_defaults_to_route_pinned(self) -> None:
        config = EdgeBackendConfig()

        self.assertEqual(config.daemon_ice_policy, "route_pinned")

    def test_legacy_fixed_address_environment_is_not_configuration_authority(self) -> None:
        config = EdgeBackendConfig.from_env(
            {
                "REACHY_EDGE_ROBOT_DAEMON_URL": "http://192.168.1.108:8000",
                "REACHY_EDGE_ROBOT_BIND_ADDRESS": "192.168.1.106",
            }
        )

        self.assertEqual(config.robot_daemon_url, "http://reachy-mini.local:8000")
        self.assertFalse(hasattr(config, "robot_bind_address"))
        self.assertFalse(hasattr(config, "daemon_ice_local_address"))

    def test_route_pinned_daemon_ice_uses_resolved_route_address(self) -> None:
        config = replace(
            self.config,
            daemon_ice_policy="route_pinned",
        )

        with patch(
            "windows_edge_backend.media_services._route_local_ipv4",
            return_value="192.168.1.106",
        ):
            env = _daemon_ice_process_env(config)

        self.assertEqual(env["REACHY_EDGE_DAEMON_ICE_POLICY"], "route_pinned")
        self.assertEqual(
            env["REACHY_EDGE_DAEMON_ICE_LOCAL_ADDRESS"],
            "192.168.1.106",
        )

    def test_bridge_status_projects_daemon_ice_metrics(self) -> None:
        bridge = ExternalProcessBridge(kind="media_bridge")
        bridge._parse_metrics_line(  # noqa: SLF001 - protocol projection contract
            json.dumps(
                {
                    "event": "bridge.ice",
                    "policy": "route_pinned",
                    "localAddress": "192.168.1.106",
                    "localCandidates": [
                        {
                            "address": "192.168.1.106",
                            "port": 49744,
                            "protocol": "udp",
                            "type": "host",
                        }
                    ],
                    "gatheringState": "complete",
                    "connectionState": "connected",
                    "selectedCandidatePair": {
                        "id": "candidate-pair_1",
                        "state": "succeeded",
                    },
                    "lastStateChangedAt": "2026-07-17T00:00:00+00:00",
                }
            )
        )

        ice = bridge.status()["ice"]
        self.assertEqual(ice["policy"], "route_pinned")
        self.assertEqual(ice["localAddress"], "192.168.1.106")
        self.assertEqual(ice["localCandidates"][0]["address"], "192.168.1.106")
        self.assertEqual(ice["connectionState"], "connected")
        self.assertEqual(ice["selectedCandidatePair"]["state"], "succeeded")

    def test_native_publisher_metrics_survive_unrelated_voice_events(self) -> None:
        bridge = ExternalProcessBridge(kind="media_bridge")
        bridge._parse_metrics_line(  # noqa: SLF001 - protocol projection contract
            json.dumps(
                {
                    "event": "bridge.metrics",
                    "publisherTransport": "livekit_native",
                    "publisherInputFrames": 12,
                    "publisherPublishedFrames": 11,
                    "publisherDroppedFrames": 1,
                    "publisherQueueDepth": 0,
                    "participantSid": "PA_edge",
                    "videoTrackSid": "TR_video",
                    "firstPublishedAt": "2026-07-20T00:00:00+00:00",
                    "lastPublishedAt": "2026-07-20T00:00:01+00:00",
                }
            )
        )
        bridge._parse_metrics_line(  # noqa: SLF001 - unrelated state update
            json.dumps({"event": "bridge.voice", "state": "idle"})
        )

        status = bridge.status()
        self.assertEqual(status["publisherTransport"], "livekit_native")
        self.assertEqual(status["publisherInputFrames"], 12)
        self.assertEqual(status["publisherPublishedFrames"], 11)
        self.assertEqual(status["publisherDroppedFrames"], 1)
        self.assertEqual(status["participantSid"], "PA_edge")
        self.assertEqual(status["videoTrackSid"], "TR_video")

        pipeline = _media_pipeline(
            network={
                "selectedHardwareId": "robot-1",
                "robotIpv4": "192.168.1.108",
            },
            connections={"robotDaemon": {"state": "online"}},
            bridge={
                **status,
                "running": True,
                "decodedFrames": 12,
                "contentState": "healthy",
                "ice": {"connectionState": "connected"},
            },
            livekit={"state": "online", "videoTrackPresent": True},
            video_state="live",
        )
        publisher = next(stage for stage in pipeline if stage["id"] == "nativePublisher")
        self.assertEqual(publisher["state"], "ready")
        self.assertEqual(publisher["evidence"]["publishedFrames"], 11)

    def test_media_bridge_start_resets_previous_rtc_voice_session_metrics(self) -> None:
        bridge_script = Path(self.temp_dir.name) / "idle_bridge.py"
        bridge_script.write_text("import time\ntime.sleep(60)\n", encoding="utf-8")
        config = replace(
            self.config,
            media_bridge_command=f'"{sys.executable}" "{bridge_script}"',
        )
        bridge = ExternalProcessBridge(kind="media_bridge")
        bridge._state.voice_receive_path = "livekit_rtc_audio_stream"  # noqa: SLF001
        bridge._state.voice_rtc_connected = True  # noqa: SLF001
        bridge._state.voice_operator_participant_ready = True  # noqa: SLF001
        bridge._state.voice_participant_sid = "PA_stale"  # noqa: SLF001
        bridge._state.voice_track_sid = "TR_stale"  # noqa: SLF001
        bridge._state.voice_rtc_frames_per_second = 100.0  # noqa: SLF001
        bridge._state.voice_frame_size_ms = 10  # noqa: SLF001
        bridge._state.voice_queue_depth_frames = 4  # noqa: SLF001
        bridge._state.voice_queue_overflow_count = 3  # noqa: SLF001
        bridge._state.voice_underrun_count = 222  # noqa: SLF001
        bridge._state.voice_capture_processing_requested = True  # noqa: SLF001

        async def scenario() -> None:
            try:
                await bridge.start(config, source="daemon")
                voice = bridge.status()["voice"]
                self.assertEqual(voice["receivePath"], "")
                self.assertFalse(voice["rtcConnected"])
                self.assertFalse(voice["operatorParticipantReady"])
                self.assertEqual(voice["participantSid"], "")
                self.assertEqual(voice["trackSid"], "")
                self.assertEqual(voice["rtcFramesPerSecond"], 0.0)
                self.assertEqual(voice["frameSizeMs"], 0)
                self.assertEqual(voice["queueDepthFrames"], 0)
                self.assertEqual(voice["queueOverflowCount"], 0)
                self.assertEqual(voice["underrunCount"], 0)
                self.assertFalse(voice["captureProcessingRequested"])
            finally:
                await bridge.stop()

        asyncio.run(scenario())

    def test_media_bridge_stop_prefers_graceful_control_before_termination(self) -> None:
        bridge_script = Path(self.temp_dir.name) / "graceful_bridge.py"
        bridge_script.write_text(
            "import json,sys\n"
            "for line in sys.stdin:\n"
            "    command=json.loads(line)\n"
            "    if command.get('command') == 'bridge.stop':\n"
            "        print(json.dumps({'event':'bridge.control','state':'stopping',"
            "'operationId':command.get('operationId','')}), flush=True)\n"
            "        break\n",
            encoding="utf-8",
        )
        config = replace(
            self.config,
            media_bridge_command=f'"{sys.executable}" "{bridge_script}"',
        )
        bridge = ExternalProcessBridge(kind="media_bridge")

        async def scenario() -> None:
            await bridge.start(config, source="daemon")
            status = await bridge.stop()
            self.assertFalse(status["running"])
            self.assertTrue(status["stopExpected"])
            self.assertEqual(status["lastExitCode"], 0)
            self.assertTrue(
                any('"state": "stopping"' in line or '"state":"stopping"' in line
                    for line in status["stdoutTail"])
            )

        asyncio.run(scenario())

    def test_media_bridge_running_voice_status_exposes_audio_demand_facts(self) -> None:
        bridge = ExternalProcessBridge(kind="media_bridge")
        process = MagicMock()
        process.poll.return_value = None
        process.pid = 4242
        bridge._state.process = process  # noqa: SLF001
        bridge._state.voice_desktop_listen_desired = True  # noqa: SLF001
        bridge._state.voice_desktop_playback_enabled = True  # noqa: SLF001
        bridge._state.voice_audio_demand_reasons = ["desktop_listen"]  # noqa: SLF001
        bridge._state.voice_robot_audio_processing_active = True  # noqa: SLF001
        bridge._state.voice_daemon_audio_producer_present = True  # noqa: SLF001
        bridge._state.voice_gateway_state = "connected"  # noqa: SLF001
        bridge._state.voice_diagnostics_active = False  # noqa: SLF001

        voice = bridge.status()["voice"]

        self.assertTrue(voice["desktopListenDesired"])
        self.assertTrue(voice["desktopPlaybackEnabled"])
        self.assertEqual(voice["audioDemandReasons"], ["desktop_listen"])
        self.assertTrue(voice["robotAudioProcessingActive"])
        self.assertTrue(voice["daemonAudioProducerPresent"])
        self.assertEqual(voice["gatewayState"], "connected")
        self.assertFalse(voice["diagnosticsActive"])

    def test_stopped_bridge_does_not_project_stale_voice_runtime_as_current(self) -> None:
        bridge = ExternalProcessBridge(kind="media_bridge")
        bridge._state.voice_desktop_listen_desired = True  # noqa: SLF001
        bridge._state.voice_desktop_playback_enabled = True  # noqa: SLF001
        bridge._state.voice_audio_demand_reasons = ["desktop_listen"]  # noqa: SLF001
        bridge._state.voice_robot_audio_processing_active = True  # noqa: SLF001
        bridge._state.voice_daemon_audio_producer_present = True  # noqa: SLF001
        bridge._state.voice_gateway_state = "connected"  # noqa: SLF001
        bridge._state.voice_gateway_participant_sid = "PA_stale"  # noqa: SLF001
        bridge._state.voice_rtc_connected = True  # noqa: SLF001

        status = bridge.status()

        self.assertFalse(status["running"])
        self.assertFalse(status["voice"]["desktopListenDesired"])
        self.assertFalse(status["voice"]["desktopPlaybackEnabled"])
        self.assertEqual(status["voice"]["audioDemandReasons"], [])
        self.assertFalse(status["voice"]["robotAudioProcessingActive"])
        self.assertFalse(status["voice"]["daemonAudioProducerPresent"])
        self.assertEqual(status["voice"]["gatewayState"], "stopped")
        self.assertEqual(status["voice"]["gatewayParticipantSid"], "")
        self.assertFalse(status["voice"]["rtcConnected"])
        self.assertTrue(status["lastRun"]["voice"]["rtcConnected"])

    def test_daemon_ice_connecting_timeout_is_not_reported_as_h264_pad_timeout(self) -> None:
        bridge_script = Path(self.temp_dir.name) / "ice_stalled_bridge.py"
        bridge_script.write_text(
            "import json,time\n"
            "print(json.dumps({'event':'bridge.ice','policy':'route_pinned',"
            "'localAddress':'192.168.1.106','gatheringState':'complete',"
            "'connectionState':'checking','localCandidates':[]}), flush=True)\n"
            "print(json.dumps({'event':'bridge.phase','phase':'daemon_ice_connecting',"
            "'source':'daemon'}), flush=True)\n"
            "time.sleep(60)\n",
            encoding="utf-8",
        )
        config = replace(
            self.config,
            media_bridge_command=f'"{sys.executable}" "{bridge_script}"',
        )
        bridge = ExternalProcessBridge(kind="media_bridge")

        async def scenario() -> None:
            with self.assertRaises(MediaServiceError) as raised:
                await bridge.start_leased(
                    config,
                    extra_env={},
                    source="daemon",
                    room="reachy-test",
                    owner_id="flutter-ice-timeout",
                    readiness_timeout=0.2,
                )
            self.assertEqual(
                raised.exception.code,
                "edge_daemon_ice_connection_timeout",
            )
            self.assertEqual(
                raised.exception.detail["ice"]["connectionState"],
                "checking",
            )

        asyncio.run(scenario())

    def test_logs_limit_validation_uses_error_envelope(self) -> None:
        response = self.client.get("/api/v1/logs?limit=0", headers={"X-Request-ID": "req-logs"})

        self.assertEqual(response.status_code, 400)
        body = response.json()
        self.assertFalse(body["ok"])
        self.assertEqual(body["request_id"], "req-logs")
        self.assertEqual(body["error"]["code"], "edge_logs_limit_out_of_range")

    def test_livekit_token_returns_join_credentials(self) -> None:
        response = self.client.post(
            "/api/v1/livekit/token",
            json={"identity": "flutter-test", "name": "Flutter Test"},
        )

        self.assertEqual(response.status_code, 200)
        data = response.json()["data"]
        self.assertEqual(data["url"], "ws://127.0.0.1:3")
        self.assertEqual(data["room"], "reachy-test")
        self.assertEqual(data["identity"], "flutter-test")
        self.assertEqual(len(data["token"].split(".")), 3)
        self.assertNotIn("streamKey", data)
        self.assertNotIn("authToken", data)
        self.assertNotIn("liveKitApiSecret", data)
        self.assertNotIn("apiSecret", data)

    def test_livekit_url_uses_loopback_only_for_local_windows_client(self) -> None:
        configured = "ws://192.168.1.106:7880"

        self.assertEqual(
            _livekit_ws_url_for_client(configured, "127.0.0.1"),
            "ws://127.0.0.1:7880",
        )
        self.assertEqual(
            _livekit_ws_url_for_client(configured, "::1"),
            "ws://127.0.0.1:7880",
        )
        self.assertEqual(
            _livekit_ws_url_for_client(configured, "192.168.1.120"),
            configured,
        )

    def test_removed_ingress_routes_return_standard_not_found(self) -> None:
        status = self.client.get("/api/v1/livekit/ingress/whip/status")
        create = self.client.post(
            "/api/v1/livekit/ingress/whip",
            json={"room": "reachy-test"},
        )

        self.assertEqual(status.status_code, 404)
        self.assertEqual(create.status_code, 404)

    def test_media_bridge_start_reports_missing_command_without_jpeg_fallback(self) -> None:
        response = self.client.post("/api/v1/media/bridge/start")

        self.assertEqual(response.status_code, 501)
        body = response.json()
        self.assertFalse(body["ok"])
        self.assertEqual(body["error"]["code"], "edge_media_bridge_not_configured")
        self.assertEqual(body["error"]["detail"]["kind"], "media_bridge")

    def test_capture_master_switch_persists_and_blocks_bridge_start(self) -> None:
        disabled = self.client.put(
            "/api/v1/media/runtime",
            json={"captureEnabled": False},
        )

        self.assertEqual(disabled.status_code, 200)
        media = disabled.json()["data"]
        self.assertFalse(media["capture"]["captureEnabled"])
        self.assertEqual(media["video"]["state"], "disabled")
        blocked = self.client.post("/api/v1/media/bridge/start")
        self.assertEqual(blocked.status_code, 409)
        self.assertEqual(blocked.json()["error"]["code"], "edge_media_capture_disabled")

        persisted = create_app(config=self.config)
        self.assertFalse(persisted.state.media_runtime.capture_enabled)

        enabled = self.client.put(
            "/api/v1/media/runtime",
            json={"captureEnabled": True},
        )
        self.assertTrue(enabled.json()["data"]["capture"]["captureEnabled"])

    def test_media_bridge_status_exposes_observability_fields(self) -> None:
        response = self.client.get("/api/v1/media/bridge/status")

        self.assertEqual(response.status_code, 200)
        data = response.json()["data"]
        self.assertFalse(data["running"])
        self.assertIn("pid", data)
        self.assertIn("uptimeMs", data)
        self.assertIn("stdoutTail", data)
        self.assertIn("stderrTail", data)
        self.assertIn("fps", data)
        self.assertIn("lastFrameAt", data)
        self.assertIn("ready", data)
        self.assertIn("decoder", data)
        self.assertIn("contentState", data)
        self.assertIn("latestFrameWriteAt", data)
        self.assertIn("latestFrameError", data)
        self.assertIn("phase", data)
        self.assertIn("failureCode", data)
        self.assertIn("activeLeaseCount", data)
        self.assertIn("captureEnabled", data)
        self.assertIn("lastRun", data)
        self.assertEqual(data["mediaMode"], "idle")

    def test_stopped_bridge_keeps_diagnostics_without_reporting_live_metrics(self) -> None:
        bridge = self.app.state.media_bridge
        bridge._state.started_at = time.time() - 5
        bridge._state.fps = 24.9
        bridge._state.frames = 125
        bridge._state.last_frame_at = datetime.now(UTC).isoformat()
        bridge._state.latest_frame_write_at = bridge._state.last_frame_at
        bridge._state.decoder = "avdec_h264"
        bridge._state.content_state = "healthy"

        data = self.client.get("/api/v1/media/bridge/status").json()["data"]

        self.assertFalse(data["running"])
        self.assertEqual(data["fps"], 0)
        self.assertEqual(data["frames"], 0)
        self.assertEqual(data["lastFrameAt"], "")
        self.assertIsNone(data["lastFrameAgeMs"])
        self.assertEqual(data["lastRun"]["fps"], 24.9)
        self.assertEqual(data["lastRun"]["frames"], 125)
        self.assertEqual(data["lastRun"]["decoder"], "avdec_h264")

    def test_bluetooth_status_keeps_controller_and_connected_device(self) -> None:
        orchestrator = BluetoothOrchestrator()
        probe = {
            "reachable": True,
            "latencyMs": 4,
            "payload": {
                "ok": True,
                "data": {
                    "available": True,
                    "powered": True,
                    "pairing": False,
                    "devices": [
                        {
                            "address": "C8:68:DE:49:E8:08",
                            "name": "Mate 60",
                            "connected": True,
                        }
                    ],
                },
            },
            "error": "",
        }

        async def scenario() -> dict[str, object]:
            with patch(
                "windows_edge_backend.robot_services._probe_json",
                AsyncMock(return_value=probe),
            ):
                return await orchestrator.refresh(self.config)

        status = asyncio.run(scenario())
        self.assertEqual(status["state"], "connected")
        self.assertTrue(status["connected"])
        self.assertEqual(status["device"]["address"], "C8:68:DE:49:E8:08")
        self.assertTrue(status["controller"]["powered"])

    def test_bluetooth_start_reports_agent_player_failure_when_agent_is_unreachable(self) -> None:
        orchestrator = BluetoothOrchestrator()
        with self.assertRaises(MediaServiceError) as raised:
            asyncio.run(
                orchestrator.start(
                    self.config,
                    address="C8:68:DE:49:E8:08",
                )
            )
        self.assertEqual(
            raised.exception.code,
            "edge_bluetooth_player_start_failed",
        )

    def test_bluetooth_api_keeps_daemon_media_and_calls_exclusive_player(self) -> None:
        with patch(
            "windows_edge_backend.robot_services.daemon_media_action",
            AsyncMock(),
        ) as daemon_action, patch.object(
            self.app.state.bluetooth,
            "start",
            AsyncMock(return_value={"state": "bluetooth", "running": True}),
        ) as exclusive_start:
            response = self.client.post(
                "/api/v1/media/bluetooth/start",
                json={"address": "C8:68:DE:49:E8:08"},
            )

        self.assertEqual(response.status_code, 200)
        daemon_action.assert_not_awaited()
        exclusive_start.assert_awaited_once_with(
            self.config,
            address="C8:68:DE:49:E8:08",
        )
        self.assertEqual(self.app.state.daemon_media.status()["consumers"], [])

        with patch.object(
            self.app.state.bluetooth,
            "stop",
            AsyncMock(return_value={"state": "connected", "running": False}),
        ):
            stopped = self.client.post("/api/v1/media/bluetooth/stop")
        self.assertEqual(stopped.status_code, 200)
        self.assertFalse(stopped.json()["data"]["bluetooth"]["running"])
        self.assertEqual(self.app.state.daemon_media.status()["consumers"], [])

    def test_bluetooth_entry_suspends_audio_without_stopping_video_bridge(self) -> None:
        bridge = self.app.state.media_bridge
        with patch.object(
            bridge,
            "status",
            return_value={"running": True, "activeLeaseCount": 1},
        ), patch.object(
            bridge,
            "send_control",
            AsyncMock(return_value={"state": "suspended"}),
        ) as control, patch.object(
            self.app.state.bluetooth,
            "start",
            AsyncMock(return_value={"state": "bluetooth", "running": True}),
        ):
            result = asyncio.run(
                _enter_bluetooth_mode(self.app, address="C8:68:DE:49:E8:08")
            )

        self.assertTrue(result["running"])
        control.assert_awaited_once()
        self.assertEqual(control.await_args.args[0], "audio.suspend")
        self.assertEqual(control.await_args.kwargs["payload"]["reason"], "bluetooth")

    def test_daemon_media_is_acquired_once_and_released_by_last_consumer(self) -> None:
        coordinator = DaemonMediaCoordinator()
        action = AsyncMock(
            side_effect=[
                {"action": "acquire", "result": {"status": "ok"}},
                {"action": "release", "result": {"status": "ok"}},
            ]
        )

        async def scenario() -> None:
            with patch(
                "windows_edge_backend.robot_services.daemon_media_action",
                action,
            ):
                await coordinator.acquire(self.config, "video")
                await coordinator.acquire(self.config, "bluetooth")
                await coordinator.release(self.config, "video")
                self.assertEqual(
                    coordinator.status()["consumers"],
                    ["bluetooth"],
                )
                await coordinator.release(self.config, "bluetooth")

        asyncio.run(scenario())
        self.assertEqual(action.await_count, 2)
        self.assertEqual(action.await_args_list[0].args[1], "acquire")
        self.assertEqual(action.await_args_list[1].args[1], "release")
        self.assertFalse(coordinator.status()["edgeOwned"])

    def test_daemon_media_duplicate_consumer_is_idempotent(self) -> None:
        coordinator = DaemonMediaCoordinator()
        action = AsyncMock(
            return_value={"action": "acquire", "result": {"status": "ok"}}
        )

        async def scenario() -> None:
            with patch(
                "windows_edge_backend.robot_services.daemon_media_action",
                action,
            ):
                await coordinator.acquire(self.config, "video")
                await coordinator.acquire(self.config, "video")

        asyncio.run(scenario())
        self.assertEqual(action.await_count, 1)
        self.assertEqual(coordinator.status()["consumers"], ["video"])

    def test_audio_test_consumer_coexists_with_video_without_releasing_video(self) -> None:
        coordinator = DaemonMediaCoordinator()
        action = AsyncMock(
            side_effect=[
                {"action": "acquire", "result": {"status": "ok"}},
                {"action": "release", "result": {"status": "ok"}},
            ]
        )

        async def scenario() -> None:
            with patch(
                "windows_edge_backend.robot_services.daemon_media_action",
                action,
            ):
                await coordinator.acquire(self.config, "video")
                await coordinator.acquire(self.config, "audio_test")
                await coordinator.release(self.config, "audio_test")
                self.assertEqual(coordinator.status()["consumers"], ["video"])
                await coordinator.release(self.config, "video")

        asyncio.run(scenario())
        self.assertEqual(action.await_count, 2)
        self.assertEqual(action.await_args_list[0].args[1], "acquire")
        self.assertEqual(action.await_args_list[1].args[1], "release")

    def test_audio_test_sound_acquires_calls_and_releases_daemon_media(self) -> None:
        events: list[str] = []

        async def acquire(_config: EdgeBackendConfig, consumer: str) -> dict[str, object]:
            events.append(f"acquire:{consumer}")
            return {"consumers": [consumer]}

        async def play(_config: EdgeBackendConfig) -> dict[str, object]:
            events.append("play")
            return {"status": "ok", "message": "Test sound played"}

        async def release(_config: EdgeBackendConfig, consumer: str) -> dict[str, object]:
            events.append(f"release:{consumer}")
            return {"consumers": []}

        with (
            patch.object(self.app.state.daemon_media, "acquire", side_effect=acquire),
            patch("windows_edge_backend.app.play_daemon_test_sound", side_effect=play),
            patch.object(self.app.state.daemon_media, "release", side_effect=release),
        ):
            response = self.client.post("/api/v1/audio/test-sound")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["data"]["status"], "ok")
        self.assertEqual(events, ["acquire:audio_test", "play", "release:audio_test"])

    def test_audio_test_sound_releases_media_when_daemon_is_busy(self) -> None:
        release = AsyncMock(return_value={"consumers": []})
        busy = MediaServiceError(
            "edge_audio_test_busy",
            "Robot audio device is currently busy",
            status_code=409,
        )
        with (
            patch.object(
                self.app.state.daemon_media,
                "acquire",
                AsyncMock(return_value={"consumers": ["audio_test"]}),
            ),
            patch("windows_edge_backend.app.play_daemon_test_sound", AsyncMock(side_effect=busy)),
            patch.object(self.app.state.daemon_media, "release", release),
        ):
            response = self.client.post("/api/v1/audio/test-sound")

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["error"]["code"], "edge_audio_test_busy")
        release.assert_awaited_once_with(self.config, "audio_test")

    def test_audio_status_uses_stable_snake_case_probe_errors(self) -> None:
        responses = [
            {"reachable": False, "payload": None, "error": "routes timeout"},
            {"reachable": False, "payload": None, "error": "output timeout"},
            {"reachable": False, "payload": None, "error": "mic timeout"},
        ]

        async def scenario() -> dict[str, object]:
            with patch(
                "windows_edge_backend.robot_services._probe_json",
                AsyncMock(side_effect=responses),
            ):
                return await probe_robot_audio_status(
                    self.config,
                    client=AsyncMock(),
                )

        status = asyncio.run(scenario())
        self.assertEqual(status["state"], "offline")
        self.assertEqual(
            [error["code"] for error in status["errors"]],
            [
                "edge_audio_routes_unavailable",
                "edge_output_volume_unavailable",
                "edge_microphone_volume_unavailable",
            ],
        )

    def test_connection_probe_does_not_collect_full_agent_snapshot(self) -> None:
        responses = [
            {"reachable": True, "payload": {"released": True}, "latencyMs": 8, "error": ""},
            {"reachable": True, "payload": {"ok": True, "data": {"status": "ok"}}, "latencyMs": 12, "error": ""},
        ]

        async def scenario() -> tuple[dict[str, object], AsyncMock]:
            probe = AsyncMock(side_effect=responses)
            with patch("windows_edge_backend.robot_services._probe_json", probe):
                value = await probe_robot_connections(self.config, client=AsyncMock())
            return value, probe

        value, probe = asyncio.run(scenario())
        self.assertEqual(probe.await_count, 2)
        self.assertNotIn("snapshot", value["machineAgent"])
        self.assertEqual(value["machineAgent"]["state"], "online")

    def test_agent_snapshot_probe_is_independent_from_liveness(self) -> None:
        response = {
            "reachable": True,
            "payload": {"ok": True, "data": {"timestamp": 123}},
            "latencyMs": 987,
            "error": "",
        }

        async def scenario() -> dict[str, object]:
            with patch(
                "windows_edge_backend.robot_services._probe_json",
                AsyncMock(return_value=response),
            ):
                return await probe_agent_snapshot(self.config, client=AsyncMock())

        value = asyncio.run(scenario())
        self.assertTrue(value["snapshotReachable"])
        self.assertEqual(value["snapshotLatencyMs"], 987)
        self.assertEqual(value["snapshot"], {"timestamp": 123})

    def test_bluetooth_start_capability_has_specific_reason_codes(self) -> None:
        values = {
            "capture_enabled": True,
            "video_state": "idle",
            "bridge": {"configured": True, "running": False},
            "connections": {
                "robotDaemon": {"state": "online"},
                "machineAgent": {"state": "online"},
            },
            "livekit": {"state": "online"},
            "recording": {"running": False},
            "library": {"ok": True},
        }
        disconnected = _capabilities(
            **values,
            bluetooth={"connected": False, "supported": True, "running": False},
        )
        self.assertFalse(disconnected["canStartBluetooth"]["allowed"])
        self.assertEqual(
            disconnected["canStartBluetooth"]["reasonCode"],
            "bluetooth_device_not_connected",
        )
        running = _capabilities(
            **values,
            bluetooth={"connected": True, "supported": True, "running": True},
        )
        self.assertEqual(
            running["canStartBluetooth"]["reasonCode"],
            "bluetooth_already_running",
        )
        self.assertFalse(running["canStartRecording"]["allowed"])
        self.assertEqual(
            running["canStartRecording"]["reasonCode"],
            "bluetooth_audio_active",
        )
        unsupported = _capabilities(
            **values,
            bluetooth={"connected": True, "supported": False, "running": False},
        )
        self.assertEqual(
            unsupported["canStartBluetooth"]["reasonCode"],
            "bluetooth_audio_official_path_unsupported",
        )

    def test_media_overall_follows_canonical_subsystem_states(self) -> None:
        common = {
            "video_state": "idle",
            "recording": {"state": "idle"},
            "audio": {"state": "online", "errors": []},
            "errors": [],
        }

        self.assertEqual(
            _media_overall(**common, bluetooth={"state": "playing"}),
            "ready",
        )
        self.assertEqual(
            _media_overall(**common, bluetooth={"state": "degraded"}),
            "degraded",
        )
        self.assertEqual(
            _media_overall(**common, bluetooth={"state": "faulted"}),
            "faulted",
        )
        self.assertEqual(
            _media_overall(
                **{**common, "audio": {"state": "online", "errors": [{}]}},
                bluetooth={"state": "connected"},
            ),
            "degraded",
        )

    def test_media_mode_exposes_video_bluetooth_coexistence(self) -> None:
        self.assertEqual(_media_mode("idle", {"running": False}, {}), "idle")
        self.assertEqual(
            _media_mode("live", {"running": True}, {"running": False}),
            "video",
        )
        self.assertEqual(
            _media_mode("idle", {"running": False}, {"running": True}),
            "bluetooth",
        )
        self.assertEqual(
            _media_mode("live", {"running": True}, {"running": True}),
            "video_bluetooth",
        )
        self.assertEqual(
            _media_mode(
                "idle",
                {"running": False},
                {"state": "bluetooth_switching"},
            ),
            "bluetooth_switching",
        )
        self.assertEqual(
            _media_mode("faulted", {"running": False}, {}),
            "faulted",
        )
        self.assertEqual(
            _media_mode(
                "live",
                {"running": True},
                {
                    "state": "bluetooth_switching",
                    "requested": True,
                    "running": True,
                },
            ),
            "video_bluetooth",
        )
        self.assertEqual(
            _audio_mode(
                {},
                {
                    "state": "bluetooth_switching",
                    "requested": True,
                    "running": True,
                },
            ),
            "bluetooth",
        )
        self.assertEqual(
            _audio_mode(
                {"voice": {"state": "faulted", "fault": "voice_clock_overflow"}},
                {},
            ),
            "faulted",
        )

    def test_bridge_start_without_owner_receives_expiring_admin_lease(self) -> None:
        self.app.state.edge_config = replace(
            self.config,
            media_bridge_command='python "tools/edge_media_bridge_gst.py"',
        )
        bridge_status = {
            "running": True,
            "ready": True,
            "lease": {
                "id": "lease-admin",
                "expiresAt": 1,
                "ttlSeconds": 45,
            },
        }
        with (
            patch.object(
                self.app.state.media_bridge,
                "start_leased",
                AsyncMock(return_value=bridge_status),
            ) as start_leased,
            patch.object(
                self.app.state.status_aggregator,
                "wait_video_live",
                AsyncMock(return_value={"media": {"video": {"state": "live"}}}),
            ),
            patch.object(
                self.app.state.media_bridge,
                "mark_livekit_track_published",
            ) as mark_published,
            patch.object(
                self.app.state.media_bridge,
                "status",
                return_value={"running": True, "ready": True},
            ),
        ):
            response = self.client.post(
                "/api/v1/media/bridge/start",
                json={"source": "daemon", "room": "reachy-test"},
                headers={"X-Request-ID": "admin-start"},
            )

        self.assertEqual(response.status_code, 200)
        owner_id = start_leased.await_args.kwargs["owner_id"]
        self.assertEqual(owner_id, "edge-admin-admin-start")
        self.assertEqual(response.json()["data"]["lease"]["id"], "lease-admin")
        mark_published.assert_called_once_with()

    def test_video_start_during_bluetooth_keeps_player_and_suspends_bridge_audio(self) -> None:
        self.app.state.edge_config = replace(
            self.config,
            media_bridge_command='python "tools/edge_media_bridge_gst.py"',
        )
        lease = {"id": "lease-bt", "expiresAt": 1, "ttlSeconds": 45}
        with (
            patch.object(
                self.app.state.bluetooth,
                "cached_status",
                return_value={"running": True, "playerPid": 4242},
            ),
            patch.object(
                self.app.state.media_bridge,
                "start_leased",
                AsyncMock(return_value={"running": True, "ready": True, "lease": lease}),
            ),
            patch.object(
                self.app.state.status_aggregator,
                "wait_video_live",
                AsyncMock(return_value={"media": {"video": {"state": "live"}}}),
            ),
            patch.object(
                self.app.state.media_bridge,
                "status",
                return_value={"running": True, "ready": True, "lease": lease},
            ),
            patch.object(
                self.app.state.media_bridge,
                "send_control",
                AsyncMock(return_value={"state": "suspended"}),
            ) as control,
            patch.object(self.app.state.bluetooth, "stop", AsyncMock()) as bluetooth_stop,
        ):
            response = self.client.post(
                "/api/v1/media/bridge/start",
                json={"source": "daemon", "room": "reachy-test", "ownerId": "flutter-1"},
            )

        self.assertEqual(response.status_code, 200)
        bluetooth_stop.assert_not_awaited()
        control.assert_awaited_once()
        self.assertEqual(control.await_args.args[0], "audio.suspend")
        self.assertEqual(control.await_args.kwargs["payload"]["reason"], "bluetooth")

    def test_desktop_listen_is_an_explicit_bridge_demand(self) -> None:
        with patch.object(
            self.app.state.media_bridge, "validate_lease", AsyncMock()
        ), patch.object(
            self.app.state.media_bridge,
            "send_control",
            AsyncMock(
                return_value={
                    "state": "starting",
                    "desktopListenDesired": True,
                    "operationId": "listen-1",
                }
            ),
        ) as control, patch.object(
            self.app.state.media_bridge,
            "status",
            return_value={
                "voice": {
                    "desktopListenDesired": True,
                    "desktopPlaybackEnabled": False,
                    "robotAudioProcessingActive": True,
                }
            },
        ):
            response = self.client.put(
                "/api/v1/media/audio/desktop-listen",
                json={
                    "enabled": True,
                    "leaseId": "lease-1",
                    "identity": "flutter-test",
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["data"]["desiredEnabled"])
        self.assertFalse(response.json()["data"]["playbackEnabled"])
        self.assertEqual(control.await_args.args[0], "audio.listen.start")

    def test_mutating_voice_diagnostic_profile_is_rejected(self) -> None:
        response = self.client.post(
            "/api/v1/media/voice/diagnostics/session/start",
            json={
                "profile": "mutating_profile",
                "leaseId": "lease-1",
                "identity": "flutter-test",
            },
        )

        self.assertEqual(response.status_code, 400)
        self.assertEqual(
            response.json()["error"]["code"],
            "edge_media_voice_diagnostic_profile_invalid",
        )

    def test_baseline_voice_diagnostics_reads_xmos_without_writing(self) -> None:
        with patch.object(
            self.app.state.media_bridge,
            "validate_lease",
            AsyncMock(),
        ), patch.object(
            self.app.state.media_bridge,
            "send_control",
            AsyncMock(
                side_effect=[{
                    "state": "diagnostic_ready",
                    "diagnosticsActive": True,
                }, {
                    "state": "idle",
                    "diagnosticsActive": False,
                }, {
                    "state": "diagnostic_ready",
                    "diagnosticsActive": True,
                }]
            ),
        ), patch.object(
            self.app.state.media_bridge,
            "status",
            return_value={"running": True, "voice": {}},
        ), patch(
            "windows_edge_backend.app.get_daemon_audio_parameter",
            AsyncMock(side_effect=lambda _config, name: {"name": name, "values": [1]}),
        ) as read_parameter, patch(
            "windows_edge_backend.app.clear_daemon_incoming_audio",
            AsyncMock(return_value={"cleared": True}),
        ):
            response = self.client.post(
                "/api/v1/media/voice/diagnostics/session/start",
                json={
                    "profile": "baseline",
                    "leaseId": "lease-1",
                    "identity": "flutter-test",
                    "captureAudioEvidence": True,
                },
            )
            stopped = self.client.post(
                "/api/v1/media/voice/diagnostics/session/stop"
            )
            restarted = self.client.post(
                "/api/v1/media/voice/diagnostics/session/start",
                json={
                    "profile": "baseline",
                    "leaseId": "lease-1",
                    "identity": "flutter-test",
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(stopped.status_code, 200)
        self.assertEqual(restarted.status_code, 200)
        data = response.json()["data"]
        self.assertEqual(data["xmosStatus"]["PP_ECHOONOFF"], [1])
        self.assertEqual(data["xmosStatus"]["AEC_AECCONVERGED"], [1])
        self.assertTrue(data["captureAudioEvidence"])
        self.assertTrue(data["sessionId"].startswith("echo-"))
        self.assertGreater(read_parameter.await_count, 0)
        self.assertTrue(self.app.state.voice_diagnostics["active"])

    def test_repeated_same_voice_diagnostic_start_is_idempotent(self) -> None:
        voice = {
            "state": "diagnostic_ready",
            "diagnosticsActive": True,
            "operatorParticipantReady": True,
            "trackSid": "TR_operator_mic",
        }
        with patch.object(
            self.app.state.media_bridge,
            "validate_lease",
            AsyncMock(),
        ), patch.object(
            self.app.state.media_bridge,
            "send_control",
            AsyncMock(return_value=voice),
        ) as control, patch.object(
            self.app.state.media_bridge,
            "status",
            return_value={"running": True, "voice": voice},
        ), patch(
            "windows_edge_backend.app.get_daemon_audio_parameter",
            AsyncMock(
                side_effect=lambda _config, name: {"name": name, "values": [1]}
            ),
        ):
            payload = {
                "profile": "baseline",
                "leaseId": "lease-1",
                "identity": "flutter-test",
            }
            started = self.client.post(
                "/api/v1/media/voice/diagnostics/session/start",
                json=payload,
            )
            repeated = self.client.post(
                "/api/v1/media/voice/diagnostics/session/start",
                json=payload,
            )

        self.assertEqual(started.status_code, 200)
        self.assertEqual(repeated.status_code, 200)
        self.assertTrue(repeated.json()["data"]["reused"])
        self.assertEqual(control.await_count, 1)

    def test_ptt_owns_gate_and_flushes_daemon_audio_on_stop(self) -> None:
        with patch.object(
            self.app.state.media_bridge,
            "validate_lease",
            AsyncMock(),
        ), patch.object(
            self.app.state.media_bridge,
            "status",
            return_value={
                "running": True,
                "ready": True,
                "voice": {
                    "diagnosticsActive": True,
                    "robotAudioLive": False,
                    "operatorAudioLive": True,
                    "returnAudioReady": True,
                    "rtcConnected": True,
                    "operatorParticipantReady": True,
                    "trackSid": "TR_operator_mic",
                    "gatewayParticipantSid": "PA_gateway",
                    "robotTrackSid": "",
                    "transport": "livekit_native_audio",
                    "fault": "",
                    "receivePath": "livekit_rtc_audio_stream",
                },
            },
        ), patch.object(
            self.app.state.media_bridge,
            "send_control",
            AsyncMock(
                side_effect=[
                    {
                        "state": "active",
                        "operatorGateOpen": True,
                        "robotAudioSuppressed": True,
                    },
                    {
                        "state": "draining",
                        "operatorGateOpen": False,
                        "robotAudioSuppressed": True,
                        "queueDepthMs": 0,
                    },
                    {
                        "state": "idle",
                        "operatorGateOpen": False,
                        "robotAudioSuppressed": False,
                    },
                ]
            ),
        ) as control, patch(
            "windows_edge_backend.app.clear_daemon_incoming_audio",
            AsyncMock(return_value={"cleared": True}),
        ) as clear_audio:
            started = self.client.post(
                "/api/v1/media/voice/ptt/start",
                json={"leaseId": "lease-1", "identity": "flutter-test"},
            )
            stopped = self.client.post(
                "/api/v1/media/voice/ptt/stop",
                json={
                    "identity": "flutter-test",
                    "leaseId": "lease-1",
                    "operationId": started.json()["data"]["operationId"],
                    "generation": started.json()["data"]["generation"],
                },
            )
            repeated = self.client.post(
                "/api/v1/media/voice/ptt/stop",
                json={
                    "identity": "flutter-test",
                    "leaseId": "lease-1",
                    "operationId": started.json()["data"]["operationId"],
                    "generation": started.json()["data"]["generation"],
                },
            )

        self.assertEqual(started.status_code, 200)
        self.assertTrue(started.json()["data"]["operatorGateOpen"])
        self.assertEqual(stopped.status_code, 200)
        self.assertFalse(stopped.json()["data"]["operatorGateOpen"])
        self.assertEqual(control.await_args_list[0].args[0], "ptt.start")
        self.assertEqual(control.await_args_list[1].args[0], "ptt.stop")
        self.assertEqual(control.await_args_list[2].args[0], "ptt.release")
        self.assertTrue(stopped.json()["data"]["daemonQueueCleared"])
        self.assertEqual(repeated.status_code, 200)
        self.assertFalse(repeated.json()["data"]["performed"])
        self.assertEqual(repeated.json()["data"]["reason"], "already_idle")
        clear_audio.assert_awaited_once()

    def test_twenty_ptt_cycles_have_one_clear_and_one_release_each(self) -> None:
        ready_status = {
            "running": True,
            "voice": {
                "diagnosticsActive": True,
                "operatorAudioLive": True,
                "returnAudioReady": True,
                "rtcConnected": True,
                "operatorParticipantReady": True,
                "trackSid": "TR_operator_mic",
                "gatewayParticipantSid": "PA_gateway",
                "transport": "livekit_native_audio",
                "receivePath": "livekit_rtc_audio_stream",
                "fault": "",
            },
        }

        async def control_result(command, **_kwargs):
            if command == "ptt.start":
                return {"state": "active", "operatorGateOpen": True, "robotAudioSuppressed": True}
            if command == "ptt.stop":
                return {"state": "draining", "operatorGateOpen": False, "robotAudioSuppressed": True}
            return {"state": "idle", "operatorGateOpen": False, "robotAudioSuppressed": False}

        with patch.object(
            self.app.state.media_bridge,
            "validate_lease",
            AsyncMock(),
        ), patch.object(
            self.app.state.media_bridge,
            "status",
            return_value=ready_status,
        ), patch.object(
            self.app.state.media_bridge,
            "send_control",
            AsyncMock(side_effect=control_result),
        ) as control, patch(
            "windows_edge_backend.app.clear_daemon_incoming_audio",
            AsyncMock(return_value={"cleared": True}),
        ) as clear_audio:
            for index in range(20):
                started = self.client.post(
                    "/api/v1/media/voice/ptt/start",
                    json={
                        "leaseId": "lease-1",
                        "identity": "flutter-test",
                        "operationId": f"cycle-{index}",
                    },
                )
                self.assertEqual(started.status_code, 200)
                data = started.json()["data"]
                stopped = self.client.post(
                    "/api/v1/media/voice/ptt/stop",
                    json={
                        "identity": "flutter-test",
                        "leaseId": "lease-1",
                        "operationId": data["operationId"],
                        "generation": data["generation"],
                    },
                )
                self.assertEqual(stopped.status_code, 200)
                self.assertTrue(stopped.json()["data"]["daemonQueueCleared"])

        self.assertEqual(clear_audio.await_count, 20)
        commands = [item.args[0] for item in control.await_args_list]
        self.assertEqual(commands.count("ptt.start"), 20)
        self.assertEqual(commands.count("ptt.stop"), 20)
        self.assertEqual(commands.count("ptt.release"), 20)

    def test_ptt_clear_failure_stays_suppressed_and_never_releases(self) -> None:
        ready_status = {
            "running": True,
            "voice": {
                "diagnosticsActive": True,
                "operatorAudioLive": True,
                "returnAudioReady": True,
                "rtcConnected": True,
                "operatorParticipantReady": True,
                "trackSid": "TR_operator_mic",
                "gatewayParticipantSid": "PA_gateway",
                "transport": "livekit_native_audio",
                "receivePath": "livekit_rtc_audio_stream",
                "fault": "",
            },
        }

        async def control_result(command, **_kwargs):
            return {
                "state": "active" if command == "ptt.start" else "draining",
                "operatorGateOpen": command == "ptt.start",
                "robotAudioSuppressed": True,
            }

        with patch.object(
            self.app.state.media_bridge,
            "validate_lease",
            AsyncMock(),
        ), patch.object(
            self.app.state.media_bridge,
            "status",
            return_value=ready_status,
        ), patch.object(
            self.app.state.media_bridge,
            "send_control",
            AsyncMock(side_effect=control_result),
        ) as control, patch(
            "windows_edge_backend.app.clear_daemon_incoming_audio",
            AsyncMock(
                side_effect=MediaServiceError(
                    "edge_daemon_audio_clear_failed",
                    "clear failed",
                    status_code=502,
                )
            ),
        ):
            started = self.client.post(
                "/api/v1/media/voice/ptt/start",
                json={"leaseId": "lease-1", "identity": "flutter-test"},
            )
            data = started.json()["data"]
            stopped = self.client.post(
                "/api/v1/media/voice/ptt/stop",
                json={
                    "identity": "flutter-test",
                    "leaseId": "lease-1",
                    "operationId": data["operationId"],
                    "generation": data["generation"],
                },
            )

        self.assertEqual(stopped.status_code, 502)
        self.assertEqual(self.app.state.ptt["state"], "fault")
        self.assertTrue(self.app.state.ptt["robotAudioSuppressed"])
        self.assertNotIn(
            "ptt.release",
            [item.args[0] for item in control.await_args_list],
        )

    def test_media_bridge_leases_share_and_stop_on_last_release(self) -> None:
        bridge_script = Path(self.temp_dir.name) / "ready_bridge.py"
        bridge_script.write_text(
            "import datetime,json,time\n"
            "print(json.dumps({\"event\":\"bridge.stats\","
            "\"source\":\"daemon\",\"frames\":1,\"fps\":25.0,"
            "\"lastFrameAt\":datetime.datetime.now(datetime.UTC).isoformat(),\"decoder\":\"avdec_h264\","
            "\"inputCaps\":\"video/x-h264\","
            "\"outputCaps\":\"video/x-raw,format=I420\","
            "\"contentState\":\"healthy\",\"lumaRange\":100}), flush=True)\n"
            "time.sleep(60)\n",
            encoding="utf-8",
        )
        config = replace(
            self.config,
            media_bridge_command=f'"{sys.executable}" "{bridge_script}"',
            bridge_lease_ttl_seconds=1,
        )
        bridge = ExternalProcessBridge(kind="media_bridge")

        async def scenario() -> None:
            first = await bridge.start_leased(
                config,
                extra_env={},
                source="daemon",
                room="reachy-test",
                owner_id="flutter-one",
                readiness_timeout=3,
            )
            self.assertTrue(first["ready"])
            self.assertEqual(first["decoder"], "avdec_h264")
            self.assertEqual(first["activeLeaseCount"], 1)

            second = await bridge.start_leased(
                config,
                extra_env={},
                source="daemon",
                room="reachy-test",
                owner_id="flutter-two",
                readiness_timeout=3,
            )
            self.assertEqual(second["activeLeaseCount"], 2)
            self.assertEqual(first["pid"], second["pid"])

            suspended = await bridge.suspend_for_bluetooth()
            self.assertTrue(suspended["hadVideoIntent"])
            self.assertTrue(suspended["suspendedForBluetooth"])
            self.assertFalse(suspended["running"])
            self.assertEqual(suspended["desiredState"], "live")
            await bridge.renew_lease(first["lease"]["id"])

            restored = await bridge.resume_from_bluetooth()
            self.assertTrue(restored["restored"])
            self.assertTrue(restored["running"])
            self.assertFalse(restored["suspendedForBluetooth"])

            with self.assertRaises(MediaServiceError) as conflict:
                await bridge.start_leased(
                    config,
                    extra_env={},
                    source="daemon",
                    room="other-room",
                    owner_id="flutter-three",
                    readiness_timeout=3,
                )
            self.assertEqual(
                conflict.exception.code,
                "edge_media_bridge_lease_conflict",
            )

            renewed = await bridge.renew_lease(first["lease"]["id"])
            self.assertGreater(
                renewed["lease"]["expiresAt"],
                first["lease"]["expiresAt"],
            )
            released = await bridge.release_lease(first["lease"]["id"])
            self.assertTrue(released["running"])
            self.assertEqual(released["activeLeaseCount"], 1)
            stopped = await bridge.release_lease(second["lease"]["id"])
            self.assertFalse(stopped["running"])
            self.assertEqual(stopped["activeLeaseCount"], 0)
            self.assertEqual(stopped["state"], "stopped")
            self.assertTrue(stopped["stopExpected"])

        asyncio.run(scenario())

    def test_media_bridge_expired_last_lease_stops_process(self) -> None:
        bridge_script = Path(self.temp_dir.name) / "expiring_bridge.py"
        bridge_script.write_text(
            "import datetime,json,time\n"
            "print(json.dumps({\"event\":\"bridge.stats\","
            "\"source\":\"daemon\",\"frames\":1,\"fps\":25.0,"
            "\"lastFrameAt\":datetime.datetime.now(datetime.UTC).isoformat(),\"decoder\":\"avdec_h264\","
            "\"contentState\":\"healthy\"}), flush=True)\n"
            "time.sleep(60)\n",
            encoding="utf-8",
        )
        config = replace(
            self.config,
            media_bridge_command=f'"{sys.executable}" "{bridge_script}"',
            bridge_lease_ttl_seconds=1,
        )
        bridge = ExternalProcessBridge(kind="media_bridge")

        async def scenario() -> None:
            await bridge.start_leased(
                config,
                extra_env={},
                source="daemon",
                room="reachy-test",
                owner_id="flutter-expiring",
                readiness_timeout=3,
            )
            await asyncio.sleep(1.1)
            result = await bridge.reap_expired_leases()
            self.assertEqual(result["expiredLeaseCount"], 1)
            self.assertTrue(result["stopped"])
            self.assertFalse(result["running"])

        asyncio.run(scenario())

    def test_media_bridge_timeout_preserves_phase_and_stdio(self) -> None:
        bridge_script = Path(self.temp_dir.name) / "stalled_bridge.py"
        bridge_script.write_text(
            "import json,time\n"
            "print(json.dumps({\"event\":\"bridge.phase\",\"phase\":\"daemon_signaling\","
            "\"source\":\"daemon\"}), flush=True)\n"
            "print(\"waiting for daemon pad\", flush=True)\n"
            "time.sleep(60)\n",
            encoding="utf-8",
        )
        config = replace(
            self.config,
            media_bridge_command=f'"{sys.executable}" "{bridge_script}"',
        )
        bridge = ExternalProcessBridge(kind="media_bridge")

        async def scenario() -> None:
            with self.assertRaises(MediaServiceError) as raised:
                await bridge.start_leased(
                    config,
                    extra_env={},
                    source="daemon",
                    room="reachy-test",
                    owner_id="flutter-timeout",
                    readiness_timeout=0.2,
                )
            self.assertEqual(raised.exception.code, "edge_daemon_video_pad_timeout")
            self.assertEqual(raised.exception.detail["phase"], "daemon_signaling")
            self.assertTrue(
                any("waiting for daemon pad" in line for line in raised.exception.detail["stdoutTail"])
            )
            status = bridge.status()
            self.assertEqual(status["phase"], "daemon_signaling")
            self.assertEqual(status["failureCode"], "edge_daemon_video_pad_timeout")
            self.assertIn("no H.264 video pad", status["lastError"])
            self.assertFalse(status["running"])

        asyncio.run(scenario())

    def test_media_bridge_reports_daemon_producer_discovery_timeout(self) -> None:
        bridge_script = Path(self.temp_dir.name) / "producer_wait_bridge.py"
        bridge_script.write_text(
            "import json,time\n"
            "print(json.dumps({\"event\":\"bridge.phase\","
            "\"phase\":\"producer_discovery\",\"source\":\"daemon\"}), flush=True)\n"
            "time.sleep(60)\n",
            encoding="utf-8",
        )
        config = replace(
            self.config,
            media_bridge_command=f'"{sys.executable}" "{bridge_script}"',
        )
        bridge = ExternalProcessBridge(kind="media_bridge")

        async def scenario() -> None:
            with self.assertRaises(MediaServiceError) as raised:
                await bridge.start_leased(
                    config,
                    extra_env={},
                    source="daemon",
                    room="reachy-test",
                    owner_id="flutter-producer-timeout",
                    readiness_timeout=0.2,
                )
            self.assertEqual(
                raised.exception.code,
                "edge_daemon_producer_discovery_timeout",
            )
            self.assertEqual(raised.exception.detail["phase"], "producer_discovery")
            self.assertFalse(bridge.status()["running"])

        asyncio.run(scenario())

    @unittest.skipUnless(os.name == "nt", "Windows Job Object contract")
    def test_job_object_close_terminates_owned_bridge_process(self) -> None:
        containment = ProcessContainment("test-job-close")
        process = containment.spawn(
            [sys.executable, "-c", "import time; time.sleep(60)"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
        )
        try:
            self.assertIsNone(process.poll())
            containment.close()
            process.wait(timeout=5)
            self.assertIsNotNone(process.returncode)
        finally:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)

    def test_runtime_identity_removes_only_its_own_record(self) -> None:
        path = Path(self.temp_dir.name) / "edge-runtime.json"
        with RuntimeIdentityFile(path, bind_host="127.0.0.1", bind_port=8050) as identity:
            payload = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(payload["pid"], os.getpid())
            self.assertEqual(payload["workingDirectory"], str(Path.cwd().resolve()))
            self.assertEqual(payload["bindPort"], 8050)
            payload["nonce"] = "replacement"
            path.write_text(json.dumps(payload), encoding="utf-8")

        self.assertTrue(path.exists())
        self.assertNotEqual(identity.nonce, "replacement")

    def test_orphan_cleanup_requires_exact_script_and_working_directory(self) -> None:
        script = Path(self.temp_dir.name) / "orphan_bridge.py"
        script.write_text("import time\ntime.sleep(60)\n", encoding="utf-8")
        process = subprocess.Popen(
            [sys.executable, str(script)],
            cwd=self.temp_dir.name,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            terminated = cleanup_matching_orphans(
                f'"{sys.executable}" "{script}"',
                working_directory=self.temp_dir.name,
                excluded_pids=(),
            )
            # A Windows venv redirector can hand execution to a child Python
            # process, so the terminated script PID need not equal Popen.pid.
            self.assertTrue(terminated)
            process.wait(timeout=5)
            self.assertIsNotNone(process.returncode)
        finally:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)

    def test_media_bridge_rejects_unknown_source(self) -> None:
        response = self.client.post(
            "/api/v1/media/bridge/start",
            json={"source": "jpeg"},
        )

        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.json()["error"]["code"], "edge_media_bridge_source_invalid")

    def test_recording_status_confirms_local_splitmux_mode(self) -> None:
        response = self.client.get("/api/v1/media/recordings/status")

        self.assertEqual(response.status_code, 200)
        data = response.json()["data"]
        self.assertEqual(data["recorderTransport"], "gstreamer_splitmuxsink")
        self.assertFalse(data["hasAudio"])
        self.assertFalse(data["audioRequired"])

    def test_completed_recording_status_uses_final_ffprobe_metadata(self) -> None:
        output = Path(self.config.media_root) / "recordings" / "sample.mp4"
        output.parent.mkdir()
        output.write_bytes(b"mp4")
        state = BridgeRecordingState(
            state="complete",
            room="reachy-test",
            path=str(output),
            media_probe={
                "durationMs": 22825,
                "sizeBytes": 8833282,
                "videoCodec": "h264",
                "videoWidth": 1280,
                "videoHeight": 720,
                "videoFrameRate": 30.0,
                "audioCodec": "aac",
                "hasAudio": True,
            },
        )

        status = state.status()
        self.assertEqual(status["state"], "complete")
        self.assertEqual(status["durationMs"], 22825)
        self.assertEqual(status["sizeBytes"], 8833282)
        self.assertEqual(status["videoCodec"], "h264")
        self.assertEqual(status["videoWidth"], 1280)
        self.assertEqual(status["videoHeight"], 720)
        self.assertEqual(status["videoFrameRate"], 30.0)
        self.assertTrue(status["hasAudio"])
        self.assertEqual(status["audioCodec"], "aac")

    def test_screenshot_copies_latest_decoded_frame_to_media_root(self) -> None:
        Path(self.config.latest_frame_path).touch()
        now = datetime.now(UTC).isoformat()
        with (
            patch.object(
                self.app.state.status_aggregator,
                "snapshot",
                AsyncMock(
                    return_value={
                        "revision": 1,
                        "media": {
                            "video": {"state": "live"},
                            "liveKit": {
                                "edgeParticipantPresent": True,
                                "videoTrackPresent": True,
                            },
                        },
                    }
                ),
            ),
            patch.object(
                self.app.state.media_bridge,
                "status",
                return_value={
                    "running": True,
                    "ready": True,
                    "contentState": "healthy",
                    "latestFrameError": "",
                    "latestFrameWriteAt": now,
                },
            ),
        ):
            response = self.client.post("/api/v1/media/screenshots")

        self.assertEqual(response.status_code, 200)
        data = response.json()["data"]
        self.assertTrue(data["ok"])
        self.assertTrue(data["relativePath"].startswith("captures/"))
        screenshot = Path(self.config.media_root) / data["relativePath"]
        self.assertEqual(screenshot.read_bytes(), b"fake-jpeg")
        self.assertEqual(len(data["sha256"]), 64)
        self.assertLessEqual(data["ageMs"], 2000)
        self.assertLessEqual(data["frameAgeMs"], 2000)
        self.assertLess(data["durationMs"], 1000)

    def test_edge_recorder_waits_for_first_encoded_sample(self) -> None:
        bridge = AsyncMock()
        bridge.send_control.return_value = {
            "state": "recording",
            "operationId": "record-op",
            "path": str(Path(self.config.media_root) / "recordings" / "sample.mp4"),
            "firstSampleAt": "2026-07-15T10:00:00+00:00",
            "startLatencyMs": 87,
            "videoCodec": "h264",
            "audioCodec": "aac",
        }
        recorder = EdgeBridgeRecorder(bridge)

        status = asyncio.run(recorder.start(self.config, room="reachy-test"))

        self.assertEqual(status["state"], "recording")
        self.assertEqual(status["firstSampleAt"], "2026-07-15T10:00:00+00:00")
        self.assertEqual(status["startLatencyMs"], 87)
        self.assertEqual(status["recorderTransport"], "gstreamer_splitmuxsink")
        self.assertEqual(bridge.send_control.await_args.kwargs["timeout"], 1.0)

    def test_screenshot_rejects_stale_frame_when_bridge_is_not_ready(self) -> None:
        response = self.client.post("/api/v1/media/screenshots")

        self.assertEqual(response.status_code, 409)
        self.assertEqual(
            response.json()["error"]["code"],
            "edge_media_video_not_live_for_screenshot",
        )

    def test_screenshot_uses_file_write_time_when_sampled_metric_lags(self) -> None:
        Path(self.config.latest_frame_path).touch()
        result = capture_screenshot(
            self.config,
            bridge_status={
                "ready": True,
                "latestFrameError": "",
                "latestFrameWriteAt": "2020-01-01T00:00:00+00:00",
            },
        )

        self.assertLessEqual(result["ageMs"], 2000)
        self.assertGreater(result["metricAgeMs"], result["ageMs"])

    def test_media_library_lists_and_deletes_edge_files(self) -> None:
        recording = Path(self.config.media_root) / "recordings" / "sample.mp4"
        recording.parent.mkdir()
        recording.write_bytes(b"mp4")

        files = self.client.get("/api/v1/media/library/files").json()["data"]
        self.assertEqual(files["count"], 1)
        item = files["items"][0]
        self.assertEqual(item["relativePath"], "recordings/sample.mp4")

        delete = self.client.delete(f"/api/v1/media/library/files/{item['id']}")
        self.assertEqual(delete.status_code, 200)
        self.assertFalse(recording.exists())

    def test_media_library_hides_runtime_metadata_files(self) -> None:
        root = Path(self.config.media_root)
        latest = root / "latest-frame.jpg"
        metadata = root / "recordings" / "2026-07-12" / "runtime.json"
        recording = metadata.with_name("recording.mp4")
        metadata.parent.mkdir(parents=True)
        latest.write_bytes(b"runtime-frame")
        metadata.write_text("{}", encoding="utf-8")
        recording.write_bytes(b"mp4")

        listing = media_library_files(self.config)

        self.assertEqual(listing["count"], 1)
        self.assertEqual(listing["items"][0]["relativePath"], "recordings/2026-07-12/recording.mp4")

    def test_relative_media_root_uses_one_canonical_path_for_file_actions(self) -> None:
        with TemporaryDirectory(dir=Path.cwd()) as temp_dir:
            root = Path(temp_dir) / "relative-media"
            capture = root / "captures" / "current.jpg"
            capture.parent.mkdir(parents=True)
            capture.write_bytes(b"current-frame")
            config = replace(
                self.config,
                media_root=os.path.relpath(root, Path.cwd()),
            )

            listing = media_library_files(config)
            item = next(
                entry for entry in listing["items"] if entry["name"] == "current.jpg"
            )
            deleted = delete_media_file(config, item["id"])

            self.assertTrue(listing["ok"])
            self.assertEqual(item["relativePath"], "captures/current.jpg")
            self.assertEqual(deleted["relativePath"], "captures/current.jpg")
            self.assertFalse(capture.exists())


if __name__ == "__main__":
    unittest.main()
