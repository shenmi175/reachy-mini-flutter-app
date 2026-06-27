from __future__ import annotations

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent import app_route_runtime_moves  # noqa: E402
from reachy_control_agent.app_route_runtime_moves import MoveCatalogRouteRuntimeMixin  # noqa: E402
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


class MoveRuntime(MoveCatalogRouteRuntimeMixin):
    def __init__(self) -> None:
        self.EMOTION_DATASET = "emotion/a"
        self.DANCE_DATASET = "dance/a"
        self.REFERENCE_MOVE_COUNTS = {"emotion": 1, "dance": 2}
        self.MOVE_DATASET_ROOTS = [Path("root-a")]
        self.SIM_MOTION_ROOTS = [Path("sim-a")]
        self.URDF_ROOTS = [Path("urdf-a")]
        self.MOVE_CATALOG_CACHE = None


class AppMoveCatalogOwnerTests(unittest.TestCase):
    def test_settings_read_current_runtime_roots(self) -> None:
        runtime = MoveRuntime()

        first = runtime.move_catalog_settings()
        self.assertEqual(first.dataset_roots, [Path("root-a")])

        runtime.MOVE_DATASET_ROOTS = [Path("root-b")]
        runtime.SIM_MOTION_ROOTS = [Path("sim-b")]
        runtime.URDF_ROOTS = [Path("urdf-b")]
        second = runtime.move_catalog_settings()
        self.assertEqual(second.dataset_roots, [Path("root-b")])
        self.assertEqual(second.sim_motion_roots, [Path("sim-b")])
        self.assertEqual(second.urdf_roots, [Path("urdf-b")])

    def test_metadata_cache_lives_on_runtime_owner(self) -> None:
        runtime = MoveRuntime()

        with patch.object(app_route_runtime_moves, "build_move_catalog_metadata_from_service", return_value={"items": [{"id": "emotion:test"}]}) as build:
            first = runtime.move_catalog_metadata()
            second = runtime.move_catalog_metadata()

        self.assertIs(first, second)
        self.assertIs(runtime.MOVE_CATALOG_CACHE, first)
        build.assert_called_once()

    def test_move_catalog_helpers_are_retired_from_app_module_legacy_exports(self) -> None:
        assert_app_module_names_absent(
            self,
            (
                "move_catalog",
                "move_catalog_settings",
                "discover_recorded_moves",
                "move_catalog_metadata",
                "build_move_catalog_metadata",
                "move_item_from_dataset_json",
                "merge_sim_motion",
            ),
        )

    def test_resource_helpers_live_on_move_catalog_resource_owner(self) -> None:
        runtime = MoveRuntime()
        child = runtime.safe_child_path(Path("root").resolve(), "robot.urdf")

        self.assertTrue(str(child).endswith("robot.urdf"))
        self.assertEqual(runtime.validate_move_name("hello_world"), "hello_world")
        self.assertEqual(runtime.dataset_for_category("emotion"), "emotion/a")

    def test_format_helpers_live_on_move_catalog_format_owner(self) -> None:
        runtime = MoveRuntime()
        runtime.REFERENCE_MOVE_COUNTS = {"emotion": 3, "dance": 2}

        stats = runtime.move_catalog_stats(
            [
                {"category": "emotion", "audio_available": True, "sim_preview_available": True},
                {"category": "dance", "audio_available": False, "sim_preview_available": True},
            ],
        )

        self.assertEqual(runtime.humanize_move_name("hello_world"), "Hello World")
        self.assertEqual(runtime.categorize_move("cheerful_success", "emotion"), "happy")
        self.assertEqual(runtime.move_category_rank("dance"), 1)
        self.assertEqual(runtime.motion_duration_seconds({"time": [0, "2.25"]}), 2.25)
        self.assertEqual(
            runtime.move_tags("emotion", "happy", True, True),
            ["3d-preview", "audio", "emotion", "happy"],
        )
        self.assertEqual(stats["total"], 2)
        self.assertEqual(
            runtime.move_catalog_notes(stats),
            [
                "Live emotion count is 1; Hello World reference says 3.",
                "Live dance count is 1; Hello World reference says 2.",
            ],
        )

    def test_route_runtime_move_catalog_methods_keep_old_signatures(self) -> None:
        config_originals = {
            name: (name in vars(app_module), vars(app_module).get(name))
            for name in ("MOVE_DATASET_ROOTS", "SIM_MOTION_ROOTS", "URDF_ROOTS")
        }
        original_cache_present = "MOVE_CATALOG_CACHE" in vars(app_module)
        original_cache = vars(app_module).get("MOVE_CATALOG_CACHE")

        try:
            app_module.MOVE_DATASET_ROOTS = [Path("owner-root")]
            app_module.SIM_MOTION_ROOTS = [Path("owner-sim")]
            app_module.URDF_ROOTS = [Path("owner-urdf")]
            app_module.MOVE_CATALOG_CACHE = {"items": [], "stats": {"total": 0}}

            settings = app_module.APP_ROUTE_RUNTIME.move_catalog_settings()
            metadata = app_module.APP_ROUTE_RUNTIME.move_catalog_metadata()

            self.assertEqual(settings.dataset_roots, [Path("owner-root")])
            self.assertIs(metadata, app_module.APP_ROUTE_RUNTIME.MOVE_CATALOG_CACHE)
        finally:
            if original_cache_present:
                app_module.MOVE_CATALOG_CACHE = original_cache
            elif "MOVE_CATALOG_CACHE" in vars(app_module):
                delattr(app_module, "MOVE_CATALOG_CACHE")
            for name, (was_present, original) in config_originals.items():
                if was_present:
                    setattr(app_module, name, original)
                elif name in vars(app_module):
                    delattr(app_module, name)


if __name__ == "__main__":
    unittest.main()
