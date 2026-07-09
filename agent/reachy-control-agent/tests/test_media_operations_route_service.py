from __future__ import annotations

import base64
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.schemas.media_operations import MediaRecordingStartRequest  # noqa: E402
from reachy_control_agent.services.media_library import MediaLibraryService  # noqa: E402
from reachy_control_agent.services.media_operations_route import MediaOperationsRouteService  # noqa: E402
from reachy_control_agent.services.official_webrtc_worker_client import OfficialWebRtcWorkerError  # noqa: E402


class FakeWorker:
    def __init__(self) -> None:
        self.recording_path: Path | None = None
        self.started = False

    async def capture(self, *, daemon_url: str, wait_seconds: float = 5.0) -> dict[str, object]:
        return {
            "ok": True,
            "mediaType": "image/png",
            "imageBase64": base64.b64encode(b"fake-png").decode("ascii"),
            "width": 1,
            "height": 1,
            "source": "official-local",
            "daemonUrl": daemon_url,
        }

    async def start_recording(self, *, daemon_url: str, path: str) -> dict[str, object]:
        self.recording_path = Path(path)
        self.started = True
        return {
            "ok": True,
            "state": "running",
            "running": True,
            "path": path,
            "durationMs": 0,
            "sizeBytes": 0,
            "audioRequired": False,
        }

    async def stop_recording(self) -> dict[str, object]:
        if self.recording_path is None:
            raise OfficialWebRtcWorkerError("media_recording_not_running", "No media recording is running")
        self.recording_path.write_bytes(b"0" * 8192)
        return {
            "ok": True,
            "state": "idle",
            "running": False,
            "path": str(self.recording_path),
            "durationMs": 1000,
            "sizeBytes": self.recording_path.stat().st_size,
            "videoFrames": 30,
            "audioSamples": 0,
            "hasAudio": False,
            "audioReady": False,
            "audioRequired": False,
            "videoCodec": "h264",
            "audioCodec": "none",
            "mediaType": "video/mp4",
        }

    async def recording_status(self) -> dict[str, object]:
        return {
            "ok": True,
            "supported": True,
            "state": "running" if self.started else "idle",
            "running": self.started,
            "path": str(self.recording_path) if self.recording_path else None,
            "audioRequired": False,
        }

    async def stream_quality(self) -> dict[str, object]:
        return {
            "ok": True,
            "available": True,
            "metricsComplete": True,
            "width": 1280,
            "height": 720,
            "frames": 3,
        }


class MediaOperationsRouteServiceTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        async def active_guard(message: str) -> None:
            self.guard_message = message

        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        self.worker = FakeWorker()
        self.guard_message: str | None = None
        self.active_guard = active_guard
        self.library = MediaLibraryService(default_root=self.temp_dir.name)

    def _service(self) -> MediaOperationsRouteService:
        return MediaOperationsRouteService(
            lambda: self.library,
            self.active_guard,
            lambda: "http://daemon",
            media_worker_provider=lambda: self.worker,  # type: ignore[return-value]
        )

    async def test_capture_uses_official_local_worker_and_saves_media_item(self) -> None:
        body = await self._service().capture()

        self.assertTrue(body["ok"])
        self.assertEqual(body["data"]["source"], "official-local")
        self.assertEqual(body["data"]["item"]["category"], "capture")
        self.assertEqual(self.guard_message, "Media capture is disabled during deep standby")

    async def test_recording_start_allocates_path_and_does_not_require_audio(self) -> None:
        body = await self._service().start_recording(
            MediaRecordingStartRequest(filename="clip.mp4"),
        )

        self.assertTrue(body["ok"])
        self.assertTrue(body["data"]["running"])
        self.assertEqual(body["data"]["audioRequired"], False)
        self.assertTrue(str(body["data"]["path"]).endswith("clip.mp4"))

    async def test_recording_stop_validates_file_and_returns_media_item(self) -> None:
        await self._service().start_recording(MediaRecordingStartRequest(filename="clip.mp4"))

        body = await self._service().stop_recording()

        self.assertTrue(body["ok"])
        self.assertFalse(body["data"]["running"])
        self.assertEqual(body["data"]["item"]["category"], "recording")
        self.assertGreater(body["data"]["sizeBytes"], 4096)

    async def test_recording_status_reads_worker_state(self) -> None:
        body = await self._service().recording_status()

        self.assertTrue(body["ok"])
        self.assertTrue(body["data"]["supported"])
        self.assertFalse(body["data"]["running"])
        self.assertEqual(body["data"]["audioRequired"], False)

    async def test_stream_quality_uses_worker_metrics(self) -> None:
        body = await self._service().stream_quality()

        self.assertTrue(body["ok"])
        self.assertTrue(body["data"]["available"])
        self.assertEqual(body["data"]["width"], 1280)


if __name__ == "__main__":
    unittest.main()
