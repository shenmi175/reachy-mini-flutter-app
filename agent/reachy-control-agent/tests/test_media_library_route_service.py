from __future__ import annotations

import time
import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.schemas.media_library import MediaCaptureRequest, MediaLibraryConfigRequest  # noqa: E402
from reachy_control_agent.services.media_library_route import MediaLibraryRouteService  # noqa: E402


class FakeMediaLibraryService:
    def __init__(self) -> None:
        self.updated_config: Any = None
        self.list_request: tuple[str | None, int] | None = None
        self.capture_request: Any = None

    def get_config(self) -> dict[str, Any]:
        return {"mediaRoot": "/media", "nasRoot": "/nas"}

    def update_config(self, request: Any) -> dict[str, Any]:
        self.updated_config = request
        return {"mediaRoot": request.mediaRoot, "nasRoot": request.nasRoot}

    def status(self) -> dict[str, Any]:
        return {"ok": True, "mode": "direct-nas"}

    def list_files(self, category: str | None = None, limit: int = 500) -> dict[str, Any]:
        self.list_request = (category, limit)
        return {"ok": True, "category": category, "limit": limit, "items": [{"id": "capture-1"}]}

    def save_capture(self, request: Any) -> dict[str, Any]:
        self.capture_request = request
        return {"ok": True, "item": {"id": "capture-1"}}

    def thumbnail_response(self, file_id: str) -> dict[str, Any]:
        return {"thumbnail": file_id}

    def download_response(self, file_id: str) -> dict[str, Any]:
        return {"download": file_id}

    def archive_file(self, file_id: str) -> dict[str, Any]:
        return {"ok": True, "archived": True, "fileId": file_id}

    def delete_file(self, file_id: str) -> dict[str, Any]:
        return {"ok": True, "deleted": True, "fileId": file_id}


class SlowMediaLibraryService(FakeMediaLibraryService):
    def status(self) -> dict[str, Any]:
        time.sleep(0.05)
        return super().status()

    def list_files(self, category: str | None = None, limit: int = 500) -> dict[str, Any]:
        time.sleep(0.05)
        return super().list_files(category=category, limit=limit)


class ThumbnailFailingMediaLibraryService(FakeMediaLibraryService):
    def thumbnail_response(self, file_id: str) -> dict[str, Any]:
        raise RuntimeError(f"thumbnail failed: {file_id}")


class MediaLibraryRouteServiceTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        self.media_library = FakeMediaLibraryService()
        self.guard_messages: list[str] = []

        async def reject_deep_standby(message: str) -> None:
            self.guard_messages.append(message)

        self.service = MediaLibraryRouteService(lambda: self.media_library, reject_deep_standby)  # type: ignore[arg-type]

    async def test_config_status_and_list_return_media_envelopes(self) -> None:
        config = self.service.config()
        status = await self.service.status()
        files = await self.service.list_files(category="capture", limit=3)

        self.assertTrue(config["ok"])
        self.assertEqual(config["meta"]["module"], "media")
        self.assertEqual(config["data"]["mediaRoot"], "/media")
        self.assertEqual(status["data"]["mode"], "direct-nas")
        self.assertEqual(files["data"]["category"], "capture")
        self.assertEqual(self.media_library.list_request, ("capture", 3))

    async def test_status_and_list_return_timeout_envelopes(self) -> None:
        media_library = SlowMediaLibraryService()

        async def reject_deep_standby(message: str) -> None:
            self.guard_messages.append(message)

        service = MediaLibraryRouteService(
            lambda: media_library,
            reject_deep_standby,
            route_timeout_seconds=0.001,
        )

        status = await service.status()
        files = await service.list_files()

        self.assertFalse(status["ok"])
        self.assertEqual(status["error"]["code"], "media_library_status_timeout")
        self.assertFalse(files["ok"])
        self.assertEqual(files["error"]["code"], "media_library_files_timeout")

    def test_update_config_returns_envelope(self) -> None:
        body = self.service.update_config(MediaLibraryConfigRequest(mediaRoot="/media2", nasRoot="/nas2"))

        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "media")
        self.assertEqual(body["data"]["mediaRoot"], "/media2")
        self.assertEqual(self.media_library.updated_config.mediaRoot, "/media2")

    async def test_save_capture_checks_deep_standby_and_returns_envelope(self) -> None:
        body = await self.service.save_capture(MediaCaptureRequest(imageBase64="abc"))

        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "media")
        self.assertEqual(body["data"]["item"]["id"], "capture-1")
        self.assertEqual(self.guard_messages, ["Media capture is disabled during deep standby"])
        self.assertIsNotNone(self.media_library.capture_request)

    def test_file_resources_keep_raw_responses(self) -> None:
        self.assertEqual(self.service.thumbnail_response("item-1"), {"thumbnail": "item-1"})
        self.assertEqual(self.service.download_response("item-2"), {"download": "item-2"})

    async def test_summary_prefetches_thumbnails_without_blocking_status_and_files_shape(self) -> None:
        body = await self.service.summary(limit=1)

        self.assertTrue(body["ok"])
        self.assertTrue(body["data"]["ok"])
        self.assertEqual(body["data"]["files"]["items"][0]["id"], "capture-1")
        self.assertEqual(body["data"]["thumbnailPrefetch"]["completed"], 1)

    async def test_summary_keeps_prefetch_errors_out_of_aggregate_failure(self) -> None:
        async def reject_deep_standby(_message: str) -> None:
            return None

        service = MediaLibraryRouteService(lambda: ThumbnailFailingMediaLibraryService(), reject_deep_standby)  # type: ignore[arg-type]

        body = await service.summary(limit=1)

        self.assertTrue(body["ok"])
        self.assertTrue(body["data"]["ok"])
        self.assertEqual(body["data"]["thumbnailPrefetch"]["completed"], 0)
        self.assertEqual(body["data"]["thumbnailPrefetch"]["errors"][0]["id"], "capture-1")

    async def test_file_control_returns_envelopes(self) -> None:
        archive = await self.service.archive_file("item-1")
        delete = await self.service.delete_file("item-2")

        self.assertTrue(archive["ok"])
        self.assertEqual(archive["data"]["fileId"], "item-1")
        self.assertTrue(delete["ok"])
        self.assertEqual(delete["data"]["fileId"], "item-2")


if __name__ == "__main__":
    unittest.main()
