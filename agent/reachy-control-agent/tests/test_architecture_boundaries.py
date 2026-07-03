from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "reachy_control_agent"
sys.path.insert(0, str(ROOT))


def python_files(root: Path) -> list[Path]:
    return sorted(path for path in root.rglob("*.py") if "__pycache__" not in path.parts)


ALLOWED_ROOT_APP_SUPPORT_FILES = {
    "app_factory.py",
    "app_route_runtime.py",
    "app_route_runtime_catalog.py",
    "app_route_runtime_commands.py",
    "app_route_runtime_core.py",
    "app_route_runtime_live.py",
    "app_route_runtime_look.py",
    "app_route_runtime_metrics.py",
    "app_route_runtime_moves.py",
    "app_route_runtime_patch.py",
    "app_route_runtime_resources.py",
    "app_route_runtime_state.py",
    "app_route_runtime_system.py",
    "app_runtime.py",
    "app_runtime_config.py",
    "app_system_metrics.py",
    "app_wiring.py",
}


class ArchitectureBoundaryTests(unittest.TestCase):
    def test_app_entrypoint_does_not_bind_routes_directly(self) -> None:
        source = (PACKAGE / "app.py").read_text(encoding="utf-8")

        self.assertNotIn("@app.", source)
        self.assertNotIn("@router.", source)
        self.assertNotIn("include_router(", source)
        self.assertIn("def create_app()", source)

    def test_schemas_do_not_import_runtime_layers(self) -> None:
        forbidden = (
            "reachy_control_agent.services",
            "reachy_control_agent.routers",
            "reachy_control_agent.clients",
            "from ..services",
            "from ..routers",
            "from ..clients",
            "from ..app_",
            "import ..app_",
        )
        offenders: list[str] = []
        for path in python_files(PACKAGE / "schemas"):
            source = path.read_text(encoding="utf-8")
            if any(token in source for token in forbidden):
                offenders.append(path.relative_to(ROOT).as_posix())

        self.assertEqual(offenders, [])

    def test_routers_do_not_import_app_facades_or_clients_directly(self) -> None:
        forbidden = (
            "from ..app_",
            "import ..app_",
            "from ..clients",
            "import ..clients",
            "from ..bluetooth_audio",
            "from ..media_library import MediaLibraryService",
        )
        offenders: list[str] = []
        for path in python_files(PACKAGE / "routers"):
            source = path.read_text(encoding="utf-8")
            if any(token in source for token in forbidden):
                offenders.append(path.relative_to(ROOT).as_posix())

        self.assertEqual(offenders, [])

    def test_retired_backend_compatibility_buckets_stay_removed(self) -> None:
        retired = [
            "app_compat.py",
            "app_legacy_exports.py",
            "app_catalog_facade.py",
            "app_camera_facade.py",
            "app_core_facade.py",
            "app_core_runtime_facade.py",
            "app_command_actions_facade.py",
            "app_command_dispatch_facade.py",
            "app_commands_facade.py",
            "app_health_facade.py",
            "app_live_topics_facade.py",
            "app_live_facade.py",
            "app_look_runtime_facade.py",
            "app_look_static_facade.py",
            "app_look_facade.py",
            "app_move_catalog.py",
            "app_move_catalog_format_facade.py",
            "app_move_catalog_metadata_facade.py",
            "app_move_catalog_resources_facade.py",
            "app_resources_camera_facade.py",
            "app_resources_facade.py",
            "app_resources_model_facade.py",
            "app_resources_moves_facade.py",
            "app_robot_state_facade.py",
            "app_snapshot_facade.py",
            "app_webrtc_facade.py",
            "bluetooth_mixer.py",
            "media_library.py",
            "services/commands.py",
            "services/look.py",
            "services/moves.py",
            "services/snapshot.py",
            "services/system_metrics.py",
            "routers/bluetooth_audio.py",
            "routers/resources.py",
        ]
        present = [path for path in retired if (PACKAGE / path).exists()]

        self.assertEqual(present, [])

    def test_runtime_source_does_not_reintroduce_legacy_control_agent_routes(self) -> None:
        legacy_markers = (
            '"/api/v1',
            "'/api/v1",
            '"/ws/live',
            "'/ws/live",
            '"/ws/daemon-webrtc',
            "'/ws/daemon-webrtc",
        )
        offenders: list[str] = []
        for path in python_files(PACKAGE):
            source = path.read_text(encoding="utf-8")
            matched = [marker for marker in legacy_markers if marker in source]
            if path.name == "netdata.py":
                matched = [marker for marker in matched if "/api/v1" not in marker]
            if matched:
                offenders.append(f"{path.relative_to(ROOT).as_posix()} -> {', '.join(matched)}")

        self.assertEqual(offenders, [])

    def test_root_app_support_files_do_not_keep_spreading(self) -> None:
        actual = {path.name for path in PACKAGE.glob("app_*.py")}
        unexpected = sorted(actual - ALLOWED_ROOT_APP_SUPPORT_FILES)
        missing = sorted(ALLOWED_ROOT_APP_SUPPORT_FILES - actual)

        self.assertEqual(unexpected, [])
        self.assertEqual(missing, [])


if __name__ == "__main__":
    unittest.main()
