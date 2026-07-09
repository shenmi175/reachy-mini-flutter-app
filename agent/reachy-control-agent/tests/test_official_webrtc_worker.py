import asyncio
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.workers import official_webrtc_media_worker as worker_module  # noqa: E402
from reachy_control_agent.services.official_webrtc_worker_client import (  # noqa: E402
    OfficialWebRtcMediaWorkerClient,
    OfficialWebRtcWorkerError,
    WORKER_GST_PLUGIN_PATHS,
    WORKER_LD_LIBRARY_PATHS,
    WORKER_STDIO_LIMIT,
    worker_subprocess_environment,
)
from reachy_control_agent.workers.official_webrtc_media_worker import (  # noqa: E402
    BluetoothAudioBridgeWorker,
    OfficialWebRtcMediaWorker,
    WorkerError,
    read_cached_preview_frame,
)


class OfficialWebRtcWorkerClientTests(unittest.TestCase):
    def test_worker_subprocess_environment_prepends_daemon_gstreamer_paths(self) -> None:
        env = worker_subprocess_environment(
            {
                "GST_PLUGIN_PATH": os.pathsep.join((WORKER_GST_PLUGIN_PATHS[0], "/custom/gst")),
                "LD_LIBRARY_PATH": "/custom/lib",
                "OTHER": "kept",
            }
        )

        gst_parts = env["GST_PLUGIN_PATH"].split(os.pathsep)
        ld_parts = env["LD_LIBRARY_PATH"].split(os.pathsep)
        self.assertEqual(gst_parts[: len(WORKER_GST_PLUGIN_PATHS)], list(WORKER_GST_PLUGIN_PATHS))
        self.assertEqual(gst_parts.count(WORKER_GST_PLUGIN_PATHS[0]), 1)
        self.assertIn("/custom/gst", gst_parts)
        self.assertEqual(ld_parts[: len(WORKER_LD_LIBRARY_PATHS)], list(WORKER_LD_LIBRARY_PATHS))
        self.assertIn("/custom/lib", ld_parts)
        self.assertEqual(env["OTHER"], "kept")

    def test_worker_stdio_limit_allows_large_capture_payloads(self) -> None:
        self.assertGreaterEqual(WORKER_STDIO_LIMIT, 32 * 1024 * 1024)


class FakeStdin:
    def write(self, data: bytes) -> None:
        self.data = data

    async def drain(self) -> None:
        return None


class FakeStdout:
    async def readline(self) -> bytes:
        return b'{"id":"stale","ok":true,"data":{"ok":true}}\n'


class FakeProcess:
    def __init__(self) -> None:
        self.stdin = FakeStdin()
        self.stdout = FakeStdout()
        self.returncode = None


class MismatchClient(OfficialWebRtcMediaWorkerClient):
    def __init__(self) -> None:
        super().__init__()
        self.fake_process = FakeProcess()
        self.reset_called = False

    async def _ensure_process(self) -> FakeProcess:
        return self.fake_process

    async def _reset_process(self) -> None:
        self.reset_called = True


