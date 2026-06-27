from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.schemas.media_library import (  # noqa: E402
    MediaCaptureRequest,
    MediaLibraryArchiveEnvelope,
    MediaLibraryCaptureEnvelope,
    MediaLibraryConfigEnvelope,
    MediaLibraryConfigRequest,
    MediaLibraryDeleteEnvelope,
    MediaLibraryFilesEnvelope,
    MediaLibraryStatusEnvelope,
    media_library_archive_payload,
    media_library_capture_payload,
    media_library_config_payload,
    media_library_delete_payload,
    media_library_files_payload,
    media_library_status_payload,
)


class MediaLibrarySchemasTests(unittest.TestCase):
    def test_config_request_and_payload_live_in_schema_owner(self) -> None:
        request = MediaLibraryConfigRequest(mediaRoot="/media", nasRoot="/nas")
        payload = media_library_config_payload(
            {
                "mediaRoot": request.mediaRoot,
                "nasRoot": request.nasRoot,
                "mode": "direct-nas",
                "categories": {"capture": "captures"},
                "customConfig": "kept",
            }
        )

        self.assertEqual(payload["mediaRoot"], "/media")
        self.assertEqual(payload["nasRoot"], "/nas")
        self.assertEqual(payload["categories"]["capture"], "captures")
        self.assertEqual(payload["customConfig"], "kept")

    def test_status_payload_keeps_root_state(self) -> None:
        payload = media_library_status_payload(
            {
                "ok": True,
                "mode": "direct-nas",
                "mediaRoot": {"path": "/media", "ready": True},
                "nasRoot": {"path": "/nas", "ready": True},
            }
        )

        self.assertTrue(payload["ok"])
        self.assertEqual(payload["mediaRoot"]["path"], "/media")
        self.assertTrue(payload["nasRoot"]["ready"])

    def test_files_payload_keeps_items_and_urls(self) -> None:
        payload = media_library_files_payload(
            {
                "ok": True,
                "items": [
                    {
                        "id": "capture-1",
                        "thumbnailUrl": "/api/v2/media/library/files/capture-1/thumbnail",
                        "downloadUrl": "/api/v2/media/library/files/capture-1/download",
                        "source": "test",
                    }
                ],
            }
        )

        self.assertTrue(payload["ok"])
        self.assertEqual(payload["items"][0]["id"], "capture-1")
        self.assertEqual(payload["items"][0]["source"], "test")
        self.assertTrue(payload["items"][0]["thumbnailUrl"].endswith("/thumbnail"))

    def test_capture_archive_and_delete_payloads_use_file_shapes(self) -> None:
        capture_request = MediaCaptureRequest(imageBase64="abc", filename="frame.png")
        capture = media_library_capture_payload({"ok": True, "item": {"id": "capture-1", "name": capture_request.filename}})
        archive = media_library_archive_payload({"ok": True, "archived": True, "fileId": "capture-1", "item": {"id": "capture-1"}})
        delete = media_library_delete_payload({"ok": True, "deleted": True, "id": "capture-1", "relativePath": "captures/frame.png"})

        self.assertEqual(capture["item"]["name"], "frame.png")
        self.assertTrue(archive["archived"])
        self.assertEqual(archive["item"]["id"], "capture-1")
        self.assertTrue(delete["deleted"])
        self.assertEqual(delete["relativePath"], "captures/frame.png")

    def test_media_library_envelopes_use_typed_payloads(self) -> None:
        config = MediaLibraryConfigEnvelope(ok=True, data={"mediaRoot": "/media"}, meta={"ts": 1, "module": "media"})
        status = MediaLibraryStatusEnvelope(ok=True, data={"ok": True}, meta={"ts": 1, "module": "media"})
        files = MediaLibraryFilesEnvelope(ok=True, data={"items": [{"id": "capture-1"}]}, meta={"ts": 1, "module": "media"})
        capture = MediaLibraryCaptureEnvelope(ok=True, data={"item": {"id": "capture-1"}}, meta={"ts": 1, "module": "media"})
        archive = MediaLibraryArchiveEnvelope(ok=True, data={"archived": True}, meta={"ts": 1, "module": "media"})
        delete = MediaLibraryDeleteEnvelope(ok=True, data={"deleted": True}, meta={"ts": 1, "module": "media"})

        self.assertEqual(config.data.mediaRoot, "/media")
        self.assertTrue(status.data.ok)
        self.assertEqual(files.data.items[0].id, "capture-1")
        self.assertEqual(capture.data.item.id, "capture-1")
        self.assertTrue(archive.data.archived)
        self.assertTrue(delete.data.deleted)


if __name__ == "__main__":
    unittest.main()
