from __future__ import annotations

import base64
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import HTTPException  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent.schemas.media_library import MediaCaptureRequest, MediaLibraryConfigRequest  # noqa: E402
from reachy_control_agent.services.media_library import MediaLibraryConfigStore, MediaLibraryService  # noqa: E402
from reachy_control_agent.services.media_library import _automount_placeholder_status  # noqa: E402
from reachy_control_agent.services.media_library_files import (  # noqa: E402
    decode_file_id,
    encode_file_id,
    resolve_relative,
    validate_root_path,
)


JPEG_BYTES = b"\xff\xd8\xff\xe0reachy-test\xff\xd9"


class MediaLibraryServiceTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name) / "reachy-media"
        self.root.mkdir()
        self.service = MediaLibraryService(config_path=Path(self.temp_dir.name) / "media-config.json", default_root=str(self.root))

    def tearDown(self) -> None:
        self.temp_dir.cleanup()

    def test_rejects_unsafe_paths_and_ids(self) -> None:
        with self.assertRaises(HTTPException):
            validate_root_path("/etc/smbcredentials/reachy-media")
        with self.assertRaises(HTTPException):
            resolve_relative(self.root, "../secret.jpg")
        self.assertEqual(decode_file_id(encode_file_id("captures/2026-05-31/test.jpg")), "captures/2026-05-31/test.jpg")

    def test_config_store_owns_config_persistence(self) -> None:
        config_path = Path(self.temp_dir.name) / "owner-config.json"
        store = MediaLibraryConfigStore(config_path=config_path, default_root=str(self.root))

        initial = store.get_config()
        updated = store.update_config(MediaLibraryConfigRequest(mediaRoot=str(self.root), nasRoot=str(self.root)))

        self.assertEqual(initial["mediaRoot"], str(self.root))
        self.assertEqual(updated["nasRoot"], str(self.root))
        self.assertTrue(config_path.exists())

    def test_capture_saves_to_direct_nas_root_and_lists_thumbnail_urls(self) -> None:
        payload = base64.b64encode(JPEG_BYTES).decode("ascii")
        result = self.service.save_capture(MediaCaptureRequest(imageBase64=payload, mediaType="image/jpeg", filename="still.jpg", capturedAt="2026-05-31T12:00:00"))
        item = result["item"]
        self.assertEqual(item["category"], "capture")
        self.assertEqual(item["kind"], "image")
        self.assertEqual(item["root"], "nas")
        self.assertTrue(item["relativePath"].startswith("captures/2026-05-31/"))

        listed = self.service.list_files()
        self.assertEqual(listed["count"], 1)
        self.assertIn("/api/v2/media/library/files/", listed["items"][0]["downloadUrl"])

    def test_archive_moves_uncategorized_files_to_dated_category_dir(self) -> None:
        source = self.root / "clip.mp4"
        source.write_bytes(b"video")
        file_id = encode_file_id("clip.mp4")
        result = self.service.archive_file(file_id)
        self.assertTrue(result["archived"])
        self.assertEqual(result["item"]["category"], "video")
        self.assertTrue(result["item"]["relativePath"].startswith("videos/"))
        second = self.service.archive_file(result["item"]["id"])
        self.assertFalse(second["archived"])
        self.assertEqual(second["reason"], "already_archived")

    def test_delete_removes_only_resolved_media_file(self) -> None:
        source = self.root / "recordings" / "note.wav"
        source.parent.mkdir()
        source.write_bytes(b"wave")
        file_id = encode_file_id("recordings/note.wav")
        result = self.service.delete_file(file_id)
        self.assertTrue(result["deleted"])
        self.assertFalse(source.exists())

    def test_list_files_hides_empty_recording_mp4(self) -> None:
        recordings = self.root / "recordings" / "2026-07-05"
        recordings.mkdir(parents=True)
        empty = recordings / "empty.mp4"
        empty.write_bytes(b"")
        valid = recordings / "valid.mp4"
        valid.write_bytes(b"\x00\x00\x00\x18ftypmp42" + (b"\0" * 8192))

        listed = self.service.list_files(category="recording")

        self.assertEqual(listed["count"], 1)
        self.assertEqual(listed["hiddenInvalidCount"], 1)
        self.assertEqual(listed["items"][0]["name"], "valid.mp4")

    def test_missing_nas_root_returns_degraded_listing(self) -> None:
        missing = Path(self.temp_dir.name) / "missing"
        service = MediaLibraryService(config_path=Path(self.temp_dir.name) / "missing-config.json", default_root=str(missing))
        listed = service.list_files()

        self.assertFalse(listed["ok"])
        self.assertEqual(listed["count"], 0)
        self.assertEqual(listed["errors"][0]["code"], "missing")

    def test_automount_placeholder_returns_degraded_status_without_listing(self) -> None:
        automount_status = {
            "path": str(self.root),
            "exists": True,
            "isDirectory": False,
            "readable": False,
            "writable": False,
            "ready": False,
            "errors": [{"code": "media_root_automount_not_ready", "message": "not mounted"}],
            "mount": {"fstype": "autofs", "source": "systemd-1"},
        }

        with patch(
            "reachy_control_agent.services.media_library._automount_placeholder_status",
            return_value=automount_status,
        ):
            status = self.service.status()
            listed = self.service.list_files()

        self.assertFalse(status["ok"])
        self.assertEqual(status["errors"][0]["code"], "media_root_automount_not_ready")
        self.assertFalse(listed["ok"])
        self.assertEqual(listed["count"], 0)
        self.assertEqual(listed["rootStatus"]["mount"]["fstype"], "autofs")

    def test_automount_detection_uses_systemd_without_findmnt_target_probe(self) -> None:
        commands: list[list[str]] = []

        def fake_run(command: list[str], **_: object) -> SimpleNamespace:
            commands.append(command)
            if command[0] == "systemd-escape" and "--suffix=automount" in command:
                return SimpleNamespace(returncode=0, stdout="mnt-reachy\\x2dmedia.automount\n")
            if command[0] == "systemd-escape" and "--suffix=mount" in command:
                return SimpleNamespace(returncode=0, stdout="mnt-reachy\\x2dmedia.mount\n")
            if command[0] == "systemctl" and command[2] == "mnt-reachy\\x2dmedia.automount":
                return SimpleNamespace(returncode=0, stdout="LoadState=loaded\nActiveState=active\nSubState=waiting\n")
            if command[0] == "systemctl" and command[2] == "mnt-reachy\\x2dmedia.mount":
                return SimpleNamespace(
                    returncode=0,
                    stdout=(
                        "LoadState=loaded\nActiveState=activating\nSubState=mounting\n"
                        "What=192.168.2.2:/volume3/reachy-media\nType=nfs\nResult=\n"
                    ),
                )
            return SimpleNamespace(returncode=1, stdout="")

        with (
            patch("reachy_control_agent.services.media_library.os.name", "posix"),
            patch("reachy_control_agent.services.media_library.shutil.which", return_value="/bin/tool"),
            patch("reachy_control_agent.services.media_library.subprocess.run", side_effect=fake_run),
        ):
            status = _automount_placeholder_status(Path("/mnt/reachy-media"))

        self.assertIsNotNone(status)
        assert status is not None
        self.assertEqual(status["errors"][0]["code"], "media_root_automount_not_ready")
        self.assertFalse(any(command[0] == "findmnt" for command in commands))


class MediaLibraryEndpointTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name) / "reachy-media"
        self.root.mkdir()
        self.original_service_present = "media_library" in vars(app_module)
        self.original_service = vars(app_module).get("media_library")
        self.original_runtime_mode_present = "runtime_mode" in vars(app_module)
        self.original_runtime_mode = vars(app_module).get("runtime_mode")
        app_module.media_library = MediaLibraryService(config_path=Path(self.temp_dir.name) / "media-config.json", default_root=str(self.root))

        async def active_runtime() -> str:
            return "active"

        app_module.runtime_mode = active_runtime
        self.client = TestClient(app_module.app)

    def tearDown(self) -> None:
        if self.original_service_present:
            app_module.media_library = self.original_service
        elif "media_library" in vars(app_module):
            delattr(app_module, "media_library")
        if self.original_runtime_mode_present:
            app_module.runtime_mode = self.original_runtime_mode
        elif "runtime_mode" in vars(app_module):
            delattr(app_module, "runtime_mode")
        self.temp_dir.cleanup()

    def test_config_status_capture_download_and_delete_endpoints(self) -> None:
        config = self.client.get("/api/v2/media/library/config")
        self.assertEqual(config.status_code, 200)
        self.assertEqual(config.json()["data"]["mediaRoot"], str(self.root))

        status = self.client.get("/api/v2/media/library/status")
        self.assertEqual(status.status_code, 200)
        self.assertTrue(status.json()["data"]["ok"])

        capture = self.client.post(
            "/api/v2/media/library/captures",
            json={"imageBase64": base64.b64encode(JPEG_BYTES).decode("ascii"), "mediaType": "image/jpeg", "filename": "phone.jpg"},
        )
        self.assertEqual(capture.status_code, 200)
        file_id = capture.json()["data"]["item"]["id"]

        download = self.client.get(f"/api/v2/media/library/files/{file_id}/download")
        self.assertEqual(download.status_code, 200)
        self.assertEqual(download.content, JPEG_BYTES)

        delete = self.client.delete(f"/api/v2/media/library/files/{file_id}")
        self.assertEqual(delete.status_code, 200)
        self.assertTrue(delete.json()["data"]["deleted"])

    def test_deep_standby_blocks_capture(self) -> None:
        async def deep_standby_runtime() -> str:
            return "deep_standby"

        app_module.runtime_mode = deep_standby_runtime
        response = self.client.post(
            "/api/v2/media/library/captures",
            json={"imageBase64": base64.b64encode(JPEG_BYTES).decode("ascii"), "mediaType": "image/jpeg"},
        )
        self.assertEqual(response.status_code, 409)


if __name__ == "__main__":
    unittest.main()
