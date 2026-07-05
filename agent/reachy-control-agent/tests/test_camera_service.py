from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.camera import build_camera_catalog, camera_catalog_from_specs, first_resolution  # noqa: E402


class CameraServiceTests(unittest.IsolatedAsyncioTestCase):
    def test_first_resolution_reads_first_available_resolution(self) -> None:
        specs = {"available_resolutions": [{"width": 1280, "height": 720, "fps": 30}]}

        self.assertEqual(first_resolution(specs), {"width": 1280, "height": 720, "fps": 30})
        self.assertEqual(first_resolution({}), {})

    async def test_build_camera_catalog_adds_daemon_webrtc_source_when_specs_available(self) -> None:
        async def fake_get_json(_client: object, url: str) -> tuple[bool, Any]:
            if url == "http://daemon/api/camera/specs":
                return True, {"available_resolutions": [{"width": 640, "height": 480, "fps": 15}]}
            if url == "http://daemon/api/media/status":
                return True, {"available": True, "released": False}
            if url == "http://daemon/api/media/recordings/status":
                return True, {"ok": True, "running": False, "path": None}
            if url == "http://daemon/api/media/stream-quality":
                return False, {"detail": {"code": "stream_quality_metrics_incomplete"}}
            self.fail(f"unexpected url {url}")

        catalog = await build_camera_catalog(object(), "http://daemon", fake_get_json)  # type: ignore[arg-type]

        self.assertEqual(catalog["activeCameraId"], "daemon-webrtc")
        self.assertEqual(catalog["sources"][0]["kind"], "daemon-webrtc")
        self.assertEqual(catalog["sources"][0]["width"], 640)
        self.assertEqual(catalog["sources"][0]["status"], "ready")
        self.assertEqual(catalog["sources"][0]["detail"], "daemon_media_available")

    def test_camera_catalog_from_specs_is_pure_payload_transform(self) -> None:
        catalog = camera_catalog_from_specs(True, {"available_resolutions": [{"width": 320, "height": 240, "fps": 30}]})

        self.assertEqual(catalog["activeCameraId"], "daemon-webrtc")
        self.assertEqual(catalog["sources"][0]["height"], 240)

    def test_camera_catalog_keeps_live_ready_when_recording_payload_has_no_video_buffers(self) -> None:
        catalog = camera_catalog_from_specs(
            True,
            {"available_resolutions": [{"width": 320, "height": 240, "fps": 30}]},
            media_ok=True,
            media={"available": True, "released": False},
            recording_ok=True,
            recording={"ok": True, "running": False, "path": None},
            quality_ok=False,
            quality={"detail": {"code": "stream_quality_metrics_incomplete"}},
        )

        source = catalog["sources"][0]
        self.assertEqual(source["status"], "ready")
        self.assertTrue(source["ready"])
        self.assertEqual(source["detail"], "daemon_media_available")

    def test_camera_catalog_keeps_live_ready_when_stream_quality_is_incomplete(self) -> None:
        catalog = camera_catalog_from_specs(
            True,
            {"available_resolutions": [{"width": 320, "height": 240, "fps": 30}]},
            media_ok=True,
            media={"available": True, "released": False},
            recording_ok=True,
            recording={"ok": True, "videoBuffers": 0, "audioBuffers": 0},
            quality_ok=True,
            quality={
                "ok": False,
                "width": 320,
                "height": 240,
                "fps": 30,
                "metricsComplete": False,
                "error": {"code": "stream_quality_metrics_incomplete"},
            },
        )

        source = catalog["sources"][0]
        self.assertEqual(source["status"], "ready")
        self.assertTrue(source["ready"])
        self.assertEqual(source["detail"], "daemon_media_available")
        self.assertEqual(source["errors"][0]["code"], "daemon_stream_quality_incomplete")

    async def test_build_camera_catalog_keeps_raw_error_when_specs_unavailable(self) -> None:
        async def fake_get_json(_client: object, _url: str) -> tuple[bool, Any]:
            return False, {"error": "timeout"}

        catalog = await build_camera_catalog(object(), "http://daemon", fake_get_json)  # type: ignore[arg-type]

        self.assertIsNone(catalog["activeCameraId"])
        self.assertEqual(catalog["sources"], [])
        self.assertEqual(catalog["raw"], {"error": "timeout"})


if __name__ == "__main__":
    unittest.main()
