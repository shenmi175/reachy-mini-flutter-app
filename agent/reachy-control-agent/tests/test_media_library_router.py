from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from reachy_control_agent.routers.media_library import create_media_library_router  # noqa: E402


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
        return {
            "ok": True,
            "category": category,
            "limit": limit,
            "items": [
                {
                    "id": "capture-1",
                    "thumbnailUrl": "/api/v2/media/library/files/capture-1/thumbnail",
                    "downloadUrl": "/api/v2/media/library/files/capture-1/download",
                }
            ],
        }

    def save_capture(self, request: Any) -> dict[str, Any]:
        self.capture_request = request
        return {
            "ok": True,
            "item": {
                "id": "capture-1",
                "thumbnailUrl": "/api/v2/media/library/files/capture-1/thumbnail",
                "downloadUrl": "/api/v2/media/library/files/capture-1/download",
            },
        }

    def thumbnail_response(self, file_id: str) -> dict[str, Any]:
        return {"thumbnail": file_id}

    def download_response(self, file_id: str) -> dict[str, Any]:
        return {"download": file_id}

    def archive_file(self, file_id: str) -> dict[str, Any]:
        return {
            "ok": True,
            "archived": True,
            "fileId": file_id,
            "item": {
                "id": file_id,
                "thumbnailUrl": f"/api/v2/media/library/files/{file_id}/thumbnail",
                "downloadUrl": f"/api/v2/media/library/files/{file_id}/download",
            },
        }

    def delete_file(self, file_id: str) -> dict[str, Any]:
        return {"ok": True, "deleted": True, "fileId": file_id}


class MediaLibraryRouterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.service = FakeMediaLibraryService()
        self.guard_messages: list[str] = []

        async def reject_deep_standby(message: str) -> None:
            self.guard_messages.append(message)

        app = FastAPI()
        app.include_router(create_media_library_router(lambda: self.service, reject_deep_standby))  # type: ignore[arg-type]
        self.client = TestClient(app)

    def test_legacy_v1_routes_are_retired(self) -> None:
        checks = [
            ("GET", "/api/v1/media/library/config"),
            ("PUT", "/api/v1/media/library/config"),
            ("GET", "/api/v1/media/library/status"),
            ("GET", "/api/v1/media/library/files?category=capture&limit=12"),
            ("POST", "/api/v1/media/library/captures"),
            ("GET", "/api/v1/media/library/files/item-1/thumbnail"),
            ("GET", "/api/v1/media/library/files/item-1/download"),
            ("POST", "/api/v1/media/library/files/item-1/archive"),
            ("DELETE", "/api/v1/media/library/files/item-1"),
        ]

        for method, path in checks:
            with self.subTest(method=method, path=path):
                if method == "GET":
                    response = self.client.get(path)
                elif method == "PUT":
                    response = self.client.put(path, json={"mediaRoot": "/media", "nasRoot": "/nas"})
                elif method == "POST":
                    response = self.client.post(path, json={"imageBase64": "abc"})
                else:
                    response = self.client.delete(path)
                self.assertEqual(response.status_code, 404)

    def test_v2_list_files_returns_envelope(self) -> None:
        response = self.client.get("/api/v2/media/library/files?category=recording&limit=4")

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "media")
        self.assertEqual(body["data"]["category"], "recording")
        self.assertEqual(body["data"]["limit"], 4)
        self.assertEqual(body["data"]["items"][0]["thumbnailUrl"], "/api/v2/media/library/files/capture-1/thumbnail")
        self.assertEqual(body["data"]["items"][0]["downloadUrl"], "/api/v2/media/library/files/capture-1/download")
        self.assertEqual(self.service.list_request, ("recording", 4))

    def test_v2_config_routes_return_envelopes(self) -> None:
        config = self.client.get("/api/v2/media/library/config")
        update = self.client.put("/api/v2/media/library/config", json={"mediaRoot": "/media2", "nasRoot": "/nas2"})

        self.assertEqual(config.status_code, 200)
        self.assertTrue(config.json()["ok"])
        self.assertEqual(config.json()["data"]["mediaRoot"], "/media")
        self.assertEqual(update.status_code, 200)
        self.assertTrue(update.json()["ok"])
        self.assertEqual(update.json()["meta"]["module"], "media")
        self.assertEqual(update.json()["data"]["mediaRoot"], "/media2")
        self.assertEqual(self.service.updated_config.mediaRoot, "/media2")

    def test_v2_status_returns_envelope(self) -> None:
        response = self.client.get("/api/v2/media/library/status")

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "media")
        self.assertEqual(body["data"]["mode"], "direct-nas")

    def test_v2_capture_checks_deep_standby_and_returns_envelope(self) -> None:
        response = self.client.post("/api/v2/media/library/captures", json={"imageBase64": "abc"})

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["meta"]["module"], "media")
        self.assertEqual(body["data"]["item"]["id"], "capture-1")
        self.assertEqual(body["data"]["item"]["thumbnailUrl"], "/api/v2/media/library/files/capture-1/thumbnail")
        self.assertEqual(body["data"]["item"]["downloadUrl"], "/api/v2/media/library/files/capture-1/download")
        self.assertEqual(self.guard_messages, ["Media capture is disabled during deep standby"])
        self.assertIsNotNone(self.service.capture_request)

    def test_v2_file_control_routes_return_envelopes(self) -> None:
        archive = self.client.post("/api/v2/media/library/files/item-1/archive")
        delete = self.client.delete("/api/v2/media/library/files/item-1")

        self.assertEqual(archive.status_code, 200)
        self.assertTrue(archive.json()["ok"])
        self.assertEqual(archive.json()["data"]["fileId"], "item-1")
        self.assertEqual(archive.json()["data"]["item"]["thumbnailUrl"], "/api/v2/media/library/files/item-1/thumbnail")
        self.assertEqual(archive.json()["data"]["item"]["downloadUrl"], "/api/v2/media/library/files/item-1/download")
        self.assertEqual(delete.status_code, 200)
        self.assertTrue(delete.json()["ok"])
        self.assertEqual(delete.json()["data"]["fileId"], "item-1")

    def test_v2_file_resource_aliases_keep_raw_responses(self) -> None:
        thumbnail = self.client.get("/api/v2/media/library/files/item-2/thumbnail")
        download = self.client.get("/api/v2/media/library/files/item-2/download")

        self.assertEqual(thumbnail.status_code, 200)
        self.assertEqual(thumbnail.json()["thumbnail"], "item-2")
        self.assertEqual(download.status_code, 200)
        self.assertEqual(download.json()["download"], "item-2")

    def test_media_library_openapi_uses_domain_response_models(self) -> None:
        schemas = self.client.get("/openapi.json").json()["components"]["schemas"]

        self.assertIn("MediaLibraryConfigRequest", schemas)
        self.assertIn("MediaCaptureRequest", schemas)
        self.assertIn("MediaLibraryConfigEnvelope", schemas)
        self.assertIn("MediaLibraryStatusEnvelope", schemas)
        self.assertIn("MediaLibraryFilesEnvelope", schemas)
        self.assertIn("MediaLibraryCaptureEnvelope", schemas)
        self.assertIn("MediaLibraryArchiveEnvelope", schemas)
        self.assertIn("MediaLibraryDeleteEnvelope", schemas)


if __name__ == "__main__":
    unittest.main()
