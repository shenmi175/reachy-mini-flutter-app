from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.move_catalog_format import (  # noqa: E402
    categorize_move,
    humanize_move_name,
    move_catalog_stats,
    move_tags,
)
from reachy_control_agent.services.move_catalog_metadata import build_move_catalog_metadata  # noqa: E402
from reachy_control_agent.services.move_catalog_model import MoveCatalogSettings  # noqa: E402
from reachy_control_agent.services.move_catalog_resources import (  # noqa: E402
    load_move_simulation,
    safe_child_path,
    validate_move_name,
)


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload))


class MoveCatalogOwnerServicesTests(unittest.TestCase):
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

    def test_format_owner_classifies_tags_and_stats(self) -> None:
        self.assertEqual(categorize_move("cheerful_success", "emotion"), "happy")
        self.assertEqual(humanize_move_name("hello_world"), "Hello World")
        self.assertEqual(move_tags("emotion", "happy", True, True), ["3d-preview", "audio", "emotion", "happy"])

        stats = move_catalog_stats(
            [{"category": "emotion", "audio_available": True, "sim_preview_available": False}],
            self.settings,
        )

        self.assertEqual(stats["total"], 1)
        self.assertEqual(stats["reference_emotions"], 81)

    def test_resources_owner_loads_dataset_preview_and_guards_paths(self) -> None:
        dance_dir = self.root / "hub" / "datasets--pollen-robotics--reachy-mini-dances-library" / "snapshots" / "def"
        write_json(
            dance_dir / "chicken_peck.json",
            {
                "description": "A dance.",
                "time": [0, 1.5],
                "set_target_data": [{"head": None, "body_yaw": 0.1, "antennas": [0.2, -0.2]}],
            },
        )

        payload = load_move_simulation("dance", "chicken_peck", self.settings)

        self.assertEqual(payload["source"], "dataset")
        self.assertEqual(validate_move_name("chicken_peck"), "chicken_peck")
        with self.assertRaises(ValueError):
            safe_child_path(self.root, "../secret")

    def test_metadata_owner_merges_dataset_and_sim_motion(self) -> None:
        emotion_dir = self.root / "hub" / "datasets--pollen-robotics--reachy-mini-emotions-library" / "snapshots" / "abc"
        write_json(emotion_dir / "cheerful1.json", {"description": "A bright move.", "time": [0, 1.25]})
        (emotion_dir / "cheerful1.wav").write_bytes(b"RIFF")
        write_json(self.root / "sim_motions" / "emotions" / "cheerful1.json", {"time": [0, 1.2], "frames": [{"body_yaw": 0}]})

        catalog = build_move_catalog_metadata(self.settings)

        self.assertEqual(catalog["stats"]["total_emotions"], 1)
        item = catalog["items"][0]
        self.assertEqual(item["id"], "emotion:cheerful1")
        self.assertEqual(item["preview_status"], "ready")
        self.assertTrue(item["audio_available"])


if __name__ == "__main__":
    unittest.main()
