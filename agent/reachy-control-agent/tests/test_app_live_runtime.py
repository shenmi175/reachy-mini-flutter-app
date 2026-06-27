from __future__ import annotations

import asyncio
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent.app_route_runtime import ControlAgentRouteRuntime  # noqa: E402
from reachy_control_agent.app_runtime import create_runtime_state  # noqa: E402
from reachy_control_agent.services.live_topics import LiveTopicState  # noqa: E402
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


async def collect_system() -> dict[str, Any]:
    return {"cpu": {"percent": 12}}


class FakeWebSocket:
    def __init__(self, topics: str) -> None:
        self.query_params = {"topics": topics}


class AppLiveOwnerTests(unittest.TestCase):
    def make_runtime(self) -> ControlAgentRouteRuntime:
        patch_module = SimpleNamespace(
            __version__="test-version",
            DAEMON_URL="http://192.168.2.10:8000",
            DAEMON_WEBRTC_URL="",
            LIVE_TOPIC_ALIASES={"stats": "system"},
            LIVE_TOPIC_STATES={"system": LiveTopicState("system", 0.1, collect_system)},
        )
        return ControlAgentRouteRuntime(version="test-version", state=create_runtime_state(), patch_module=patch_module)  # type: ignore[arg-type]

    def test_live_topic_state_type_is_service_owned(self) -> None:
        runtime = self.make_runtime()

        self.assertIsInstance(runtime.LIVE_TOPIC_STATES["system"], LiveTopicState)

    def test_normalize_uses_runtime_topic_states_and_aliases(self) -> None:
        runtime = self.make_runtime()

        self.assertEqual(runtime.normalize_live_topic("stats"), "system")
        self.assertEqual(runtime.normalize_live_topics(["system", "stats", "bad"]), ["system"])
        self.assertEqual(runtime.live_subscribe_topics({"subscribe": "stats,bad"}), ["system"])

    def test_snapshot_and_daemon_webrtc_use_runtime_metadata(self) -> None:
        runtime = self.make_runtime()

        self.assertEqual(runtime.live_initial_snapshot({"system"})["agent"]["version"], "test-version")
        self.assertEqual(runtime.daemon_webrtc_url(), "ws://192.168.2.10:8443")

    def test_live_topic_helpers_are_retired_from_app_module_lazy_exports(self) -> None:
        assert_app_module_names_absent(
            self,
            (
                "live_error_message",
                "normalize_live_topic",
                "normalize_live_topics",
                "live_subscribe_topics",
                "collect_live_topic",
                "live_initial_snapshot",
                "ws_live",
                "live_topics",
                "live_topic_payload",
            ),
        )

    def test_daemon_webrtc_helpers_are_retired_from_app_module_lazy_exports(self) -> None:
        assert_app_module_names_absent(self, ("ws_daemon_webrtc", "daemon_webrtc_url"))

    def test_route_runtime_live_helpers_keep_owner_signatures(self) -> None:
        original_version = app_module.__version__
        config_originals = {
            name: (name in vars(app_module), vars(app_module).get(name))
            for name in ("DAEMON_URL", "DAEMON_WEBRTC_URL", "LIVE_TOPIC_ALIASES", "LIVE_TOPIC_COLLECT_TIMEOUT_SECONDS")
        }
        original_states_present = "LIVE_TOPIC_STATES" in vars(app_module)
        original_states = vars(app_module).get("LIVE_TOPIC_STATES")
        runtime = app_module.APP_ROUTE_RUNTIME

        async def collect_runtime_system() -> dict[str, Any]:
            return {"runtime": True}

        try:
            app_module.__version__ = "live-owner-test"
            app_module.DAEMON_URL = "http://192.168.2.10:8000"
            app_module.DAEMON_WEBRTC_URL = ""
            app_module.LIVE_TOPIC_STATES = {"system": LiveTopicState("system", 0.1, collect_runtime_system)}
            app_module.LIVE_TOPIC_ALIASES = {"stats": "system"}
            app_module.LIVE_TOPIC_COLLECT_TIMEOUT_SECONDS = 1.0

            self.assertEqual(runtime.live_error_message({"detail": "offline"}), "offline")
            self.assertEqual(runtime.normalize_live_topic("stats"), "system")
            self.assertEqual(runtime.normalize_live_topics(["stats", "bad"]), ["system"])
            self.assertEqual(runtime.live_subscribe_topics({"subscribe": "stats,bad"}), ["system"])
            self.assertEqual(runtime.live_topics(FakeWebSocket("stats,bad")), ["system"])
            self.assertEqual(runtime.live_initial_snapshot({"system"})["agent"]["version"], "live-owner-test")
            self.assertEqual(app_module.APP_ROUTE_RUNTIME.daemon_webrtc_url(), "ws://192.168.2.10:8443")
            self.assertEqual(runtime.live_topic_payload({"system": {"runtime": True}}, "stats"), {"runtime": True})
            self.assertTrue(callable(runtime.ws_live))

            payload, _timestamp, error = asyncio.run(runtime.collect_live_topic("system"))
            self.assertEqual(payload, {"runtime": True})
            self.assertIsNone(error)
        finally:
            app_module.__version__ = original_version
            if original_states_present:
                app_module.LIVE_TOPIC_STATES = original_states
            elif "LIVE_TOPIC_STATES" in vars(app_module):
                delattr(app_module, "LIVE_TOPIC_STATES")
            for name, (was_present, original) in config_originals.items():
                if was_present:
                    setattr(app_module, name, original)
                elif name in vars(app_module):
                    delattr(app_module, name)


if __name__ == "__main__":
    unittest.main()
