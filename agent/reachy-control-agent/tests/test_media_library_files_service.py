from __future__ import annotations

import base64
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import HTTPException  # noqa: E402

from reachy_control_agent.services.media_library_files import (  # noqa: E402
    decode_capture_payload,
    decode_file_id,
    encode_file_id,
    media_item,
    normalize_category_filter,
    resolve_relative,
    root_status,
    validate_root_path,
)


class MediaLibraryFilesServiceTests(unittest.TestCase):
    def test_file_id_and_path_guards_stay_owner_local(self) -> None:
        encoded = encode_file_id("captures/2026-05-31/still.jpg")

        self.assertEqual(decode_file_id(encoded), "captures/2026-05-31/still.jpg")

        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            self.assertEqual(resolve_relative(root, "captures/a.jpg"), root / "captures" / "a.jpg")
            with self.assertRaises(HTTPException):
                resolve_relative(root, "../secret.jpg")

        with self.assertRaises(HTTPException):
            validate_root_path("/etc/smbcredentials/reachy-media")

    def test_media_item_formats_stable_urls_and_categories(self) -> None:
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            file_path = root / "captures" / "2026-05-31" / "still.jpg"
            file_path.parent.mkdir(parents=True)
            file_path.write_bytes(b"jpeg")

            item = media_item(root, root, file_path, "captures/2026-05-31/still.jpg")

        self.assertIsNotNone(item)
        assert item is not None
        self.assertEqual(item["category"], "capture")
        self.assertEqual(item["kind"], "image")
        self.assertEqual(item["root"], "nas")
        self.assertIn("/api/v2/media/library/files/", item["thumbnailUrl"])
        self.assertIn("/api/v2/media/library/files/", item["downloadUrl"])

    def test_capture_payload_and_filter_validation(self) -> None:
        payload = b"\xff\xd8test\xff\xd9"
        request = SimpleNamespace(
            imageDataUrl=None,
            imageBase64=base64.b64encode(payload).decode("ascii"),
            mediaType="image/jpeg",
        )

        decoded, media_type = decode_capture_payload(request)

        self.assertEqual(decoded, payload)
        self.assertEqual(media_type, "image/jpeg")
        self.assertIsNone(normalize_category_filter("all"))
        self.assertEqual(normalize_category_filter("recording"), "recording")
        with self.assertRaises(HTTPException):
            normalize_category_filter("private")

    def test_root_status_reports_write_readiness(self) -> None:
        with tempfile.TemporaryDirectory() as temp_dir:
            status = root_status(Path(temp_dir))

        self.assertTrue(status["exists"])
        self.assertTrue(status["isDirectory"])
        self.assertTrue(status["ready"])


if __name__ == "__main__":
    unittest.main()
