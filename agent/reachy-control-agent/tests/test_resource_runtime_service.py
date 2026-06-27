from __future__ import annotations

import asyncio
import sys
import tempfile
import unittest
from pathlib import Path

import httpx
from fastapi import HTTPException
from fastapi.responses import FileResponse

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.resource_runtime import (  # noqa: E402
    json_from_client_provider,
    model_urdf_response,
    move_audio_response,
    move_simulation,
)
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


class ResourceRuntimeServiceTests(unittest.TestCase):
    def test_json_from_client_provider_delegates_with_http_client(self) -> None:
        calls: list[str] = []

        async def provider(client: httpx.AsyncClient) -> dict[str, object]:
            self.assertIsInstance(client, httpx.AsyncClient)
            calls.append("provider")
            return {"sources": ["teleop"]}

        result = asyncio.run(json_from_client_provider(provider, httpx.Timeout(0.1)))

        self.assertEqual(result, {"sources": ["teleop"]})
        self.assertEqual(calls, ["provider"])

    def test_move_simulation_keeps_validation_and_runtime_lookup(self) -> None:
        self.assertEqual(
            move_simulation(lambda move_type, name: {"type": move_type, "name": name}, "emotion", "happy"),
            {"type": "emotion", "name": "happy"},
        )

        with self.assertRaises(HTTPException) as raised:
            move_simulation(lambda move_type, name: {"type": move_type, "name": name}, "invalid", "happy")

        self.assertEqual(raised.exception.status_code, 400)

    def test_move_audio_and_model_urdf_return_guarded_file_responses(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            audio_path = root / "hello.wav"
            audio_path.write_bytes(b"RIFF")
            model_path = root / "robot.urdf"
            model_path.write_text("<robot />")

            audio = move_audio_response(lambda category, name: audio_path if category == "emotion" and name == "hello" else None, "hello")
            model = model_urdf_response(lambda: root, lambda candidate_root, relative: candidate_root / relative, "robot.urdf")

            self.assertIsInstance(audio, FileResponse)
            self.assertEqual(audio.media_type, "audio/wav")
            self.assertIsInstance(model, FileResponse)
            self.assertIn(model.media_type, {"model/urdf", "application/octet-stream", "text/xml"})

            with self.assertRaises(HTTPException) as missing_audio:
                move_audio_response(lambda _category, _name: None, "missing")
            self.assertEqual(missing_audio.exception.status_code, 404)

            with self.assertRaises(HTTPException) as missing_model:
                model_urdf_response(lambda: root, lambda candidate_root, relative: candidate_root / relative, "missing.urdf")
            self.assertEqual(missing_model.exception.status_code, 404)

    def test_model_urdf_preserves_root_and_path_guards(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)

            def reject_path(_root: Path, _relative: str) -> Path:
                raise ValueError("outside root")

            with self.assertRaises(HTTPException) as missing_root:
                model_urdf_response(lambda: None, lambda candidate_root, relative: candidate_root / relative, "robot.urdf")
            self.assertEqual(missing_root.exception.status_code, 503)

            with self.assertRaises(HTTPException) as invalid_path:
                model_urdf_response(lambda: root, reject_path, "../robot.urdf")
            self.assertEqual(invalid_path.exception.status_code, 400)

    def test_resource_route_helpers_are_retired_from_app_module_lazy_exports(self) -> None:
        assert_app_module_names_absent(self, ("cameras", "camera_stream", "moves", "move_sim", "move_audio", "model_urdf"))


if __name__ == "__main__":
    unittest.main()
