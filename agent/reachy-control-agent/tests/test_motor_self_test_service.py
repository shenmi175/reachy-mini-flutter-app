from __future__ import annotations

import unittest
import sys
from pathlib import Path
from typing import Any

import httpx
from fastapi import HTTPException

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.motor_self_test import (
    MotorSelfTestDependencies,
    MotorSelfTestRuntime,
    run_motor_self_test,
)


class MotorSelfTestServiceTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        self.posts: list[tuple[str, Any | None]] = []
        self.mode = "disabled"
        self.active_move: str | None = None
        self.move_counter = 0
        self.active_app: dict[str, Any] = {"status": "none", "info": None}
        self.lock_state: dict[str, Any] = {"state": "free", "holder_name": None}
        self.baseline = {
            "head_pose": {
                "x": 0.001,
                "y": -0.002,
                "z": -0.05,
                "roll": 0.01,
                "pitch": 0.02,
                "yaw": 0.10,
            },
            "body_yaw": 0.15,
            "antennas_position": [-2.95, 2.96],
        }

    async def get_json(self, _client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
        if url.endswith("/api/motors/status"):
            return True, {"mode": self.mode}
        if url.endswith("/api/apps/current-app-status"):
            return True, self.active_app
        if url.endswith("/api/daemon/robot-app-lock-status"):
            return True, self.lock_state
        if url.endswith("/api/move/running"):
            return True, [] if self.active_move is None else [{"uuid": self.active_move}]
        if "/api/state/full?" in url:
            return True, self.baseline
        return False, {"message": f"Unexpected GET {url}"}

    async def post_json(
        self,
        _client: httpx.AsyncClient,
        url: str,
        payload: Any | None = None,
    ) -> tuple[bool, Any]:
        self.posts.append((url, payload))
        if "/api/motors/set_mode/" in url:
            self.mode = url.rsplit("/", 1)[-1]
            return True, {"mode": self.mode}
        if url.endswith("/api/move/goto"):
            self.move_counter += 1
            move_uuid = f"move-{self.move_counter}"
            return True, {"uuid": move_uuid}
        if url.endswith("/api/move/stop"):
            self.active_move = None
            return True, {"message": "stopped"}
        return False, {"message": f"Unexpected POST {url}"}

    async def runtime_mode(self) -> str:
        return "active"

    def dependencies(self, **overrides: Any) -> MotorSelfTestDependencies:
        values = {
            "daemon_url": "http://daemon",
            "get_json": self.get_json,
            "post_json": self.post_json,
            "runtime_mode": self.runtime_mode,
            "error_formatter": lambda value: str(value),
            "sleep": self._complete_move,
            "poll_interval": 0.0,
            "move_timeout_margin": 0.1,
        }
        values.update(overrides)
        return MotorSelfTestDependencies(**values)

    async def _complete_move(self, _seconds: float) -> None:
        self.active_move = None

    async def test_disabled_mode_runs_official_goto_sequence_and_restores_mode(self) -> None:
        async def complete_immediately(
            client: httpx.AsyncClient,
            url: str,
            payload: Any | None = None,
        ) -> tuple[bool, Any]:
            ok, response = await self.post_json(client, url, payload)
            if url.endswith("/api/move/goto"):
                self.active_move = None
            return ok, response

        deps = self.dependencies(post_json=complete_immediately)
        async with httpx.AsyncClient() as client:
            result = await run_motor_self_test(client, MotorSelfTestRuntime(), deps)

        self.assertTrue(result["ok"])
        self.assertEqual(result["restored"], {"pose": True, "motorMode": "disabled"})
        self.assertEqual(self.mode, "disabled")
        goto_payloads = [payload for url, payload in self.posts if url.endswith("/api/move/goto")]
        self.assertEqual(len(goto_payloads), 13)
        self.assertTrue(all(payload["interpolation"] == "minjerk" for payload in goto_payloads))
        self.assertAlmostEqual(goto_payloads[0]["body_yaw"], 0.15 + 8.0 * 3.141592653589793 / 180.0)
        self.assertAlmostEqual(goto_payloads[3]["head_pose"]["yaw"], 0.10 + 8.0 * 3.141592653589793 / 180.0)
        self.assertAlmostEqual(goto_payloads[5]["head_pose"]["pitch"], 0.02 + 6.0 * 3.141592653589793 / 180.0)
        self.assertEqual(goto_payloads[-1]["head_pose"], self.baseline["head_pose"])
        self.assertEqual(goto_payloads[-1]["antennas"], self.baseline["antennas_position"])

    async def test_enabled_mode_is_preserved(self) -> None:
        self.mode = "enabled"
        deps = self.dependencies()

        async def no_running(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/move/running"):
                return True, []
            return await self.get_json(_client, url)

        deps = self.dependencies(get_json=no_running)
        async with httpx.AsyncClient() as client:
            result = await run_motor_self_test(client, MotorSelfTestRuntime(), deps)

        self.assertEqual(result["restored"]["motorMode"], "enabled")
        self.assertFalse(any("/api/motors/set_mode/" in url for url, _ in self.posts))

    async def test_active_app_blocks_before_motors_are_enabled(self) -> None:
        self.active_app = {"info": {"app_name": "demo"}}
        async with httpx.AsyncClient() as client:
            with self.assertRaises(HTTPException) as raised:
                await run_motor_self_test(client, MotorSelfTestRuntime(), self.dependencies())

        self.assertEqual(raised.exception.detail["code"], "motor_self_test_blocked")
        self.assertEqual(raised.exception.detail["reason"], "active_app")
        self.assertEqual(self.posts, [])

    async def test_cancel_stops_sequence_and_forces_disabled(self) -> None:
        runtime = MotorSelfTestRuntime()

        async def running_get(client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/move/running") and self.move_counter:
                return True, [{"uuid": f"move-{self.move_counter}"}]
            return await self.get_json(client, url)

        async def cancel_on_wait(_seconds: float) -> None:
            assert runtime.cancel_event is not None
            runtime.cancel_event.set()

        deps = self.dependencies(get_json=running_get, sleep=cancel_on_wait)
        async with httpx.AsyncClient() as client:
            with self.assertRaises(HTTPException) as raised:
                await run_motor_self_test(client, runtime, deps)

        self.assertEqual(raised.exception.detail["code"], "motor_self_test_cancelled")
        self.assertEqual(self.move_counter, 1)
        self.assertEqual(self.mode, "disabled")


if __name__ == "__main__":
    unittest.main()
