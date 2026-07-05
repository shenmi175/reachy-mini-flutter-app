from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import HTTPException  # noqa: E402

from reachy_control_agent.schemas.media_operations import MediaRecordingStartRequest  # noqa: E402
from reachy_control_agent.services.concurrency import OperationManager, ResourceLockRegistry  # noqa: E402
from reachy_control_agent.services.media_operations_route import MediaOperationsRouteService  # noqa: E402


class FakeClientContext:
    async def __aenter__(self) -> object:
        return object()

    async def __aexit__(self, exc_type: object, exc: object, tb: object) -> None:
        return None


class RootNotReadyMediaLibrary:
    def __init__(self) -> None:
        self.ready_checks = 0

    def require_media_root_ready(self, require_write: bool = True) -> Path:
        self.ready_checks += 1
        raise HTTPException(
            status_code=503,
            detail={
                "code": "media_root_automount_not_ready",
                "message": "Media root is an automount placeholder",
                "rootStatus": {"path": "/mnt/reachy-media"},
            },
        )

    def allocate_recording_path(self, filename: str | None = None, captured_at: str | None = None) -> Path:
        self.require_media_root_ready(require_write=True)
        return Path("/mnt/reachy-media/recordings/never.mp4")


class ReadyMediaLibrary:
    def __init__(self, root: Path | None = None) -> None:
        self.capture_request: Any = None
        self.allocate_recording_calls = 0
        self.root = root or Path("/mnt/reachy-media")

    def require_media_root_ready(self, require_write: bool = True) -> Path:
        return self.root

    def save_capture(self, request: Any) -> dict[str, Any]:
        self.capture_request = request
        return {"ok": True, "item": {"id": "capture-1"}}

    def allocate_recording_path(self, filename: str | None = None, captured_at: str | None = None) -> Path:
        self.allocate_recording_calls += 1
        return self.root / "recordings" / "test.mp4"

    def item_for_recording_path(self, recording_path: str | Path) -> dict[str, Any] | None:
        path = Path(recording_path)
        if not path.exists():
            return None
        return {"id": "recording-1", "path": str(path), "sizeBytes": path.stat().st_size}


class MediaOperationsRouteServiceTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        async def active_guard(message: str) -> None:
            self.guard_message = message

        self.guard_message: str | None = None
        self.active_guard = active_guard
        self.operation_manager = OperationManager()
        self.resource_locks = ResourceLockRegistry()

    def _service(self, media_library: Any) -> MediaOperationsRouteService:
        return MediaOperationsRouteService(
            lambda: media_library,  # type: ignore[arg-type]
            self.active_guard,
            lambda: "http://daemon",
            lambda: self.operation_manager,
            lambda: self.resource_locks,
            client_factory=FakeClientContext,
        )

    async def _wait_for_operation(self, body: dict[str, Any]) -> dict[str, Any]:
        return await self.operation_manager.wait(body["data"]["operationId"], timeout=1.0) or {}

    async def test_capture_returns_root_error_without_calling_daemon(self) -> None:
        media_library = RootNotReadyMediaLibrary()
        service = self._service(media_library)

        with patch("reachy_control_agent.services.media_operations_route.daemon_client.camera_capture") as camera_capture:
            body = await service.capture()

        self.assertFalse(body["ok"])
        self.assertEqual(body["error"]["code"], "media_root_automount_not_ready")
        camera_capture.assert_not_called()
        self.assertEqual(self.guard_message, "Media capture is disabled during deep standby")

    async def test_recording_start_returns_root_error_without_calling_daemon(self) -> None:
        media_library = RootNotReadyMediaLibrary()
        service = self._service(media_library)

        with patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_start") as recording_start:
            body = await service.start_recording(MediaRecordingStartRequest())

        self.assertFalse(body["ok"])
        self.assertEqual(body["error"]["code"], "media_root_automount_not_ready")
        recording_start.assert_not_called()

    async def test_capture_saves_daemon_owned_frame_when_root_ready(self) -> None:
        media_library = ReadyMediaLibrary()
        service = self._service(media_library)

        async def camera_capture(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
            return True, {"ok": True, "imageBase64": "YWJj", "mediaType": "image/jpeg", "width": 1280, "height": 720}

        with patch("reachy_control_agent.services.media_operations_route.daemon_client.camera_capture", camera_capture):
            body = await service.capture()
            status = await self._wait_for_operation(body)

        self.assertTrue(body["ok"])
        self.assertEqual(body["data"]["status"], "queued")
        self.assertEqual(status["status"], "succeeded")
        self.assertEqual(status["result"]["item"]["id"], "capture-1")
        self.assertEqual(status["result"]["capture"]["width"], 1280)
        self.assertEqual(media_library.capture_request.imageBase64, "YWJj")

    async def test_recording_start_allocates_path_and_returns_operation_result(self) -> None:
        media_library = ReadyMediaLibrary()
        service = self._service(media_library)

        async def camera_capture(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
            return True, {"ok": True, "imageBase64": "YWJj", "mediaType": "image/jpeg", "sizeBytes": 3}

        async def recording_start(_client: object, _daemon_url: str, output_path: str) -> tuple[bool, dict[str, Any]]:
            return True, {"ok": True, "running": True, "path": output_path}

        with (
            patch("reachy_control_agent.services.media_operations_route.daemon_client.camera_capture", camera_capture),
            patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_start", recording_start),
        ):
            body = await service.start_recording(MediaRecordingStartRequest(filename="clip.mp4"))
            status = await self._wait_for_operation(body)

        self.assertTrue(body["ok"])
        self.assertEqual(status["status"], "succeeded")
        self.assertTrue(status["result"]["outputPath"].endswith("test.mp4"))
        self.assertEqual(media_library.allocate_recording_calls, 1)

    async def test_recording_start_rejects_missing_video_frame_before_allocating_path(self) -> None:
        media_library = ReadyMediaLibrary()
        service = self._service(media_library)

        async def camera_capture(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
            return False, {"error": {"code": "camera_capture_timeout", "message": "Camera capture timed out"}}

        with (
            patch("reachy_control_agent.services.media_operations_route.daemon_client.camera_capture", camera_capture),
            patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_start") as recording_start,
        ):
            body = await service.start_recording(MediaRecordingStartRequest())
            status = await self._wait_for_operation(body)

        self.assertTrue(body["ok"])
        self.assertEqual(status["status"], "failed")
        self.assertEqual(status["error"]["code"], "media_recording_no_video_frame")
        self.assertEqual(media_library.allocate_recording_calls, 0)
        recording_start.assert_not_called()

    async def test_capture_does_not_block_on_zero_video_buffer_diagnostic(self) -> None:
        media_library = ReadyMediaLibrary()
        service = self._service(media_library)

        async def camera_capture(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
            return True, {"ok": True, "imageBase64": "YWJj", "mediaType": "image/jpeg"}

        with (
            patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_status") as recording_status,
            patch("reachy_control_agent.services.media_operations_route.daemon_client.camera_capture", camera_capture),
        ):
            body = await service.capture()
            status = await self._wait_for_operation(body)

        self.assertTrue(body["ok"])
        self.assertEqual(status["status"], "succeeded")
        recording_status.assert_not_called()

    async def test_recording_start_does_not_block_on_zero_video_buffer_diagnostic(self) -> None:
        media_library = ReadyMediaLibrary()
        service = self._service(media_library)

        async def camera_capture(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
            return True, {"ok": True, "imageBase64": "YWJj", "mediaType": "image/jpeg"}

        async def recording_start(_client: object, _daemon_url: str, output_path: str) -> tuple[bool, dict[str, Any]]:
            return True, {"ok": True, "running": True, "path": output_path}

        with (
            patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_status") as recording_status,
            patch("reachy_control_agent.services.media_operations_route.daemon_client.camera_capture", camera_capture),
            patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_start", recording_start),
        ):
            body = await service.start_recording(MediaRecordingStartRequest())
            status = await self._wait_for_operation(body)

        self.assertTrue(body["ok"])
        self.assertEqual(status["status"], "succeeded")
        recording_status.assert_not_called()

    async def test_stream_quality_failure_is_returned_as_hard_error(self) -> None:
        service = self._service(ReadyMediaLibrary())

        async def stream_quality(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
            return False, {"detail": {"code": "stream_quality_metrics_incomplete", "message": "bitrate unavailable"}}

        with patch("reachy_control_agent.services.media_operations_route.daemon_client.stream_quality", stream_quality):
            body = await service.stream_quality()

        self.assertFalse(body["ok"])
        self.assertEqual(body["error"]["code"], "stream_quality_metrics_incomplete")

    async def test_recording_stop_rejects_empty_daemon_success_and_removes_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            recording = root / "recordings" / "empty.mp4"
            recording.parent.mkdir(parents=True)
            recording.write_bytes(b"")
            media_library = ReadyMediaLibrary(root)
            service = self._service(media_library)

            async def recording_stop(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
                return True, {"ok": True, "running": False, "path": str(recording), "sizeBytes": 0}

            with patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_stop", recording_stop):
                body = await service.stop_recording()
                status = await self._wait_for_operation(body)

            self.assertTrue(body["ok"])
            self.assertEqual(status["status"], "failed")
            self.assertEqual(status["error"]["code"], "media_recording_empty_file")
            self.assertFalse(recording.exists())

    async def test_recording_stop_accepts_valid_mp4_contract(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            recording = root / "recordings" / "valid.mp4"
            recording.parent.mkdir(parents=True)
            recording.write_bytes(b"\x00\x00\x00\x18ftypmp42" + (b"\0" * 8192))
            media_library = ReadyMediaLibrary(root)
            service = self._service(media_library)

            async def recording_stop(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
                return True, {
                    "ok": True,
                    "running": False,
                    "path": str(recording),
                    "sizeBytes": recording.stat().st_size,
                    "mediaType": "video/mp4",
                    "container": "mp4",
                    "videoCodec": "h264",
                    "audioCodec": "aac",
                    "hasAudio": True,
                }

            with patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_stop", recording_stop):
                body = await service.stop_recording()
                status = await self._wait_for_operation(body)

            self.assertTrue(body["ok"])
            self.assertEqual(status["status"], "succeeded")
            self.assertEqual(status["result"]["item"]["id"], "recording-1")

    async def test_recording_stop_rejects_mp4_without_audio_track_contract(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            recording = root / "recordings" / "silent.mp4"
            recording.parent.mkdir(parents=True)
            recording.write_bytes(b"\x00\x00\x00\x18ftypmp42" + (b"\0" * 8192))
            media_library = ReadyMediaLibrary(root)
            service = self._service(media_library)

            async def recording_stop(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
                return True, {
                    "ok": True,
                    "running": False,
                    "path": str(recording),
                    "sizeBytes": recording.stat().st_size,
                    "mediaType": "video/mp4",
                    "container": "mp4",
                    "videoCodec": "h264",
                    "audioCodec": "--",
                    "hasAudio": False,
                }

            with patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_stop", recording_stop):
                body = await service.stop_recording()
                status = await self._wait_for_operation(body)

            self.assertTrue(body["ok"])
            self.assertEqual(status["status"], "failed")
            self.assertEqual(status["error"]["code"], "media_recording_missing_audio")
            self.assertFalse(recording.exists())

    async def test_recording_stop_rejects_minimal_mp4_payload_without_audio_contract(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            recording = root / "recordings" / "valid.mp4"
            recording.parent.mkdir(parents=True)
            recording.write_bytes(b"\x00\x00\x00\x18ftypmp42" + (b"\0" * 8192))
            media_library = ReadyMediaLibrary(root)
            service = self._service(media_library)

            async def recording_stop(_client: object, _daemon_url: str) -> tuple[bool, dict[str, Any]]:
                return True, {
                    "ok": True,
                    "running": False,
                    "path": str(recording),
                    "sizeBytes": recording.stat().st_size,
                    "source": "daemon-media-graph",
                }

            with patch("reachy_control_agent.services.media_operations_route.daemon_client.recording_stop", recording_stop):
                body = await service.stop_recording()
                status = await self._wait_for_operation(body)

            self.assertTrue(body["ok"])
            self.assertEqual(status["status"], "failed")
            self.assertEqual(status["error"]["code"], "media_recording_mediaType_missing")
            self.assertFalse(recording.exists())


if __name__ == "__main__":
    unittest.main()
