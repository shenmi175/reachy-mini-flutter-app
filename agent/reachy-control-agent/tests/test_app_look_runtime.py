from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent import app_route_runtime_look  # noqa: E402
from reachy_control_agent.app_route_runtime_look import LookRouteRuntimeMixin  # noqa: E402
from reachy_control_agent.services.look_model import LookRuntime, LookSettings  # noqa: E402
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


async def _runtime_mode() -> str:
    return "active"


def _error_message(value: Any) -> str:
    return str(value)


class LookRuntimeOwner(LookRouteRuntimeMixin):
    def __init__(self) -> None:
        self.DAEMON_URL = "http://custom-daemon"
        self.LOOK_RUNTIME = LookRuntime()
        self.LOOK_SETTINGS = LookSettings(
            target_limits={"yaw": (-0.7, 0.7), "pitch": (-0.5, 0.5), "roll": (-0.55, 0.55), "bodyYaw": (-0.6, 0.6), "antenna": (-0.9, 0.9)},
            mode_hz=4.0,
            state_query="/api/custom/look-state",
            mode_ids=("sway",),
            timeout=1.0,
        )
        self.TIMEOUT = 1.0
        self.get_json = None
        self.post_json = None
        self.runtime_mode = _runtime_mode
        self.live_error_message = _error_message


