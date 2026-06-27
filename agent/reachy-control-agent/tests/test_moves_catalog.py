from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.testclient import TestClient  # noqa: E402

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent.services.move_catalog_resources import safe_child_path  # noqa: E402


def write_json(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload))


def motion_payload(description: str, duration: float) -> dict[str, Any]:
    return {
        "description": description,
        "time": [0, duration],
        "set_target_data": [
            {
                "head": [[1, 0, 0, 0.01], [0, 1, 0, 0.02], [0, 0, 1, 0.03], [0, 0, 0, 1]],
                "body_yaw": 0.1,
                "antennas": [0.2, -0.2],
            }
        ],
    }


class MoveCatalogTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.original_config_attrs = {
            name: (name in vars(app_module), vars(app_module).get(name))
            for name in ("MOVE_DATASET_ROOTS", "SIM_MOTION_ROOTS", "URDF_ROOTS")
        }
        self.original_cache_present = "MOVE_CATALOG_CACHE" in vars(app_module)
        self.original_cache = vars(app_module).get("MOVE_CATALOG_CACHE")

        app_module.MOVE_DATASET_ROOTS = [self.root / "hub"]
        app_module.SIM_MOTION_ROOTS = [self.root / "sim_motions"]
        app_module.URDF_ROOTS = [self.root / "urdf"]
        app_module.MOVE_CATALOG_CACHE = None

        self.emotion_dir = self.root / "hub" / "datasets--pollen-robotics--reachy-mini-emotions-library" / "snapshots" / "abc"
        self.dance_dir = self.root / "hub" / "datasets--pollen-robotics--reachy-mini-dances-library" / "snapshots" / "def"
        write_json(self.emotion_dir / "cheerful1.json", motion_payload("A bright happy move.", 1.25))
        (self.emotion_dir / "cheerful1.wav").write_bytes(b"RIFF....WAVE")
        write_json(self.dance_dir / "chicken_peck.json", motion_payload("A sharp dance.", 1.75))
        write_json(
            self.root / "sim_motions" / "emotions" / "cheerful1.json",
            {"time": [0, 1.2], "frames": [{"body_yaw": 0, "stewart_joints": [0, 0, 0, 0, 0, 0], "antennas": [0, 0]}]},
        )
        (self.root / "urdf").mkdir(parents=True)
        (self.root / "urdf" / "robot_no_collision.urdf").write_text("<robot />")
        self.client = TestClient(app_module.app)

    def tearDown(self) -> None:
        for name, (was_present, original) in self.original_config_attrs.items():
            if was_present:
                setattr(app_module, name, original)
            elif name in vars(app_module):
                delattr(app_module, name)
        if self.original_cache_present:
            app_module.MOVE_CATALOG_CACHE = self.original_cache
        elif "MOVE_CATALOG_CACHE" in vars(app_module):
            delattr(app_module, "MOVE_CATALOG_CACHE")
        self.tmp.cleanup()

    def test_catalog_discovers_metadata_audio_preview_and_notes(self) -> None:
        catalog = app_module.APP_ROUTE_RUNTIME.build_move_catalog_metadata()
        by_id = {item["id"]: item for item in catalog["items"]}

        emotion = by_id["emotion:cheerful1"]
        self.assertEqual(emotion["classification"], "happy")
        self.assertEqual(emotion["description"], "A bright happy move.")
        self.assertEqual(emotion["duration_seconds"], 1.25)
        self.assertTrue(emotion["audio_available"])
        self.assertTrue(emotion["sim_preview_available"])
        self.assertEqual(emotion["preview_status"], "ready")
        self.assertIn("audio", emotion["tags"])

        dance = by_id["dance:chicken_peck"]
        self.assertEqual(dance["classification"], "dance")
        self.assertEqual(dance["preview_status"], "dataset")
        self.assertEqual(catalog["stats"]["total_emotions"], 1)
        self.assertEqual(catalog["stats"]["total_dances"], 1)
        self.assertIn("Live dance count is 1", catalog["data_note"])

    def test_catalog_cache_avoids_rescanning(self) -> None:
        first = app_module.APP_ROUTE_RUNTIME.move_catalog_metadata()
        write_json(self.emotion_dir / "amazed1.json", motion_payload("Another emotion.", 0.5))
        second = app_module.APP_ROUTE_RUNTIME.move_catalog_metadata()
        self.assertEqual(len(first["items"]), len(second["items"]))

    def test_sim_and_audio_resource_endpoints(self) -> None:
        sim = self.client.get("/api/v2/moves/sim/emotion/cheerful1")
        self.assertEqual(sim.status_code, 200)
        self.assertEqual(sim.json()["source"], "sim_motions")

        audio = self.client.get("/api/v2/moves/audio/emotion/cheerful1")
        self.assertEqual(audio.status_code, 200)
        self.assertEqual(audio.content, b"RIFF....WAVE")

    def test_model_endpoint_and_path_guard(self) -> None:
        model = self.client.get("/api/v2/model/urdf/robot_no_collision.urdf")
        self.assertEqual(model.status_code, 200)
        with self.assertRaises(ValueError):
            safe_child_path(self.root / "urdf", "../secret")


if __name__ == "__main__":
    unittest.main()
