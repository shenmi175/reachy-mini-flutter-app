from __future__ import annotations

import importlib
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import FastAPI  # noqa: E402
from fastapi.responses import FileResponse, StreamingResponse  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from reachy_control_agent.routers.media import create_media_router  # noqa: E402
from reachy_control_agent.routers.moves import create_moves_router  # noqa: E402


class ResourcesRouterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.file_path = Path(self.tmp.name) / "robot.urdf"
        self.file_path.write_text("<robot />")
        self.calls: list[tuple[str, Any]] = []

        async def cameras_provider() -> dict[str, Any]:
            self.calls.append(("cameras", None))
            return {"cameras": [{"name": "teleop"}]}

        async def camera_stream_provider() -> StreamingResponse:
            self.calls.append(("stream", None))
            return StreamingResponse(iter([b"frame"]), media_type="application/octet-stream")

        async def moves_provider() -> dict[str, Any]:
            self.calls.append(("moves", None))
            return {"items": [{"id": "emotion:happy"}]}

        async def move_simulation_provider(move_type: str, name: str) -> dict[str, Any]:
            self.calls.append(("sim", {"type": move_type, "name": name}))
            return {"type": move_type, "name": name}

        async def move_audio_provider(name: str) -> FileResponse:
            self.calls.append(("audio", name))
            return FileResponse(self.file_path, media_type="audio/wav")

        async def model_urdf_provider(path: str) -> FileResponse:
            self.calls.append(("model", path))
            return FileResponse(self.file_path, media_type="text/xml")

        app = FastAPI()
        app.include_router(create_media_router(cameras_provider, camera_stream_provider))
        app.include_router(create_moves_router(moves_provider, move_simulation_provider, move_audio_provider, model_urdf_provider))
        self.client = TestClient(app)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_compatibility_resources_router_is_removed(self) -> None:
        with self.assertRaises(ModuleNotFoundError):
            importlib.import_module("reachy_control_agent.routers.resources")

    def test_legacy_json_resource_routes_are_retired(self) -> None:
        cameras = self.client.get("/api/v1/cameras")
        moves = self.client.get("/api/v1/moves")
        sim = self.client.get("/api/v1/moves/sim/emotion/happy")

        self.assertEqual(cameras.status_code, 404)
        self.assertEqual(moves.status_code, 404)
        self.assertEqual(sim.status_code, 404)
        self.assertEqual(self.calls, [])

    def test_v2_json_resource_routes_return_envelopes(self) -> None:
        cameras = self.client.get("/api/v2/cameras")
        moves = self.client.get("/api/v2/moves")

        self.assertEqual(cameras.status_code, 200)
        self.assertTrue(cameras.json()["ok"])
        self.assertEqual(cameras.json()["meta"]["module"], "media")
        self.assertEqual(cameras.json()["data"]["cameras"][0]["name"], "teleop")
        self.assertEqual(moves.status_code, 200)
        self.assertTrue(moves.json()["ok"])
        self.assertEqual(moves.json()["meta"]["module"], "moves")
        self.assertEqual(moves.json()["data"]["items"][0]["id"], "emotion:happy")
        self.assertEqual(self.calls, [("cameras", None), ("moves", None)])

    def test_legacy_file_resource_routes_are_retired(self) -> None:
        audio = self.client.get("/api/v1/moves/audio/emotion/happy")
        model = self.client.get("/api/v1/model/urdf/nested/robot.urdf")

        self.assertEqual(audio.status_code, 404)
        self.assertEqual(model.status_code, 404)
        self.assertEqual(self.calls, [])

    def test_v2_file_and_stream_resource_aliases_preserve_behavior(self) -> None:
        stream = self.client.get("/api/v2/cameras/stream")
        sim = self.client.get("/api/v2/moves/sim/emotion/happy")
        audio = self.client.get("/api/v2/moves/audio/emotion/happy")
        model = self.client.get("/api/v2/model/urdf/nested/robot.urdf")

        self.assertEqual(stream.status_code, 200)
        self.assertEqual(stream.content, b"frame")
        self.assertEqual(sim.json(), {"type": "emotion", "name": "happy"})
        self.assertEqual(audio.status_code, 200)
        self.assertEqual(model.status_code, 200)
        self.assertEqual(model.text, "<robot />")
        self.assertEqual(
            self.calls,
            [
                ("stream", None),
                ("sim", {"type": "emotion", "name": "happy"}),
                ("audio", "happy"),
                ("model", "nested/robot.urdf"),
            ],
        )

    def test_resource_openapi_uses_domain_response_models(self) -> None:
        schemas = self.client.get("/openapi.json").json()["components"]["schemas"]

        self.assertIn("CamerasEnvelope", schemas)
        self.assertIn("CamerasPayload", schemas)
        self.assertIn("MovesEnvelope", schemas)
        self.assertIn("MovesPayload", schemas)
        self.assertIn("MoveSimulationPayload", schemas)


class MediaRouterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.calls: list[tuple[str, Any]] = []

        async def cameras_provider() -> dict[str, Any]:
            self.calls.append(("cameras", None))
            return {"cameras": [{"name": "teleop"}]}

        async def camera_stream_provider() -> StreamingResponse:
            self.calls.append(("stream", None))
            return StreamingResponse(iter([b"frame"]), media_type="application/octet-stream")

        app = FastAPI()
        app.include_router(create_media_router(cameras_provider, camera_stream_provider))
        self.client = TestClient(app)

    def test_media_router_owns_camera_catalog_and_stream_routes(self) -> None:
        cameras = self.client.get("/api/v2/cameras")
        stream = self.client.get("/api/v2/cameras/stream")

        self.assertEqual(cameras.status_code, 200)
        self.assertTrue(cameras.json()["ok"])
        self.assertEqual(cameras.json()["meta"]["module"], "media")
        self.assertEqual(cameras.json()["data"]["cameras"][0]["name"], "teleop")
        self.assertEqual(stream.status_code, 200)
        self.assertEqual(stream.content, b"frame")
        self.assertEqual(self.calls, [("cameras", None), ("stream", None)])


class MovesRouterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.file_path = Path(self.tmp.name) / "robot.urdf"
        self.file_path.write_text("<robot />")
        self.calls: list[tuple[str, Any]] = []

        async def moves_provider() -> dict[str, Any]:
            self.calls.append(("moves", None))
            return {"items": [{"id": "emotion:happy"}]}

        async def move_simulation_provider(move_type: str, name: str) -> dict[str, Any]:
            self.calls.append(("sim", {"type": move_type, "name": name}))
            return {"type": move_type, "name": name}

        async def move_audio_provider(name: str) -> FileResponse:
            self.calls.append(("audio", name))
            return FileResponse(self.file_path, media_type="audio/wav")

        async def model_urdf_provider(path: str) -> FileResponse:
            self.calls.append(("model", path))
            return FileResponse(self.file_path, media_type="text/xml")

        app = FastAPI()
        app.include_router(create_moves_router(moves_provider, move_simulation_provider, move_audio_provider, model_urdf_provider))
        self.client = TestClient(app)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_moves_router_owns_catalog_preview_audio_and_model_routes(self) -> None:
        moves = self.client.get("/api/v2/moves")
        sim = self.client.get("/api/v2/moves/sim/emotion/happy")
        audio = self.client.get("/api/v2/moves/audio/emotion/happy")
        model = self.client.get("/api/v2/model/urdf/nested/robot.urdf")

        self.assertEqual(moves.status_code, 200)
        self.assertTrue(moves.json()["ok"])
        self.assertEqual(moves.json()["meta"]["module"], "moves")
        self.assertEqual(sim.json(), {"type": "emotion", "name": "happy"})
        self.assertEqual(audio.status_code, 200)
        self.assertEqual(model.status_code, 200)
        self.assertEqual(model.text, "<robot />")
        self.assertEqual(
            self.calls,
            [
                ("moves", None),
                ("sim", {"type": "emotion", "name": "happy"}),
                ("audio", "happy"),
                ("model", "nested/robot.urdf"),
            ],
        )


if __name__ == "__main__":
    unittest.main()
