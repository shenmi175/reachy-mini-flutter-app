from __future__ import annotations

import asyncio
import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.responses import FileResponse, StreamingResponse  # noqa: E402

from reachy_control_agent.services.look_route import LookRouteService  # noqa: E402
from reachy_control_agent.services.media_route import MediaRouteService  # noqa: E402
from reachy_control_agent.services.moves_route import MovesRouteService  # noqa: E402


class ResourceRouteServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_look_route_service_wraps_status_and_modes(self) -> None:
        calls: list[str] = []

        async def status_provider() -> dict[str, Any]:
            calls.append("status")
            return {"available": True}

        def modes_provider() -> dict[str, Any]:
            calls.append("modes")
            return {"modes": [{"id": "sway"}]}

        service = LookRouteService(status_provider, modes_provider)

        status = await service.status()
        modes = service.modes()

        self.assertTrue(status["ok"])
        self.assertEqual(status["meta"]["module"], "look")
        self.assertEqual(status["data"]["available"], True)
        self.assertTrue(modes["ok"])
        self.assertEqual(modes["data"]["modes"][0]["id"], "sway")
        self.assertEqual(calls, ["status", "modes"])

    async def test_media_route_service_wraps_catalog_and_keeps_stream_raw(self) -> None:
        calls: list[str] = []
        stream_response = StreamingResponse(iter([b"frame"]), media_type="application/octet-stream")

        async def cameras_provider() -> dict[str, Any]:
            calls.append("cameras")
            return {"cameras": [{"name": "teleop"}]}

        async def stream_provider() -> StreamingResponse:
            calls.append("stream")
            return stream_response

        service = MediaRouteService(cameras_provider, stream_provider)

        cameras = await service.cameras()
        stream = await service.camera_stream()

        self.assertTrue(cameras["ok"])
        self.assertEqual(cameras["meta"]["module"], "media")
        self.assertEqual(cameras["data"]["cameras"][0]["name"], "teleop")
        self.assertIs(stream, stream_response)
        self.assertEqual(calls, ["cameras", "stream"])

    async def test_media_route_service_times_out_camera_catalog(self) -> None:
        async def cameras_provider() -> dict[str, Any]:
            await asyncio.sleep(0.05)
            return {"cameras": [{"name": "late"}]}

        async def stream_provider() -> StreamingResponse:
            return StreamingResponse(iter([b"frame"]))

        service = MediaRouteService(cameras_provider, stream_provider, route_timeout_seconds=0.001)

        cameras = await service.cameras()

        self.assertFalse(cameras["ok"])
        self.assertEqual(cameras["error"]["code"], "media_cameras_timeout")
        self.assertEqual(cameras["meta"]["module"], "media")

    async def test_moves_route_service_wraps_catalog_and_keeps_file_routes_raw(self) -> None:
        calls: list[tuple[str, Any]] = []
        audio_response = FileResponse(__file__)
        model_response = FileResponse(__file__)

        async def moves_provider() -> dict[str, Any]:
            calls.append(("moves", None))
            return {"items": [{"id": "emotion:happy"}]}

        async def move_sim_provider(move_type: str, name: str) -> dict[str, Any]:
            calls.append(("sim", {"type": move_type, "name": name}))
            return {"type": move_type, "name": name}

        async def audio_provider(name: str) -> FileResponse:
            calls.append(("audio", name))
            return audio_response

        async def model_provider(path: str) -> FileResponse:
            calls.append(("model", path))
            return model_response

        service = MovesRouteService(moves_provider, move_sim_provider, audio_provider, model_provider)

        moves = await service.moves()
        sim = await service.move_simulation("emotion", "happy")
        audio = await service.move_audio("happy")
        model = await service.model_urdf("nested/robot.urdf")

        self.assertTrue(moves["ok"])
        self.assertEqual(moves["meta"]["module"], "moves")
        self.assertEqual(moves["data"]["items"][0]["id"], "emotion:happy")
        self.assertEqual(sim, {"type": "emotion", "name": "happy"})
        self.assertIs(audio, audio_response)
        self.assertIs(model, model_response)
        self.assertEqual(
            calls,
            [
                ("moves", None),
                ("sim", {"type": "emotion", "name": "happy"}),
                ("audio", "happy"),
                ("model", "nested/robot.urdf"),
            ],
        )


if __name__ == "__main__":
    unittest.main()