class AppLookOwnerTests(unittest.IsolatedAsyncioTestCase):
    def make_runtime(self) -> LookRuntimeOwner:
        return LookRuntimeOwner()

    def test_look_helpers_are_retired_from_app_module_legacy_exports(self) -> None:
        assert_app_module_names_absent(
            self,
            (
                "LookSettings",
                "LookRuntime",
                "build_look_settings",
                "clamp_float",
                "clamp_look_target",
                "look_daemon_payload",
                "look_error",
                "look_mode_target",
                "look_modes_catalog",
                "look_pose_from_state",
                "look_target_from_mapping",
                "look_target_from_request",
                "neutral_look_target",
                "normalize_look_state",
                "now_ms",
                "read_antenna_scalar",
                "read_body_yaw",
                "look_status_payload",
                "require_look_ready",
                "record_look_success",
                "send_look_target",
                "look_mode_loop",
                "stop_look_mode",
                "start_look_mode",
                "look_target_command",
                "look_neutral_command",
                "look_modes_payload",
            ),
        )

    def test_request_adapter_accepts_model_dump_and_clamps(self) -> None:
        class Request:
            def model_dump(self) -> dict[str, Any]:
                return {"yaw": 3, "pitch": -3, "roll": 2, "bodyYaw": 2, "antenna": 2}

        target = app_route_runtime_look.look_target_from_request_payload(Request())

        self.assertEqual(target["yaw"], 0.7)
        self.assertEqual(target["pitch"], -0.5)
        self.assertEqual(target["roll"], 0.55)
        self.assertEqual(target["bodyYaw"], 0.6)
        self.assertEqual(target["antenna"], 0.9)

    def test_modes_payload_reads_current_runtime_state(self) -> None:
        runtime = self.make_runtime()
        runtime.LOOK_RUNTIME.active_mode = "sway"

        payload = runtime.look_modes_payload()

        self.assertEqual(payload["activeMode"], "sway")
        self.assertIs(payload["limits"], runtime.LOOK_SETTINGS.target_limits)
        self.assertIn("sway", [mode["id"] for mode in payload["modes"]])

    async def test_status_payload_uses_runtime_look_settings(self) -> None:
        runtime = self.make_runtime()
        seen_urls: list[str] = []

        async def get_json(_client: Any, url: str) -> tuple[bool, Any]:
            seen_urls.append(url)
            return True, {"control_mode": "enabled"}

        runtime.get_json = get_json

        payload = await runtime.look_status_payload(object())  # type: ignore[arg-type]

        self.assertEqual(seen_urls, ["http://custom-daemon/api/custom/look-state"])
        self.assertEqual(payload["rateHz"], 4.0)
        self.assertIs(payload["limits"], runtime.LOOK_SETTINGS.target_limits)

    async def test_send_target_reads_current_runtime_callbacks(self) -> None:
        runtime = self.make_runtime()
        posted: list[tuple[str, Any]] = []

        async def get_json(_client: Any, url: str) -> tuple[bool, Any]:
            self.assertTrue(url.startswith(runtime.DAEMON_URL))
            self.assertIn("/api/custom/look-state", url)
            return True, {"control_mode": "enabled"}

        async def post_json(_client: Any, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            posted.append((url, payload))
            return True, {"accepted": True}

        runtime.get_json = get_json
        runtime.post_json = post_json

        response = await runtime.send_look_target(
            object(),  # type: ignore[arg-type]
            {"yaw": 0.2, "pitch": 0.0, "roll": 0.0, "bodyYaw": 0.1, "antenna": 0.3},
            "unit",
        )

        self.assertTrue(response["ok"])
        self.assertEqual(runtime.LOOK_RUNTIME.sent_count, 1)
        self.assertEqual(runtime.LOOK_RUNTIME.last_source, "unit")
        self.assertEqual(len(posted), 1)
        self.assertTrue(posted[0][0].startswith(runtime.DAEMON_URL))
        self.assertTrue(posted[0][0].endswith("/api/move/set_target"))
        self.assertEqual(posted[0][1]["target_body_yaw"], 0.1)
        self.assertEqual(posted[0][1]["target_antennas"], [0.3, -0.3])

    async def test_route_runtime_look_methods_keep_old_signatures(self) -> None:
        original_daemon_url_present = "DAEMON_URL" in vars(app_module)
        original_daemon_url = vars(app_module).get("DAEMON_URL")
        original_look_runtime_present = "LOOK_RUNTIME" in vars(app_module)
        original_look_runtime = vars(app_module).get("LOOK_RUNTIME")
        original_look_settings_present = "LOOK_SETTINGS" in vars(app_module)
        original_look_settings = getattr(app_module, "LOOK_SETTINGS", None)
        original_get_json_present = "get_json" in vars(app_module)
        original_get_json = vars(app_module).get("get_json")
        original_post_json_present = "post_json" in vars(app_module)
        original_post_json = vars(app_module).get("post_json")
        original_runtime_mode_present = "runtime_mode" in vars(app_module)
        original_runtime_mode = vars(app_module).get("runtime_mode")
        original_live_error_message_present = "live_error_message" in vars(app_module)
        original_live_error_message = vars(app_module).get("live_error_message")
        posted: list[tuple[str, Any]] = []

        class Request:
            def model_dump(self) -> dict[str, Any]:
                return {"yaw": 0.2, "pitch": 0, "roll": 0, "bodyYaw": 0.1, "antenna": 0.3}

        async def get_json(_client: Any, url: str) -> tuple[bool, Any]:
            self.assertTrue(url.startswith("http://daemon"))
            return True, {"control_mode": "enabled"}

        async def post_json(_client: Any, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            posted.append((url, payload))
            return True, {"accepted": True}

        try:
            app_module.DAEMON_URL = "http://daemon"
            app_module.LOOK_RUNTIME = LookRuntime()
            app_module.LOOK_SETTINGS = LookSettings(
                target_limits={"yaw": (-0.7, 0.7), "pitch": (-0.5, 0.5), "roll": (-0.55, 0.55), "bodyYaw": (-0.6, 0.6), "antenna": (-0.9, 0.9)},
                mode_hz=4.0,
                state_query="/api/state/full",
                mode_ids=("sway",),
                timeout=1.0,
            )
            app_module.get_json = get_json  # type: ignore[assignment]
            app_module.post_json = post_json  # type: ignore[assignment]
            app_module.runtime_mode = _runtime_mode  # type: ignore[assignment]
            app_module.live_error_message = _error_message  # type: ignore[assignment]

            runtime = app_module.APP_ROUTE_RUNTIME
            target = runtime.look_target_from_request(Request())
            self.assertEqual(target["yaw"], 0.2)
            status = await runtime.look_status_payload(object())  # type: ignore[arg-type]
            self.assertTrue(status["available"])
            runtime.record_look_success(target, "unit")
            self.assertEqual(app_module.LOOK_RUNTIME.last_source, "unit")
            response = await runtime.send_look_target(object(), target, "manual")  # type: ignore[arg-type]
            self.assertTrue(response["ok"])
            stopped = await runtime.stop_look_mode("test")
            self.assertEqual(stopped["reason"], "test")
            modes = runtime.look_modes_payload()
            self.assertIn("sway", [mode["id"] for mode in modes["modes"]])
            self.assertTrue(callable(runtime.look_mode_loop))
            self.assertTrue(callable(runtime.start_look_mode))
            self.assertTrue(callable(runtime.look_target_command))
            self.assertTrue(callable(runtime.look_neutral_command))
            self.assertEqual(len(posted), 1)
        finally:
            if original_daemon_url_present:
                app_module.DAEMON_URL = original_daemon_url
            elif "DAEMON_URL" in vars(app_module):
                delattr(app_module, "DAEMON_URL")
            if original_look_runtime_present:
                app_module.LOOK_RUNTIME = original_look_runtime
            elif "LOOK_RUNTIME" in vars(app_module):
                delattr(app_module, "LOOK_RUNTIME")
            if original_look_settings_present:
                app_module.LOOK_SETTINGS = original_look_settings
            elif "LOOK_SETTINGS" in vars(app_module):
                delattr(app_module, "LOOK_SETTINGS")
            if original_get_json_present:
                app_module.get_json = original_get_json
            elif "get_json" in vars(app_module):
                delattr(app_module, "get_json")
            if original_post_json_present:
                app_module.post_json = original_post_json
            elif "post_json" in vars(app_module):
                delattr(app_module, "post_json")
            if original_runtime_mode_present:
                app_module.runtime_mode = original_runtime_mode
            elif "runtime_mode" in vars(app_module):
                delattr(app_module, "runtime_mode")
            if original_live_error_message_present:
                app_module.live_error_message = original_live_error_message
            elif "live_error_message" in vars(app_module):
                delattr(app_module, "live_error_message")


if __name__ == "__main__":
    unittest.main()