class OfficialWebRtcWorkerClientAsyncTests(unittest.IsolatedAsyncioTestCase):
    async def test_response_mismatch_resets_worker_process(self) -> None:
        client = MismatchClient()

        with self.assertRaises(OfficialWebRtcWorkerError) as raised:
            await client.request({"command": "diagnostics"})

        self.assertEqual(raised.exception.code, "media_webrtc_worker_response_mismatch")
        self.assertTrue(client.reset_called)

    async def test_worker_idle_response_resets_child_process(self) -> None:
        class IdleStdin:
            def __init__(self) -> None:
                self.request_id = ""

            def write(self, data: bytes) -> None:
                self.request_id = __import__("json").loads(data.decode("utf-8"))["id"]

            async def drain(self) -> None:
                return None

        class IdleStdout:
            def __init__(self, stdin: IdleStdin) -> None:
                self.stdin = stdin

            async def readline(self) -> bytes:
                return (
                    f'{{"id":"{self.stdin.request_id}","ok":true,'
                    '"data":{"ok":true,"workerIdle":true}}\n'
                ).encode("utf-8")

        class IdleProcess:
            def __init__(self) -> None:
                self.stdin = IdleStdin()
                self.stdout = IdleStdout(self.stdin)
                self.returncode = None

        class IdleClient(OfficialWebRtcMediaWorkerClient):
            def __init__(self) -> None:
                super().__init__()
                self.fake_process = IdleProcess()
                self.reset_called = False

            async def _ensure_process(self) -> IdleProcess:
                return self.fake_process

            async def _reset_process(self) -> None:
                self.reset_called = True

        client = IdleClient()

        payload = await client.request({"command": "stop_camera_runtime"})

        self.assertTrue(payload["workerIdle"])
        self.assertTrue(client.reset_called)

    async def test_idle_diagnostics_probe_is_cached_across_status_calls(self) -> None:
        class CountingDiagnosticsClient(OfficialWebRtcMediaWorkerClient):
            def __init__(self) -> None:
                super().__init__(diagnostics_cache_ttl=30.0)
                self.probe_count = 0

            async def _diagnostics_probe(self) -> dict:
                self.probe_count += 1
                return {
                    "ok": True,
                    "webRtcReady": True,
                    "recordingReady": True,
                    "bluetoothReady": True,
                }

        client = CountingDiagnosticsClient()

        await client.stream_quality()
        await client.recording_status()
        await client.bluetooth_audio_status()

        self.assertEqual(client.probe_count, 1)

    async def test_worker_error_detail_includes_stderr_tail(self) -> None:
        class ErrorStdin:
            def __init__(self) -> None:
                self.request_id = ""

            def write(self, data: bytes) -> None:
                self.request_id = __import__("json").loads(data.decode("utf-8"))["id"]

            async def drain(self) -> None:
                return None

        class ErrorStdout:
            def __init__(self, stdin: ErrorStdin) -> None:
                self.stdin = stdin

            async def readline(self) -> bytes:
                return (
                    f'{{"id":"{self.stdin.request_id}","ok":false,'
                    '"error":{"code":"worker_failed","message":"failed"}}\n'
                ).encode("utf-8")

        class ErrorProcess:
            def __init__(self) -> None:
                self.stdin = ErrorStdin()
                self.stdout = ErrorStdout(self.stdin)
                self.returncode = None

        class ErrorClient(OfficialWebRtcMediaWorkerClient):
            def __init__(self) -> None:
                super().__init__()
                self.fake_process = ErrorProcess()
                self._stderr_tail.append("Audio send chain not ready")

            async def _ensure_process(self) -> ErrorProcess:
                return self.fake_process

        client = ErrorClient()

        with self.assertRaises(OfficialWebRtcWorkerError) as raised:
            await client.request({"command": "start_bluetooth_audio"})

        self.assertEqual(raised.exception.code, "worker_failed")
        self.assertIn("Audio send chain not ready", raised.exception.detail["stderrTail"])

    async def test_cancelled_request_resets_worker_process(self) -> None:
        class HangingStdout:
            async def readline(self) -> bytes:
                await asyncio.sleep(60)
                return b""

        class HangingProcess:
            def __init__(self) -> None:
                self.stdin = FakeStdin()
                self.stdout = HangingStdout()
                self.returncode = None

        class CancellableClient(OfficialWebRtcMediaWorkerClient):
            def __init__(self) -> None:
                super().__init__()
                self.fake_process = HangingProcess()
                self.reset_called = False

            async def _ensure_process(self) -> HangingProcess:
                return self.fake_process

            async def _reset_process(self) -> None:
                self.reset_called = True

        client = CancellableClient()
        task = asyncio.create_task(client.request({"command": "latest_frame"}, timeout=30.0))
        await asyncio.sleep(0)
        task.cancel()

        with self.assertRaises(asyncio.CancelledError):
            await task

        self.assertTrue(client.reset_called)


class FakeDiagnosticsWorker(OfficialWebRtcMediaWorker):
    def __init__(self, diagnostics: dict) -> None:
        super().__init__()
        self._diagnostics = diagnostics

    def diagnostics(self) -> dict:
        return self._diagnostics


