from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

from fastapi import HTTPException

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services import (  # noqa: E402
    command_apps,
    command_bluetooth_audio,
    command_dispatch,
    command_look_moves,
    command_robot,
)
from reachy_control_agent.services.command_model import CommandDependencies  # noqa: E402


class CommandOwnerServiceTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        self.posts: list[tuple[str, Any | None]] = []
        self.look_stops: list[str] = []
        self.runtime_mode_value = "active"

        async def get_json(_client: object, url: str) -> tuple[bool, Any]:
            return True, {"url": url}

        async def post_json(_client: object, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            self.posts.append((url, payload))
            return True, {"url": url, "payload": payload}

        async def passthrough(_client: object, params: dict[str, Any]) -> tuple[bool, Any]:
            return True, {"params": params}

        async def stop_running_moves(_client: object) -> tuple[bool, Any]:
            return True, {"stopped": True}

        async def stop_look_mode(reason: str) -> dict[str, Any]:
            self.look_stops.append(reason)
            return {"ok": True, "reason": reason}

        async def look_target(payload: dict[str, Any]) -> dict[str, Any]:
            if payload.get("fail"):
                raise HTTPException(status_code=409, detail={"code": "look_blocked"})
            return {"ok": True, "target": payload}

        async def look_neutral() -> dict[str, Any]:
            return {"ok": True, "target": "neutral"}

        async def start_look_mode(mode: str, amplitude: float, speed: float) -> dict[str, Any]:
            return {"ok": True, "mode": mode, "amplitude": amplitude, "speed": speed}

        async def run_motor_self_test(_client: object) -> dict[str, Any]:
            return {"ok": True, "steps": []}

        async def cancel_motor_self_test(_client: object, reason: str) -> dict[str, Any]:
            return {"ok": True, "reason": reason}

        async def runtime_mode() -> str:
            return self.runtime_mode_value

        async def start_bluetooth_pairing(duration_seconds: int) -> dict[str, Any]:
            return {"ok": True, "durationSeconds": duration_seconds}

        async def stop_bluetooth_pairing() -> dict[str, Any]:
            return {"ok": True, "stopped": True}

        async def bluetooth_device_action(action: str, address: str) -> dict[str, Any]:
            return {"ok": True, "action": action, "address": address}

        async def set_default_audio_route(route_id: str) -> dict[str, Any]:
            return {"ok": True, "routeId": route_id}

        self.deps = CommandDependencies(
            daemon_url="http://daemon",
            get_json=get_json,  # type: ignore[arg-type]
            post_json=post_json,  # type: ignore[arg-type]
            apply_sleep_policy=passthrough,  # type: ignore[arg-type]
            deep_standby=passthrough,  # type: ignore[arg-type]
            resume_robot=passthrough,  # type: ignore[arg-type]
            restart_daemon=passthrough,  # type: ignore[arg-type]
            restart_agent=passthrough,  # type: ignore[arg-type]
            stop_running_moves=stop_running_moves,  # type: ignore[arg-type]
            stop_look_mode=stop_look_mode,
            look_target=look_target,
            look_neutral=look_neutral,
            start_look_mode=start_look_mode,
            run_motor_self_test=run_motor_self_test,  # type: ignore[arg-type]
            cancel_motor_self_test=cancel_motor_self_test,  # type: ignore[arg-type]
            runtime_mode=runtime_mode,
            start_bluetooth_pairing=start_bluetooth_pairing,
            stop_bluetooth_pairing=stop_bluetooth_pairing,
            bluetooth_device_action=bluetooth_device_action,
            set_default_audio_route=set_default_audio_route,
            dataset_for_category=lambda category: f"dataset/{category}" if category else "",
        )

    def test_owner_modules_expose_command_dispatch_dependencies(self) -> None:
        self.assertTrue(callable(CommandDependencies))
        self.assertTrue(callable(command_dispatch.dispatch_command))
        self.assertTrue(callable(command_robot.dispatch_robot_command))
        self.assertTrue(callable(command_bluetooth_audio.dispatch_bluetooth_audio_command))
        self.assertTrue(callable(command_look_moves.dispatch_look_moves_command))
        self.assertTrue(callable(command_apps.dispatch_apps_diagnostics_command))

    async def test_bluetooth_audio_owner_blocks_pairing_start_in_deep_standby(self) -> None:
        self.runtime_mode_value = "deep_standby"

        result = await command_bluetooth_audio.dispatch_bluetooth_audio_command(
            object(),  # type: ignore[arg-type]
            "bluetooth.pairing_start",
            {"durationSeconds": 60},
            self.deps,
        )

        self.assertIsNotNone(result)
        ok, payload = result
        self.assertFalse(ok)
        self.assertEqual(payload["statusCode"], 409)

    async def test_robot_owner_routes_sleep_through_daemon_goto_sleep(self) -> None:
        result = await command_robot.dispatch_robot_command(
            object(),  # type: ignore[arg-type]
            "robot.sleep",
            {},
            self.deps,
        )

        self.assertIsNotNone(result)
        ok, payload = result
        self.assertTrue(ok)
        self.assertTrue(payload["url"].endswith("/api/move/play/goto_sleep"))

    async def test_robot_owner_does_not_support_gravity_compensation_placeholder(self) -> None:
        result = await command_robot.dispatch_robot_command(
            object(),  # type: ignore[arg-type]
            "motors.gravity_compensation",
            {},
            self.deps,
        )

        self.assertIsNone(result)

    async def test_look_moves_owner_converts_http_exception_to_command_failure(self) -> None:
        result = await command_look_moves.dispatch_look_moves_command(
            object(),  # type: ignore[arg-type]
            "look.target",
            {"fail": True},
            self.deps,
        )

        self.assertIsNotNone(result)
        ok, payload = result
        self.assertFalse(ok)
        self.assertEqual(payload["statusCode"], 409)
        self.assertEqual(payload["error"], {"code": "look_blocked"})

    async def test_apps_owner_requires_explicit_app_name(self) -> None:
        result = await command_apps.dispatch_apps_diagnostics_command(
            object(),  # type: ignore[arg-type]
            "apps.start",
            {},
            self.deps,
        )

        self.assertIsNotNone(result)
        ok, payload = result
        self.assertFalse(ok)
        self.assertEqual(payload["error"]["code"], "app_name_required")


if __name__ == "__main__":
    unittest.main()
