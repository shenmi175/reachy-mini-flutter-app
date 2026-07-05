from __future__ import annotations

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent import config  # noqa: E402
from reachy_control_agent.app_runtime import create_runtime_state  # noqa: E402
from reachy_control_agent.services.live_topics import LiveTopicState  # noqa: E402
from reachy_control_agent.services.look_model import LookRuntime, LookSettings  # noqa: E402
from reachy_control_agent.services.look_static import look_mode_target  # noqa: E402
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


class AppRuntimeTests(unittest.TestCase):
    def test_runtime_state_builds_default_services(self) -> None:
        state = create_runtime_state()

        self.assertIsNone(state.move_catalog_cache)
        self.assertIsInstance(state.app_catalog_cache, dict)
        self.assertIsNotNone(state.bluetooth_audio)
        self.assertIsNotNone(state.media_library)
        self.assertIsNotNone(state.operation_manager)
        self.assertIsNotNone(state.resource_locks)
        self.assertIsNotNone(state.system_metrics_runtime)
        self.assertIsNotNone(state.look_runtime)
        self.assertIsNotNone(state.look_settings)
        self.assertIsInstance(state.look_runtime, LookRuntime)
        self.assertIsInstance(state.look_settings, LookSettings)
        self.assertIsNone(state.live_topic_states)

    def test_route_runtime_owns_default_runtime_state(self) -> None:
        runtime = app_module.APP_ROUTE_RUNTIME

        self.assertIs(runtime.bluetooth_audio, runtime.APP_RUNTIME_STATE.bluetooth_audio)
        self.assertIs(runtime.media_library, runtime.APP_RUNTIME_STATE.media_library)
        self.assertIs(runtime.operation_manager, runtime.APP_RUNTIME_STATE.operation_manager)
        self.assertIs(runtime.resource_locks, runtime.APP_RUNTIME_STATE.resource_locks)
        self.assertIs(runtime.SYSTEM_METRICS_RUNTIME, runtime.APP_RUNTIME_STATE.system_metrics_runtime)
        self.assertIs(runtime.LOOK_RUNTIME, runtime.APP_RUNTIME_STATE.look_runtime)
        self.assertIs(runtime.LOOK_SETTINGS, runtime.APP_RUNTIME_STATE.look_settings)

    def test_route_runtime_can_still_read_patch_module_runtime_overrides(self) -> None:
        sentinel = object()
        original_present = "media_library" in vars(app_module)
        original = vars(app_module).get("media_library")

        try:
            app_module.media_library = sentinel
            self.assertIs(app_module.APP_ROUTE_RUNTIME.media_library, sentinel)
        finally:
            if original_present:
                app_module.media_library = original
            elif "media_library" in vars(app_module):
                delattr(app_module, "media_library")

    def test_app_config_exports_are_not_app_module_lazy_exports(self) -> None:
        self.assertIn("DAEMON_URL", config.config_export_names())
        self.assertEqual(app_module.APP_ROUTE_RUNTIME.DAEMON_URL, config.DAEMON_URL)
        assert_app_module_names_absent(self, ("DAEMON_URL",))

    def test_app_route_runtime_can_still_receive_patch_module_config_overrides(self) -> None:
        original_present = "MOVE_DATASET_ROOTS" in vars(app_module)
        original = vars(app_module).get("MOVE_DATASET_ROOTS")
        patched = [Path("patched-root")]

        try:
            app_module.MOVE_DATASET_ROOTS = patched
            self.assertIs(app_module.APP_ROUTE_RUNTIME.MOVE_DATASET_ROOTS, patched)
        finally:
            if original_present:
                app_module.MOVE_DATASET_ROOTS = original
            elif "MOVE_DATASET_ROOTS" in vars(app_module):
                delattr(app_module, "MOVE_DATASET_ROOTS")

    def test_daemon_client_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, ("get_json", "post_json", "get_json_from_client", "post_json_from_client"))

    def test_resource_route_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, ("cameras", "camera_stream", "moves", "move_sim", "move_audio", "model_urdf"))

    def test_core_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, ("camera_catalog", "first_resolution", "normalize_robot", "health", "diagnostic_payload", "snapshot"))

    def test_system_metric_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, (
            "network_addresses",
            "wireless_signal_percent",
            "network_metrics",
            "system_metrics",
            "disk_metrics",
            "top_processes",
            "cpu_temp",
        ))

    def test_app_catalog_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, ("app_catalog", "app_catalog_meta", "app_catalog_error_message"))

    def test_daemon_webrtc_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, ("ws_daemon_webrtc", "daemon_webrtc_url"))

    def test_command_dispatch_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, (
            "run_command",
            "route_run_command",
            "command_action_dependencies",
            "deep_standby",
            "apply_sleep_policy",
            "resume_robot",
            "stop_running_moves",
            "current_app_name",
            "stop_processes_by_pattern",
        ))

    def test_core_runtime_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, ("runtime_mode", "reject_deep_standby"))

    def test_live_topic_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, (
            "live_error_message",
            "normalize_live_topic",
            "normalize_live_topics",
            "live_subscribe_topics",
            "collect_live_topic",
            "live_initial_snapshot",
            "ws_live",
            "live_topics",
            "live_topic_payload",
        ))

    def test_move_catalog_format_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, (
            "motion_duration_seconds",
            "categorize_move",
            "move_tags",
            "move_catalog_stats",
            "move_catalog_notes",
            "humanize_move_name",
            "move_category_rank",
        ))

    def test_move_catalog_resource_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, (
            "dataset_snapshot_dir",
            "load_move_simulation",
            "find_sim_motion_path",
            "move_audio_path",
            "move_dataset_json_path",
            "model_urdf_root",
            "safe_child_path",
            "validate_move_name",
            "read_json_object",
            "dataset_for_category",
        ))

    def test_move_catalog_metadata_helper_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, (
            "move_catalog",
            "move_catalog_settings",
            "discover_recorded_moves",
            "move_catalog_metadata",
            "build_move_catalog_metadata",
            "move_item_from_dataset_json",
            "merge_sim_motion",
        ))

    def test_app_look_and_live_static_legacy_symbols_are_retired(self) -> None:
        assert_app_module_names_absent(self, (
            "LookRuntime",
            "LookSettings",
            "build_look_settings",
            "look_mode_target",
            "look_status_payload",
            "send_look_target",
            "look_modes_payload",
            "LiveTopicState",
        ))

        self.assertIs(LookRuntime, type(app_module.APP_ROUTE_RUNTIME.APP_RUNTIME_STATE.look_runtime))
        self.assertIs(LookSettings, type(app_module.APP_ROUTE_RUNTIME.APP_RUNTIME_STATE.look_settings))
        self.assertIs(app_module.APP_ROUTE_RUNTIME.LiveTopicState, LiveTopicState)
        self.assertTrue(callable(look_mode_target))

    def test_runtime_state_exports_are_retired_from_app_module(self) -> None:
        assert_app_module_names_absent(self, (
            "APP_RUNTIME_STATE",
            "LIVE_TOPIC_STATES",
            "MOVE_CATALOG_CACHE",
            "APP_CATALOG_CACHE",
            "bluetooth_audio",
            "media_library",
            "SYSTEM_METRICS_RUNTIME",
            "LOOK_RUNTIME",
            "LOOK_SETTINGS",
        ))

    def test_app_module_explicit_asyncio_patch_can_still_override_sleep(self) -> None:
        original_asyncio_present = "asyncio" in vars(app_module)
        original_asyncio = vars(app_module).get("asyncio")

        async def fake_sleep(_seconds: float) -> None:
            return None

        try:
            app_module.asyncio = SimpleNamespace(sleep=fake_sleep)
            deps = app_module.APP_ROUTE_RUNTIME.command_action_dependencies()
            self.assertIs(deps.sleep, fake_sleep)
        finally:
            if original_asyncio_present:
                app_module.asyncio = original_asyncio
            elif "asyncio" in vars(app_module):
                delattr(app_module, "asyncio")


if __name__ == "__main__":
    unittest.main()