class OfficialWebRtcWorkerDependencyTests(unittest.TestCase):
    def test_capture_dependency_ignores_webrtcsrc_when_local_camera_is_ready(self) -> None:
        worker = FakeDiagnosticsWorker(
            {
                "cameraMissing": [],
                "missing": ["webrtcsrc"],
                "bluetoothMissing": [],
                "h264Encoder": "x264enc",
            }
        )

        worker._require_dependencies("capture")

    def test_capture_dependency_failure_reports_missing_local_ipc_source(self) -> None:
        worker = FakeDiagnosticsWorker(
            {
                "cameraMissing": ["unixfdsrc"],
                "missing": [],
                "bluetoothMissing": [],
                "h264Encoder": "x264enc",
            }
        )

        with self.assertRaises(WorkerError) as raised:
            worker._require_dependencies("capture")

        self.assertEqual(raised.exception.code, "media_local_camera_dependency_missing")
        self.assertIn("unixfdsrc", raised.exception.message)
        self.assertEqual(raised.exception.detail["cameraMissing"], ["unixfdsrc"])

    def test_latest_frame_requires_active_camera_runtime(self) -> None:
        worker = FakeDiagnosticsWorker(
            {
                "cameraMissing": [],
                "missing": [],
                "bluetoothMissing": [],
                "h264Encoder": "x264enc",
            }
        )

        with self.assertRaises(WorkerError) as raised:
            worker.handle({"command": "latest_frame", "daemonUrl": "http://127.0.0.1:8000"})

        self.assertEqual(raised.exception.code, "media_camera_runtime_not_active")

    def test_idle_stream_quality_reports_agent_local_camera_idle(self) -> None:
        worker = FakeDiagnosticsWorker(
            {
                "cameraMissing": [],
                "missing": [],
                "bluetoothMissing": [],
                "h264Encoder": "x264enc",
            }
        )

        status = worker.handle({"command": "stream_quality"})

        self.assertEqual(status["source"], "official-local")
        self.assertEqual(status["staleReason"], "media_session_idle")
        self.assertTrue(status["workerIdle"])
        self.assertIn("local camera", status["detail"])

    def test_bluetooth_idle_status_does_not_reset_active_camera_runtime(self) -> None:
        worker = FakeDiagnosticsWorker(
            {
                "cameraMissing": [],
                "missing": [],
                "bluetoothMissing": [],
                "h264Encoder": "x264enc",
            }
        )
        worker._camera_runtime_active = True

        status = worker.handle({"command": "bluetooth_audio_status"})

        self.assertFalse(status["workerIdle"])
        self.assertFalse(status["running"])

    def test_stop_camera_runtime_reports_global_worker_idle(self) -> None:
        worker = FakeDiagnosticsWorker(
            {
                "cameraMissing": [],
                "missing": [],
                "bluetoothMissing": [],
                "h264Encoder": "x264enc",
            }
        )

        status = worker.handle({"command": "stop_camera_runtime"})

        self.assertTrue(status["workerIdle"])
        self.assertEqual(status["staleReason"], "media_session_idle")

    def test_cached_preview_frame_is_served_only_for_low_latency_preview_size(self) -> None:
        old_frame_path = worker_module.PREVIEW_FRAME_PATH
        old_meta_path = worker_module.PREVIEW_META_PATH
        with tempfile.TemporaryDirectory() as tmp:
            worker_module.PREVIEW_FRAME_PATH = Path(tmp) / "preview.jpg"
            worker_module.PREVIEW_META_PATH = Path(tmp) / "preview.json"
            worker_module.PREVIEW_FRAME_PATH.write_bytes(b"jpg-bytes")
            worker_module.PREVIEW_META_PATH.write_text(
                json.dumps(
                    {
                        "ok": True,
                        "mediaType": "image/jpeg",
                        "width": 320,
                        "height": 180,
                        "capturedAt": time.time(),
                        "frameCount": 42,
                    }
                ),
                encoding="utf-8",
            )

            cached = read_cached_preview_frame(max_width=320, max_height=180)
            full_size = read_cached_preview_frame(max_width=960, max_height=540)

        worker_module.PREVIEW_FRAME_PATH = old_frame_path
        worker_module.PREVIEW_META_PATH = old_meta_path

        self.assertIsNotNone(cached)
        data, meta = cached or (b"", {})
        self.assertEqual(data, b"jpg-bytes")
        self.assertEqual(meta["frameCount"], 42)
        self.assertIn("lastFrameAgeMs", meta)
        self.assertIsNone(full_size)

    def test_recording_dependency_failure_reports_missing_h264_encoder(self) -> None:
        worker = FakeDiagnosticsWorker(
            {
                "cameraMissing": [],
                "missing": [],
                "bluetoothMissing": [],
                "h264Encoder": None,
            }
        )

        with self.assertRaises(WorkerError) as raised:
            worker._require_dependencies("recording")

        self.assertEqual(raised.exception.code, "media_webrtc_dependency_missing")
        self.assertIn("H.264 encoder", raised.exception.message)

    def test_bluetooth_dependency_failure_reports_missing_pipeline_element(self) -> None:
        worker = FakeDiagnosticsWorker(
            {
                "cameraMissing": [],
                "missing": [],
                "bluetoothMissing": ["alsasrc"],
                "h264Encoder": "x264enc",
            }
        )

        with self.assertRaises(WorkerError) as raised:
            worker._require_dependencies("bluetooth")

        self.assertEqual(raised.exception.code, "media_webrtc_dependency_missing")
        self.assertIn("alsasrc", raised.exception.message)

    def test_bluetooth_bridge_fails_when_webrtc_send_chain_is_not_ready(self) -> None:
        class NoSendChainSession:
            media = object()

            def wait_audio_send_chain_ready(self, timeout_seconds: float) -> bool:
                return False

            def audio_send_chain_ready(self) -> bool:
                return False

            def status(self) -> dict:
                return {"audioSendChainReady": False, "frameFresh": True}

        bridge = BluetoothAudioBridgeWorker(
            session=NoSendChainSession(),  # type: ignore[arg-type]
            address="11:22:33:44:55:66",
        )

        with self.assertRaises(WorkerError) as raised:
            bridge.start()

        self.assertEqual(raised.exception.code, "bluetooth_audio_webrtc_send_chain_not_ready")
        self.assertEqual(bridge.push_count, 0)
        self.assertFalse(bridge.status()["audioSendChainReady"])


if __name__ == "__main__":
    unittest.main()
