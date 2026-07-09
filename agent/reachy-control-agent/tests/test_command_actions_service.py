from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.command_actions import (  # noqa: E402
    CommandActionDependencies,
    apply_sleep_policy,
    current_app_name,
    deep_standby,
    stop_running_moves,
)


class CommandActionsServiceTests(unittest.IsolatedAsyncioTestCase):
    def make_deps(
        self,
        get_responses: dict[str, tuple[bool, Any]] | None = None,
        post_responses: dict[str, tuple[bool, Any]] | None = None,
    ) -> tuple[CommandActionDependencies, list[tuple[str, Any]], list[str], list[float]]:
        posts: list[tuple[str, Any]] = []
        look_reasons: list[str] = []
        sleeps: list[float] = []
        get_responses = get_responses or {}
        post_responses = post_responses or {}

        async def get_json(_client: object, url: str) -> tuple[bool, Any]:
            return get_responses.get(url, (True, {}))

        async def post_json(_client: object, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            posts.append((url, payload))
            return post_responses.get(url, (True, {"url": url, "payload": payload}))

        async def stop_look_mode(reason: str) -> dict[str, Any]:
            look_reasons.append(reason)
            return {"ok": True, "reason": reason}

        async def stop_pairing() -> dict[str, Any]:
            return {"ok": True, "pairing": "stopped"}

        async def disconnect_devices() -> dict[str, Any]:
            return {"ok": True, "devices": "disconnected"}

        async def sleep(seconds: float) -> None:
            sleeps.append(seconds)

        deps = CommandActionDependencies(
            daemon_url="http://daemon",
            testbench_url="http://testbench",
            get_json=get_json,  # type: ignore[arg-type]
            post_json=post_json,  # type: ignore[arg-type]
            stop_look_mode=stop_look_mode,
            stop_bluetooth_pairing=stop_pairing,
            disconnect_bluetooth_devices=disconnect_devices,
            process_stopper=lambda patterns: {"patterns": patterns, "stopped": []},
            sleep=sleep,
        )
        return deps, posts, look_reasons, sleeps

    async def test_stop_running_moves_stops_each_daemon_move_and_testbench_continuous_move(self) -> None:
        deps, posts, look_reasons, _sleeps = self.make_deps({
            "http://daemon/api/move/running": (True, ["uuid-1", {"uuid": "uuid-2"}, {}]),
        })

        ok, payload = await stop_running_moves(object(), deps)  # type: ignore[arg-type]

        self.assertTrue(ok)
        self.assertEqual(look_reasons, ["moves_stop"])
        self.assertEqual(payload["running_count"], 3)
        self.assertEqual(payload["stopped"], ["uuid-1", "uuid-2"])
        self.assertEqual(
            posts,
            [
                ("http://daemon/api/move/stop", {"uuid": "uuid-1"}),
                ("http://daemon/api/move/stop", {"uuid": "uuid-2"}),
                ("http://testbench/api/continuous_move/stop", None),
                ("http://daemon/api/media/clear_incoming_audio", None),
            ],
        )

    async def test_apply_sleep_policy_stops_selected_current_app_and_process_patterns(self) -> None:
        deps, posts, _look_reasons, _sleeps = self.make_deps({
            "http://daemon/api/move/running": (True, []),
            "http://daemon/api/apps/current-app-status": (True, {"info": {"app_name": "reachy_mini_testbench"}}),
        })
        deps = CommandActionDependencies(
            **{**deps.__dict__, "process_stopper": lambda patterns: {"patterns": patterns, "stopped": [{"pid": 2}]}}
        )

        ok, payload = await apply_sleep_policy(
            object(),  # type: ignore[arg-type]
            {"stopTestbench": True, "stopProcessPatterns": [" testbench ", ""]},
            deps,
        )

        self.assertTrue(ok)
        self.assertEqual(payload["current_app"], "reachy_mini_testbench")
        self.assertEqual(payload["process_stop"], {"patterns": ["testbench"], "stopped": [{"pid": 2}]})
        self.assertIn(("http://daemon/api/apps/stop-current-app", None), posts)

    async def test_deep_standby_runs_policy_bluetooth_media_sleep_and_motor_disable(self) -> None:
        deps, posts, look_reasons, sleeps = self.make_deps()

        async def policy_handler(_client: object, _params: dict[str, Any]) -> tuple[bool, Any]:
            return True, {"policy": "ok"}

        ok, payload = await deep_standby(object(), {"stopCurrentApp": True}, deps, policy_handler)  # type: ignore[arg-type]

        self.assertTrue(ok)
        self.assertEqual(look_reasons, ["deep_standby"])
        self.assertEqual(payload["sleep_policy"], {"policy": "ok"})
        self.assertEqual(payload["bluetooth_pairing"], {"ok": True, "pairing": "stopped"})
        self.assertEqual(payload["clear_incoming_audio"]["url"], "http://daemon/api/media/clear_incoming_audio")
        self.assertEqual(sleeps, [1.2])
        self.assertEqual(posts[-1], ("http://daemon/api/motors/set_mode/disabled", None))

    def test_current_app_name_reads_top_level_or_info_name(self) -> None:
        self.assertEqual(current_app_name({"name": "a"}), "a")
        self.assertEqual(current_app_name({"info": {"app_name": "b"}}), "b")
        self.assertEqual(current_app_name(None), "")


if __name__ == "__main__":
    unittest.main()
