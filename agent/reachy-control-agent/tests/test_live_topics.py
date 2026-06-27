from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi.testclient import TestClient  # noqa: E402
from starlette.websockets import WebSocketDisconnect  # noqa: E402

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent.services.live_topics import LiveTopicState  # noqa: E402


class FakeWebSocket:
    def __init__(self, topics: str) -> None:
        self.query_params = {"topics": topics}


class LiveTopicSubscriptionTests(unittest.TestCase):
    def setUp(self) -> None:
        self.route_runtime = app_module.APP_ROUTE_RUNTIME
        self.original_snapshot_present = "snapshot" in vars(self.route_runtime)
        self.original_snapshot = vars(self.route_runtime).get("snapshot")
        self.original_states_present = "LIVE_TOPIC_STATES" in vars(app_module)
        self.original_states = vars(app_module).get("LIVE_TOPIC_STATES")

    def tearDown(self) -> None:
        if self.original_snapshot_present:
            object.__setattr__(self.route_runtime, "snapshot", self.original_snapshot)
        elif "snapshot" in vars(self.route_runtime):
            delattr(self.route_runtime, "snapshot")
        if self.original_states_present:
            app_module.LIVE_TOPIC_STATES = self.original_states
        elif "LIVE_TOPIC_STATES" in vars(app_module):
            delattr(app_module, "LIVE_TOPIC_STATES")

    def test_live_topics_parse_query_and_stats_alias(self) -> None:
        topics = self.route_runtime.live_topics(FakeWebSocket("robot,stats,unknown,system,processes"))
        self.assertEqual(topics, ["robot", "system", "processes"])

    def test_subscribe_message_replaces_topics_and_ignores_invalid_values(self) -> None:
        self.assertEqual(self.route_runtime.live_subscribe_topics({"subscribe": ["robot", "stats", "bad", 3]}), ["robot", "system"])
        self.assertEqual(self.route_runtime.live_subscribe_topics({"subscribe": ""}), [])
        self.assertIsNone(self.route_runtime.live_subscribe_topics({"topic": "robot"}))

    def test_websocket_runtime_subscribe_uses_topic_collectors_without_full_snapshot(self) -> None:
        calls = {"snapshot": 0, "system": 0, "processes": 0}

        async def fake_snapshot() -> dict[str, Any]:
            calls["snapshot"] += 1
            raise AssertionError("topic live socket should not call full snapshot")

        async def collect_system() -> dict[str, Any]:
            calls["system"] += 1
            return {"cpu": {"percent": calls["system"]}}

        async def collect_processes() -> dict[str, Any]:
            calls["processes"] += 1
            return {"processes": [{"pid": 10, "name": "python"}]}

        object.__setattr__(self.route_runtime, "snapshot", fake_snapshot)
        app_module.LIVE_TOPIC_STATES = {
            "system": LiveTopicState("system", 0.0, collect_system),
            "processes": LiveTopicState("processes", 0.0, collect_processes),
        }

        client = TestClient(app_module.app)
        with client.websocket_connect("/ws/v2/live?topics=system") as websocket:
            initial = websocket.receive_json()
            self.assertEqual(initial["type"], "snapshot")
            self.assertEqual(initial["payload"]["agent"]["ok"], True)
            system_frame = websocket.receive_json()
            self.assertEqual(system_frame["type"], "update")
            self.assertEqual(system_frame["topic"], "system")
            self.assertEqual(calls["snapshot"], 0)
            self.assertEqual(calls["processes"], 0)

            websocket.send_json({"subscribe": ["processes"]})
            process_frame: dict[str, Any] | None = None
            for _ in range(5):
                frame = websocket.receive_json()
                if frame.get("topic") == "processes":
                    process_frame = frame
                    break
            self.assertIsNotNone(process_frame)
            self.assertEqual(process_frame["type"], "update")
            self.assertEqual(calls["snapshot"], 0)
            self.assertGreaterEqual(calls["processes"], 1)

    def test_collector_error_emits_topic_error_without_closing_socket(self) -> None:
        calls = {"snapshot": 0, "media": 0}

        async def fake_snapshot() -> dict[str, Any]:
            calls["snapshot"] += 1
            raise AssertionError("topic live socket should not call full snapshot")

        async def collect_media() -> dict[str, Any]:
            calls["media"] += 1
            raise RuntimeError("media unavailable")

        async def collect_system() -> dict[str, Any]:
            return {"cpu": {"percent": 1}}

        object.__setattr__(self.route_runtime, "snapshot", fake_snapshot)
        app_module.LIVE_TOPIC_STATES = {
            "media": LiveTopicState("media", 0.0, collect_media),
            "system": LiveTopicState("system", 0.0, collect_system),
        }

        client = TestClient(app_module.app)
        with client.websocket_connect("/ws/v2/live?topics=media") as websocket:
            self.assertEqual(websocket.receive_json()["type"], "snapshot")
            frame = websocket.receive_json()
            self.assertEqual(frame["type"], "error")
            self.assertEqual(frame["topic"], "media")
            self.assertIn("media unavailable", frame["payload"]["error"])
            websocket.send_json({"subscribe": ["system"]})
            self.assertEqual(websocket.receive_json()["topic"], "system")
            self.assertEqual(calls["snapshot"], 0)

    def test_v2_live_websocket_reuses_topic_collectors(self) -> None:
        calls = {"snapshot": 0, "robot": 0}

        async def fake_snapshot() -> dict[str, Any]:
            calls["snapshot"] += 1
            raise AssertionError("topic live socket should not call full snapshot")

        async def collect_robot() -> dict[str, Any]:
            calls["robot"] += 1
            return {"mode": "active"}

        object.__setattr__(self.route_runtime, "snapshot", fake_snapshot)
        app_module.LIVE_TOPIC_STATES = {
            "robot": LiveTopicState("robot", 0.0, collect_robot),
        }

        client = TestClient(app_module.app)
        with client.websocket_connect("/ws/v2/live?topics=robot") as websocket:
            self.assertEqual(websocket.receive_json()["type"], "snapshot")
            frame = websocket.receive_json()
            self.assertEqual(frame["type"], "update")
            self.assertEqual(frame["topic"], "robot")
            self.assertEqual(calls["snapshot"], 0)
            self.assertGreaterEqual(calls["robot"], 1)

    def test_legacy_live_websocket_alias_is_retired(self) -> None:
        client = TestClient(app_module.app)
        with self.assertRaises(WebSocketDisconnect):
            with client.websocket_connect("/ws/live?topics=system"):
                pass


if __name__ == "__main__":
    unittest.main()
