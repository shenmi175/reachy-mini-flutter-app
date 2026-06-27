from __future__ import annotations

import importlib
import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services import look_model, look_runtime, look_static  # noqa: E402


async def _runtime_mode() -> str:
    return "active"


def _error_message(value: Any) -> str:
    return f"error:{value}"


class LookOwnerServiceTests(unittest.IsolatedAsyncioTestCase):
    def test_owner_modules_expose_separate_model_static_and_runtime_contracts(self) -> None:
        self.assertTrue(hasattr(look_model, "LookSettings"))
        self.assertTrue(hasattr(look_model, "LookRuntime"))
        self.assertTrue(hasattr(look_static, "look_mode_target"))
        self.assertTrue(hasattr(look_static, "normalize_look_state"))
        self.assertTrue(hasattr(look_runtime, "look_status_payload"))
        self.assertTrue(hasattr(look_runtime, "send_look_target"))
        self.assertFalse(hasattr(look_model, "send_look_target"))
        with self.assertRaises(ModuleNotFoundError):
            importlib.import_module("reachy_control_agent.services.look")

    def test_static_owner_normalizes_daemon_state(self) -> None:
        state = look_static.normalize_look_state(
            {
                "control_mode": "enabled",
                "head_pose": {"yaw": 0.1, "pitch": -0.2, "roll": 0.3},
                "body_yaw": {"bodyYaw": 0.4},
                "antennas_position": [0.6, -0.2],
                "target_head_pose": {"yaw": -0.1, "pitch": 0.2, "roll": -0.3},
                "target_body_yaw": -0.4,
                "target_antennas": [0.5, -0.1],
                "timestamp": 123,
            }
        )

        self.assertEqual(state["controlMode"], "enabled")
        self.assertEqual(state["present"]["yaw"], 0.1)
        self.assertEqual(state["present"]["bodyYaw"], 0.4)
        self.assertAlmostEqual(state["present"]["antenna"], 0.4)
        self.assertEqual(state["daemonTarget"]["pitch"], 0.2)
        self.assertEqual(state["daemonTarget"]["bodyYaw"], -0.4)
        self.assertAlmostEqual(state["daemonTarget"]["antenna"], 0.3)
        self.assertEqual(state["timestamp"], 123)

    async def test_runtime_owner_sends_target_through_daemon_client(self) -> None:
        runtime = look_model.LookRuntime()
        seen_get_urls: list[str] = []
        posted: list[tuple[str, Any]] = []

        async def get_json(_client: Any, url: str) -> tuple[bool, Any]:
            seen_get_urls.append(url)
            return True, {"control_mode": "enabled"}

        async def post_json(_client: Any, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            posted.append((url, payload))
            return True, {"accepted": True}

        settings = look_model.LookSettings(state_query="/api/custom/look-state", timeout=1.0)
        target = look_static.look_target_from_mapping(
            {"yaw": 0.2, "pitch": -0.1, "roll": 0.0, "bodyYaw": 0.15, "antenna": 0.25},
            settings,
        )

        response = await look_runtime.send_look_target(
            object(),  # type: ignore[arg-type]
            runtime,
            "http://daemon",
            target,
            "unit",
            get_json,
            post_json,
            _runtime_mode,
            _error_message,
            settings=settings,
        )

        self.assertTrue(response["ok"])
        self.assertEqual(seen_get_urls, ["http://daemon/api/custom/look-state"])
        self.assertEqual(len(posted), 1)
        self.assertEqual(posted[0][0], "http://daemon/api/move/set_target")
        self.assertEqual(posted[0][1]["target_head_pose"]["yaw"], 0.2)
        self.assertEqual(posted[0][1]["target_body_yaw"], 0.15)
        self.assertEqual(posted[0][1]["target_antennas"], [0.25, -0.25])
        self.assertEqual(runtime.last_source, "unit")
        self.assertEqual(runtime.sent_count, 1)

    async def test_runtime_owner_status_reports_state_errors(self) -> None:
        runtime = look_model.LookRuntime()

        async def get_json(_client: Any, _url: str) -> tuple[bool, Any]:
            return False, {"detail": "offline"}

        payload = await look_runtime.look_status_payload(
            runtime,
            "http://daemon",
            get_json,
            _error_message,
            client=object(),  # type: ignore[arg-type]
            settings=look_model.LookSettings(timeout=1.0),
        )

        self.assertFalse(payload["available"])
        self.assertEqual(payload["errors"][0]["code"], "state_unavailable")
        self.assertEqual(payload["errors"][0]["payload"], {"detail": "offline"})


if __name__ == "__main__":
    unittest.main()
