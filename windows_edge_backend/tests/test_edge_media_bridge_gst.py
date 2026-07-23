from __future__ import annotations

import asyncio
import importlib.util
import inspect
import tempfile
import threading
import unittest
from pathlib import Path


def _load_bridge_module():
    path = Path(__file__).resolve().parents[2] / "tools" / "edge_media_bridge_gst.py"
    spec = importlib.util.spec_from_file_location("edge_media_bridge_gst_test_target", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load bridge module from {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bridge_module = _load_bridge_module()
bridge_module.Gst.init(None)


class _EnumValue:
    def __init__(self, nick: str) -> None:
        self.value_nick = nick


class _FakeIceAgent:
    def __init__(self, *, accepted: bool = True) -> None:
        self.accepted = accepted
        self.calls: list[tuple[str, str]] = []

    def emit(self, signal: str, address: str) -> bool:
        self.calls.append((signal, address))
        return self.accepted


class _FakeWebRtcBin:
    def __init__(self, *, gathering_state: str = "new", accepted: bool = True) -> None:
        self.gathering_state = _EnumValue(gathering_state)
        self.ice_agent = _FakeIceAgent(accepted=accepted)

    def get_property(self, name: str):
        if name == "ice-gathering-state":
            return self.gathering_state
        if name == "ice-agent":
            return self.ice_agent
        raise KeyError(name)


class EdgeMediaBridgeIceTest(unittest.TestCase):
    def test_route_pinned_adds_only_the_selected_address_once(self) -> None:
        webrtcbin = _FakeWebRtcBin()

        retained_agent = bridge_module._configure_daemon_ice_agent(
            webrtcbin,
            policy="route_pinned",
            local_address="192.168.1.106",
        )

        self.assertEqual(
            webrtcbin.ice_agent.calls,
            [("add-local-ip-address", "192.168.1.106")],
        )
        self.assertIs(retained_agent, webrtcbin.ice_agent)

    def test_all_policy_keeps_gstreamer_auto_discovery(self) -> None:
        webrtcbin = _FakeWebRtcBin()

        retained_agent = bridge_module._configure_daemon_ice_agent(
            webrtcbin,
            policy="all",
            local_address="",
        )

        self.assertEqual(webrtcbin.ice_agent.calls, [])
        self.assertIsNone(retained_agent)

    def test_route_pinned_rejects_configuration_after_gathering_started(self) -> None:
        webrtcbin = _FakeWebRtcBin(gathering_state="gathering")

        with self.assertRaises(bridge_module.DaemonIceConfigurationError) as raised:
            bridge_module._configure_daemon_ice_agent(
                webrtcbin,
                policy="route_pinned",
                local_address="192.168.1.106",
            )

        self.assertEqual(
            raised.exception.code,
            "edge_daemon_ice_configuration_late",
        )
        self.assertEqual(webrtcbin.ice_agent.calls, [])

    def test_route_pinned_rejects_address_declined_by_gstreamer(self) -> None:
        webrtcbin = _FakeWebRtcBin(accepted=False)

        with self.assertRaises(bridge_module.DaemonIceConfigurationError) as raised:
            bridge_module._configure_daemon_ice_agent(
                webrtcbin,
                policy="route_pinned",
                local_address="192.168.1.106",
            )

        self.assertEqual(
            raised.exception.code,
            "edge_daemon_ice_local_address_rejected",
        )

    def test_candidate_parser_exposes_address_and_transport(self) -> None:
        candidate = bridge_module._parse_ice_candidate(
            "candidate:7 1 UDP 2015363839 192.168.1.106 49744 typ host"
        )

        self.assertEqual(candidate["address"], "192.168.1.106")
        self.assertEqual(candidate["protocol"], "udp")
        self.assertEqual(candidate["port"], 49744)
        self.assertEqual(candidate["type"], "host")

    def test_unknown_early_transceiver_matches_official_sendrecv_contract(self) -> None:
        self.assertTrue(bridge_module._is_daemon_audio_transceiver_caps(None))

    def test_video_transceiver_is_never_changed_for_ptt(self) -> None:
        caps = bridge_module.Gst.Caps.from_string(
            "application/x-rtp,media=video,encoding-name=H264,payload=97"
        )
        self.assertFalse(bridge_module._is_daemon_audio_transceiver_caps(caps))

    def test_opus_transceiver_is_recognized_for_ptt(self) -> None:
        caps = bridge_module.Gst.Caps.from_string(
            "application/x-rtp,media=audio,encoding-name=OPUS,payload=100"
        )
        self.assertTrue(bridge_module._is_daemon_audio_transceiver_caps(caps))


class EdgeMediaBridgeNativeAudioTest(unittest.TestCase):
    def test_bridge_stop_control_uses_graceful_glib_shutdown(self) -> None:
        source = inspect.getsource(bridge_module.MediaBridge._handle_control_command)

        self.assertIn('command == "bridge.stop"', source)
        self.assertIn('"state": "stopping"', source)
        self.assertIn("GLib.idle_add(self.stop)", source)

    def test_native_publisher_uses_bounded_i420_appsink(self) -> None:
        source = inspect.getsource(bridge_module.MediaBridge._link_live_branch)

        self.assertIn('"native_video_sink"', source)
        self.assertIn('set_property("max-buffers", 1)', source)
        self.assertIn('set_property("drop", True)', source)
        self.assertIn("_forward_native_video_sample", source)
        self.assertNotIn("whipclientsink", source)

    def test_default_robot_audio_path_is_minimal_drop_only(self) -> None:
        source = inspect.getsource(
            bridge_module.MediaBridge._link_daemon_audio_to_livekit
        )

        self.assertIn('fakesink", "robot_audio_idle_drop"', source)
        self.assertNotIn("audioconvert", source)
        self.assertNotIn("appsink", source)
        self.assertNotIn("AudioSource", source)

    def test_first_video_frame_reuses_native_gateway(self) -> None:
        source = inspect.getsource(
            bridge_module.MediaBridge._start_livekit_after_first_frame
        )

        self.assertIn("_start_livekit_rtc_audio_receiver", source)
        self.assertNotIn("_maybe_start_whip_sink", source)

    def test_native_video_queue_drops_oldest_frame_without_blocking(self) -> None:
        bridge = bridge_module.MediaBridge.__new__(bridge_module.MediaBridge)
        bridge._rtc_video_queue = asyncio.Queue(maxsize=1)
        bridge._publisher_dropped_frames = 0

        bridge._enqueue_native_video_frame(b"old", 1)
        bridge._enqueue_native_video_frame(b"new", 2)

        self.assertEqual(bridge._publisher_dropped_frames, 1)
        self.assertEqual(bridge._rtc_video_queue.get_nowait(), (b"new", 2))

    def test_native_video_track_is_published_as_camera_h264(self) -> None:
        publish_source = inspect.getsource(
            bridge_module.MediaBridge._publish_video_track_async
        )
        options_source = inspect.getsource(
            bridge_module._native_video_publish_options
        )

        self.assertIn("rtc.VideoSource", publish_source)
        self.assertIn("rtc.LocalVideoTrack.create_video_track", publish_source)
        self.assertIn("_native_video_publish_options", publish_source)
        self.assertIn("rtc.TrackSource.SOURCE_CAMERA", options_source)
        self.assertIn("rtc.VideoCodec.H264", options_source)

    def test_native_video_publish_options_match_deployed_protobuf_contract(self) -> None:
        rtc = bridge_module._PRELOADED_LIVEKIT_RTC
        if rtc is None:
            self.skipTest(bridge_module._PRELOADED_LIVEKIT_RTC_ERROR)

        options = bridge_module._native_video_publish_options(
            rtc,
            fps=50.0,
            max_bitrate=4_000_000,
        )

        self.assertEqual(options.source, rtc.TrackSource.SOURCE_CAMERA)
        self.assertEqual(options.video_codec, rtc.VideoCodec.H264)
        self.assertEqual(options.video_encoding.max_framerate, 50.0)
        self.assertEqual(options.video_encoding.max_bitrate, 4_000_000)

    def test_i420_frame_is_captured_by_native_livekit_source(self) -> None:
        bridge = bridge_module.MediaBridge.__new__(bridge_module.MediaBridge)
        bridge.width = 4
        bridge.height = 2
        bridge._rtc_video_queue = asyncio.Queue(maxsize=1)
        bridge._publisher_published_frames = 0
        bridge._publisher_last_published_at = ""
        captured: list[tuple[object, int]] = []

        class FakeFrame:
            def __init__(self, width, height, buffer_type, data):
                self.width = width
                self.height = height
                self.buffer_type = buffer_type
                self.data = data

        class FakeRtc:
            VideoFrame = FakeFrame

            class VideoBufferType:
                I420 = 9

        class FakeSource:
            def capture_frame(self, frame, *, timestamp_us=0):
                captured.append((frame, timestamp_us))

        async def exercise() -> None:
            task = asyncio.create_task(
                bridge._pump_native_video_frames(FakeRtc, FakeSource())
            )
            await bridge._rtc_video_queue.put((bytes(12), 123_456))
            for _ in range(20):
                if captured:
                    break
                await asyncio.sleep(0)
            task.cancel()
            with self.assertRaises(asyncio.CancelledError):
                await task

        asyncio.run(exercise())

        self.assertEqual(len(captured), 1)
        frame, timestamp_us = captured[0]
        self.assertEqual((frame.width, frame.height), (4, 2))
        self.assertEqual(frame.buffer_type, FakeRtc.VideoBufferType.I420)
        self.assertEqual(frame.data, bytes(12))
        self.assertEqual(timestamp_us, 123_456)
        self.assertEqual(bridge._publisher_published_frames, 1)

    def test_idle_metrics_do_not_claim_capture_processing(self) -> None:
        source = inspect.getsource(bridge_module.MediaBridge._emit_metrics)

        self.assertNotIn('"captureProcessingRequested": True', source)
        self.assertGreaterEqual(
            source.count(
                '"captureProcessingRequested": self._voice_diagnostics_active'
            ),
            2,
        )

    def test_native_audio_publishes_ten_millisecond_stereo_frames(self) -> None:
        bridge = bridge_module.MediaBridge.__new__(bridge_module.MediaBridge)
        bridge._robot_audio_frames_published = 0
        bridge._robot_audio_last_published_at = ""
        frames: list[object] = []

        class FakeFrame:
            def __init__(self, **kwargs):
                self.kwargs = kwargs

        class FakeRtc:
            AudioFrame = FakeFrame

        class FakeSource:
            async def capture_frame(self, frame):
                frames.append(frame)

        asyncio.run(
            bridge._capture_robot_audio_frame_async(
                FakeRtc,
                FakeSource(),
                bytes(bridge_module.ROBOT_AUDIO_FRAME_BYTES),
            )
        )

        self.assertEqual(len(frames), 1)
        self.assertEqual(frames[0].kwargs["sample_rate"], 48_000)
        self.assertEqual(frames[0].kwargs["num_channels"], 2)
        self.assertEqual(frames[0].kwargs["samples_per_channel"], 480)
        self.assertEqual(len(frames[0].kwargs["data"]), 1_920)
        self.assertEqual(bridge._robot_audio_frames_published, 1)

    def test_native_audio_reframes_partial_gstreamer_buffers_without_dropping(self) -> None:
        bridge = bridge_module.MediaBridge.__new__(bridge_module.MediaBridge)
        bridge._robot_audio_frame_buffer = bytearray()
        bridge._robot_audio_frame_lock = threading.Lock()

        first = bridge._assemble_robot_audio_frames(bytes(684), discont=True)
        second = bridge._assemble_robot_audio_frames(bytes(1_236), discont=False)

        self.assertEqual(first, [])
        self.assertEqual(len(second), 1)
        self.assertEqual(len(second[0]), bridge_module.ROBOT_AUDIO_FRAME_BYTES)
        self.assertEqual(bridge._robot_audio_frame_buffer, bytearray())

    def test_operator_audio_uses_livkit_stream_clock_without_second_pacer(self) -> None:
        consume_source = inspect.getsource(
            bridge_module.MediaBridge._consume_livekit_rtc_track
        )
        class_source = (
            Path(__file__).resolve().parents[2] / "tools" / "edge_media_bridge_gst.py"
        ).read_text(encoding="utf-8")

        self.assertIn("self._push_operator_pcm(pcm)", consume_source)
        self.assertIn('np.frombuffer(frame.data, dtype="<i2")', consume_source)
        self.assertNotIn("_rtc_audio_queue", consume_source)
        self.assertNotIn("_pace_livekit_rtc_audio", class_source)

    def test_operator_audio_flush_is_serialized_with_appsrc_push(self) -> None:
        push_source = inspect.getsource(bridge_module.MediaBridge._push_operator_pcm)
        flush_source = inspect.getsource(bridge_module.MediaBridge._flush_operator_audio)

        self.assertIn("with self._operator_audio_push_lock", push_source)
        self.assertIn("with self._operator_audio_push_lock", flush_source)

    def test_same_livekit_track_cannot_start_two_audio_consumers(self) -> None:
        receiver_source = inspect.getsource(
            bridge_module.MediaBridge._run_livekit_rtc_audio
        )

        self.assertIn("if sid in self._rtc_audio_consumer_sids", receiver_source)
        self.assertIn("duplicate_subscription_ignored", receiver_source)
        self.assertIn("self._rtc_audio_consumer_sids.add(sid)", receiver_source)

    def test_ptt_evidence_counts_every_forward_stage(self) -> None:
        emit_source = inspect.getsource(bridge_module.MediaBridge._emit_voice_control)
        push_source = inspect.getsource(bridge_module.MediaBridge._push_operator_pcm)

        self.assertIn('"rtcFramesReceived"', emit_source)
        self.assertIn('"pushAttempts"', emit_source)
        self.assertIn('"rtpPackets"', emit_source)
        self.assertIn("self._ptt_push_attempts += 1", push_source)

    def test_operator_feedback_guard_breaks_delayed_speaker_recapture(self) -> None:
        import numpy as np

        guard = bridge_module.OperatorFeedbackGuard()
        rng = np.random.default_rng(43)
        delay_frames = 30
        sent: list[np.ndarray] = []
        suppressed = 0
        desired_tail: list[np.ndarray] = []
        output_tail: list[np.ndarray] = []
        for _index in range(220):
            desired = (rng.standard_normal(160) * 1800).astype(np.int16)
            microphone = desired.astype(np.int32)
            if len(sent) >= delay_frames:
                microphone += (sent[-delay_frames].astype(np.int32) * 0.8).astype(
                    np.int32
                )
            microphone = np.clip(microphone, -32768, 32767).astype(np.int16)
            stereo = np.repeat(microphone[:, None], 2, axis=1).reshape(-1)
            output, report = guard.process(stereo)
            output_mono = output.reshape(-1, 2).mean(axis=1).astype(np.int16)
            sent.append(output_mono)
            desired_tail.append(desired)
            output_tail.append(output_mono)
            suppressed = int(report["suppressedFrames"])

        self.assertGreater(suppressed, 0, report)
        self.assertEqual(report["mutedFrames"], 0)
        self.assertEqual(report["mode"], "projection_cancellation")
        self.assertGreaterEqual(float(report["maxCorrelation"]), 0.35)
        self.assertAlmostEqual(float(report["estimatedDelayMs"]), 300.0, delta=20.0)
        desired_signal = np.concatenate(desired_tail[-80:]).astype(np.float32)
        output_signal = np.concatenate(output_tail[-80:]).astype(np.float32)
        preservation = float(
            np.dot(desired_signal, output_signal)
            / (np.linalg.norm(desired_signal) * np.linalg.norm(output_signal))
        )
        self.assertGreater(preservation, 0.8, report)

    def test_operator_feedback_guard_does_not_mute_uncorrelated_speech(self) -> None:
        import numpy as np

        guard = bridge_module.OperatorFeedbackGuard()
        rng = np.random.default_rng(47)
        report: dict[str, object] = {}
        for _index in range(220):
            microphone = (rng.standard_normal(160) * 1800).astype(np.int16)
            stereo = np.repeat(microphone[:, None], 2, axis=1).reshape(-1)
            _output, report = guard.process(stereo)

        self.assertEqual(report["suppressedFrames"], 0)

    def test_ptt_drain_requires_explicit_release_without_timer(self) -> None:
        stop_source = inspect.getsource(bridge_module.MediaBridge._stop_ptt)
        release_source = inspect.getsource(bridge_module.MediaBridge._release_ptt)

        self.assertNotIn("timeout_add", stop_source)
        self.assertIn("self._robot_audio_suppressed = True", stop_source)
        self.assertIn("self._robot_audio_suppressed = False", release_source)
        self.assertIn("self._finish_ptt_audio_evidence()", stop_source)

    def test_real_ptt_evidence_uses_livekit_reference_and_post_xmos_audio(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            bridge = bridge_module.MediaBridge.__new__(bridge_module.MediaBridge)
            bridge._ptt_operator_reference = [0.05] * 16_000
            bridge._ptt_robot_observed = [0.01] * 16_000
            bridge._ptt_operation_id = "ptt-1"
            bridge._ptt_generation = 3
            bridge._voice_phase = "draining"
            bridge._diagnostic_evidence_path = temp
            bridge._voice_diagnostics_active = True
            bridge._capture_audio_evidence = True
            bridge._operator_feedback_guard_report = {}

            bridge._finish_ptt_audio_evidence()

            self.assertEqual(bridge._ptt_echo_report["kind"], "real_ptt_post_xmos")
            self.assertEqual(bridge._ptt_echo_report["referenceSamples"], 16_000)
            self.assertTrue((Path(temp) / "operator_ptt_reference.wav").exists())
            self.assertTrue((Path(temp) / "robot_post_aec_during_ptt.wav").exists())
            self.assertFalse(bridge._capture_audio_evidence)

    def test_echo_evidence_wav_is_written_only_when_one_shot_is_armed(self) -> None:
        def finish(capture: bool, directory: Path) -> None:
            bridge = bridge_module.MediaBridge.__new__(bridge_module.MediaBridge)
            bridge._echo_probe_operation_id = "probe-1"
            bridge._echo_probe_active = True
            bridge._echo_probe_reference = [0.05] * 16_000
            bridge._echo_probe_observed = [0.01] * 16_000
            bridge._diagnostic_session_id = "session-1"
            bridge._diagnostic_evidence_path = str(directory)
            bridge._capture_audio_evidence = capture
            bridge._desktop_listen_desired = False
            bridge._voice_phase = "echo_probe"
            bridge._flush_operator_audio = lambda: None
            bridge._release_audio_demand = lambda _reason: None
            bridge._set_robot_audio_track_muted = lambda _muted: None
            emitted: list[tuple[str, dict[str, object]]] = []
            bridge._emit_event = (
                lambda event, payload, **_kwargs: emitted.append((event, payload))
            )

            bridge._finish_echo_probe()

            self.assertEqual(emitted[-1][0], "bridge.echo")
            self.assertEqual(emitted[-1][1]["state"], "complete")
            self.assertEqual(emitted[-1][1]["resultEvent"], "echo_probe_complete")
            self.assertNotIn("event", emitted[-1][1])

        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            metrics_only = root / "metrics-only"
            finish(False, metrics_only)
            self.assertTrue((metrics_only / "events.jsonl").exists())
            self.assertFalse((metrics_only / "operator_reference.wav").exists())
            armed = root / "armed"
            finish(True, armed)
            self.assertTrue((armed / "operator_reference.wav").exists())
            self.assertTrue((armed / "robot_post_aec.wav").exists())

    def test_echo_probe_acquires_post_xmos_audio_without_desktop_listening(self) -> None:
        source = inspect.getsource(bridge_module.MediaBridge._start_echo_probe)
        demand_source = inspect.getsource(bridge_module.MediaBridge._sync_audio_demands)

        self.assertIn('self._acquire_audio_demand("echo_probe")', source)
        self.assertIn(
            '{"desktop_listen", "voice_diagnostics", "echo_probe"}',
            demand_source,
        )

    def test_voice_diagnostics_keeps_post_xmos_analysis_tap_alive(self) -> None:
        start_source = inspect.getsource(
            bridge_module.MediaBridge._start_voice_diagnostics
        )
        stop_source = inspect.getsource(
            bridge_module.MediaBridge._stop_voice_diagnostics
        )

        self.assertIn('self._acquire_audio_demand("voice_diagnostics")', start_source)
        self.assertIn('self._release_audio_demand("voice_diagnostics")', stop_source)


if __name__ == "__main__":
    unittest.main()
