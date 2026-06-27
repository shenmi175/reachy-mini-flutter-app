from __future__ import annotations

import importlib
import json
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import HTTPException  # noqa: E402

from reachy_control_agent.services.move_catalog_metadata import (  # noqa: E402
    build_move_catalog_metadata,
    move_catalog_with_status,
)
from reachy_control_agent.services.move_catalog_model import MoveCatalogSettings  # noqa: E402
from reachy_control_agent.services.move_catalog_resources import (  # noqa: E402
    load_move_simulation,
    safe_child_path,
    validate_move_name,
)


def write_json(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload))


def motion_payload(description: str, duration: float) -> dict[str, Any]:
    return {
        "description": description,
        "time": [0, duration],
        "set_target_data": [
            {
                "head": [[1, 0, 0, 0.1], [0, 1, 0, 0.2], [0, 0, 1, 0.3], [0, 0, 0, 1]],
                "body_yaw": 0.1,
                "antennas": [0.2, -0.2],
            }
        ],
    }


class MovesServiceTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.settings = MoveCatalogSettings(
            emotion_dataset="pollen-robotics/reachy-mini-emotions-library",
            dance_dataset="pollen-robotics/reachy-mini-dances-library",
            reference_move_counts={"emotion": 81, "dance": 20},
            dataset_roots=[self.root / "hub"],
            sim_motion_roots=[self.root / "sim_motions"],
            urdf_roots=[self.root / "urdf"],
        )

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_legacy_moves_service_aggregation_entrypoint_is_removed(self) -> None:
        with self.assertRaises(ModuleNotFoundError):
            importlib.import_module("reachy_control_agent.services.moves")

    def test_build_move_catalog_metadata_merges_dataset_and_sim_motion(self) -> None:
        emotion_dir = self.root / "hub" / "datasets--pollen-robotics--reachy-mini-emotions-library" / "snapshots" / "abc"
        write_json(emotion_dir / "cheerful1.json", motion_payload("A bright move.", 1.25))
        (emotion_dir / "cheerful1.wav").write_bytes(b"RIFF")
        write_json(
            self.root / "sim_motions" / "emotions" / "cheerful1.json",
            {"time": [0, 1.2], "frames": [{"body_yaw": 0, "antennas": [0, 0]}]},
        )

        catalog = build_move_catalog_metadata(self.settings)

        self.assertEqual(catalog["stats"]["total_emotions"], 1)
        item = catalog["items"][0]
        self.assertEqual(item["id"], "emotion:cheerful1")
        self.assertEqual(item["classification"], "happy")
        self.assertEqual(item["preview_status"], "ready")
        self.assertTrue(item["audio_available"])

    def test_move_catalog_with_status_copies_items_and_normalizes_running_state(self) -> None:
        catalog = {"items": [{"id": "emotion:cheerful1"}], "stats": {"total": 1}}

        with_status = move_catalog_with_status(catalog, True, [{"name": "cheerful1"}])
        offline = move_catalog_with_status(catalog, False, {"error": "offline"})

        self.assertTrue(with_status["status"]["playing"])
        self.assertEqual(with_status["status"]["running"], [{"name": "cheerful1"}])
        self.assertFalse(offline["status"]["playing"])
        self.assertEqual(offline["status"]["running"], [])
        self.assertIsNot(with_status["items"][0], catalog["items"][0])

    def test_load_move_simulation_falls_back_to_dataset_frames(self) -> None:
        dance_dir = self.root / "hub" / "datasets--pollen-robotics--reachy-mini-dances-library" / "snapshots" / "def"
        write_json(dance_dir / "chicken_peck.json", motion_payload("A dance.", 1.5))

        payload = load_move_simulation("dance", "chicken_peck", self.settings)

        self.assertEqual(payload["source"], "dataset")
        self.assertEqual(payload["type"], "dance")
        self.assertEqual(payload["frames"][0]["body_yaw"], 0.1)

    def test_move_name_and_safe_child_path_guards(self) -> None:
        with self.assertRaises(HTTPException):
            validate_move_name("../secret")
        with self.assertRaises(ValueError):
            safe_child_path(self.root, "../secret")


if __name__ == "__main__":
    unittest.main()
