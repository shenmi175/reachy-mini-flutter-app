from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.command_dispatch import dispatch_command  # noqa: E402
from reachy_control_agent.services.command_model import CommandDependencies  # noqa: E402


class CommandServiceTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        self.posts: list[tuple[str, Any | None]] = []
        self.look_stops: list[str] = []
        self.bluetooth_actions: list[tuple[str, str]] = []
        self.pairing_durations: list[int] = []
        self.default_audio_routes: list[str] = []
        self.runtime_mode_value = "active"
        self.stop_moves_called = 0

        async def get_json(_client: object, url: str) -> tuple[bool, Any]:
            return True, {"url": url}

        async def post_json(_client: object, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            self.posts.append((url, payload))
            return True, {"url": url, "payload": payload}

        async def passthrough(_client: object, params: dict[str, Any]) -> tuple[bool, Any]:
            return True, {"params": params}

        async def stop_running_moves(_client: object) -> tuple[bool, Any]:
            self.stop_moves_called += 1
            return True, {"stopped": True}

        async def stop_look_mode(reason: str) -> dict[str, Any]:
            self.look_stops.append(reason)
            return {"ok": True, "reason": reason}

        async def look_target(payload: dict[str, Any]) -> dict[str, Any]:
            return {"ok": True, "target": payload}

        async def look_neutral() -> dict[str, Any]:
            return {"ok": True, "target": "neutral"}

        async def start_look_mode(mode: str, amplitude: float, speed: float) -> dict[str, Any]:
            return {"ok": True, "mode": mode, "amplitude": amplitude, "speed": speed}

        async def runtime_mode() -> str:
            return self.runtime_mode_value

        async def start_bluetooth_pairing(duration_seconds: int) -> dict[str, Any]:
            self.pairing_durations.append(duration_seconds)
            return {"ok": True, "pairing": {"active": True, "secondsRemaining": duration_seconds}}

        async def stop_bluetooth_pairing() -> dict[str, Any]:
            return {"ok": True, "pairing": {"active": False, "secondsRemaining": 0}}

        async def bluetooth_device_action(action: str, address: str) -> dict[str, Any]:
            self.bluetooth_actions.append((action, address))
            return {"ok": True, "action": action, "address": address}

        async def set_default_audio_route(route_id: str) -> dict[str, Any]:
            self.default_audio_routes.append(route_id)
            return {"ok": route_id != "bad-route", "routeId": route_id, "message": "route failed" if route_id == "bad-route" else "ok"}

        async def restart_bluetooth_mixer() -> dict[str, Any]:
            return {"ok": True, "mixer": {"running": True}}

        async def restart_user_audio() -> dict[str, Any]:
            return {"ok": True, "errors": []}

        self.deps = CommandDependencies(
            daemon_url="http://daemon",
            testbench_url="http://testbench",
            get_json=get_json,  # type: ignore[arg-type]
            post_json=post_json,  # type: ignore[arg-type]
            apply_sleep_policy=passthrough,  # type: ignore[arg-type]
            deep_standby=passthrough,  # type: ignore[arg-type]
            resume_robot=passthrough,  # type: ignore[arg-type]
            stop_running_moves=stop_running_moves,  # type: ignore[arg-type]
            stop_look_mode=stop_look_mode,
            look_target=look_target,
            look_neutral=look_neutral,
            start_look_mode=start_look_mode,
            runtime_mode=runtime_mode,
            start_bluetooth_pairing=start_bluetooth_pairing,
            stop_bluetooth_pairing=stop_bluetooth_pairing,
            bluetooth_device_action=bluetooth_device_action,
            set_default_audio_route=set_default_audio_route,
            restart_bluetooth_mixer=restart_bluetooth_mixer,
            restart_user_audio=restart_user_audio,
            dataset_for_category=lambda category: f"dataset/{category}" if category else "",
        )

    async def test_safety_stop_all_uses_stop_moves_handler(self) -> None:
        ok, payload = await dispatch_command(object(), "safety.stop_all", {}, self.deps)  # type: ignore[arg-type]

        self.assertTrue(ok)
        self.assertEqual(payload, {"stopped": True})
        self.assertEqual(self.stop_moves_called, 1)

    async def test_move_play_stops_look_and_uses_dataset_route(self) -> None:
        ok, payload = await dispatch_command(
            object(),  # type: ignore[arg-type]
            "moves.play",
            {"name": "wave hello", "category": "emotion"},
            self.deps,
        )

        self.assertTrue(ok)
        self.assertEqual(self.look_stops, ["move_play"])
        self.assertIn("/api/move/play/recorded-move-dataset/dataset%2Femotion/wave%20hello", payload["url"])

    async def test_look_mode_start_uses_unified_command_dependencies(self) -> None:
        ok, payload = await dispatch_command(
            object(),  # type: ignore[arg-type]
            "look.mode.start",
            {"mode": "sway", "amplitude": 0.5, "speed": 1.25},
            self.deps,
        )

        self.assertTrue(ok)
        self.assertEqual(payload, {"ok": True, "mode": "sway", "amplitude": 0.5, "speed": 1.25})

    async def test_bluetooth_pairing_start_uses_duration(self) -> None:
        ok, payload = await dispatch_command(
            object(),  # type: ignore[arg-type]
            "bluetooth.pairing_start",
            {"durationSeconds": 60},
            self.deps,
        )

        self.assertTrue(ok)
        self.assertEqual(self.pairing_durations, [60])
        self.assertEqual(payload["pairing"]["secondsRemaining"], 60)

    async def test_bluetooth_connect_is_blocked_in_deep_standby_but_disconnect_is_allowed(self) -> None:
        self.runtime_mode_value = "deep_standby"

        blocked_ok, blocked_payload = await dispatch_command(
            object(),  # type: ignore[arg-type]
            "bluetooth.device_connect",
            {"address": "11:22:33:44:55:66"},
            self.deps,
        )
        allowed_ok, allowed_payload = await dispatch_command(
            object(),  # type: ignore[arg-type]
            "bluetooth.device_disconnect",
            {"address": "11:22:33:44:55:66"},
            self.deps,
        )

        self.assertFalse(blocked_ok)
        self.assertEqual(blocked_payload["statusCode"], 409)
        self.assertTrue(allowed_ok)
        self.assertEqual(allowed_payload["action"], "disconnect")
        self.assertEqual(self.bluetooth_actions, [("disconnect", "11:22:33:44:55:66")])

    async def test_audio_default_route_validates_params_and_service_failure(self) -> None:
        missing_ok, missing_payload = await dispatch_command(
            object(),  # type: ignore[arg-type]
            "audio.route_default",
            {},
            self.deps,
        )
        ok, payload = await dispatch_command(
            object(),  # type: ignore[arg-type]
            "audio.route_default",
            {"routeId": "58"},
            self.deps,
        )
        failure_ok, failure_payload = await dispatch_command(
            object(),  # type: ignore[arg-type]
            "audio.route_default",
            {"routeId": "bad-route"},
            self.deps,
        )

        self.assertFalse(missing_ok)
        self.assertEqual(missing_payload["statusCode"], 422)
        self.assertTrue(ok)
        self.assertEqual(payload["routeId"], "58")
        self.assertFalse(failure_ok)
        self.assertEqual(failure_payload["routeId"], "bad-route")
        self.assertEqual(self.default_audio_routes, ["58", "bad-route"])

    async def test_audio_mixer_restart_is_blocked_in_deep_standby(self) -> None:
        self.runtime_mode_value = "deep_standby"

        ok, payload = await dispatch_command(object(), "audio.mixer_restart", {}, self.deps)  # type: ignore[arg-type]

        self.assertFalse(ok)
        self.assertEqual(payload["statusCode"], 409)

    async def test_unsupported_command_returns_stable_error(self) -> None:
        ok, payload = await dispatch_command(object(), "unknown.command", {}, self.deps)  # type: ignore[arg-type]

        self.assertFalse(ok)
        self.assertEqual(payload["error"], "unsupported command: unknown.command")
