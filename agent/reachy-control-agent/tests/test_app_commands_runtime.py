from __future__ import annotations

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent import app_route_runtime_commands  # noqa: E402
from reachy_control_agent.app_route_runtime_commands import CommandRouteRuntimeMixin  # noqa: E402
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


async def _get_json(client: Any, url: str) -> tuple[bool, Any]:
    return True, {"url": url}


async def _post_json(client: Any, url: str, payload: Any | None = None) -> tuple[bool, Any]:
    return True, {"url": url, "payload": payload}


async def _stop_look(reason: str) -> dict[str, Any]:
    return {"reason": reason}


async def _look_target(payload: dict[str, Any]) -> dict[str, Any]:
    return {"target": payload}


async def _look_neutral() -> dict[str, Any]:
    return {"target": "neutral"}


async def _start_look_mode(mode: str, amplitude: float, speed: float) -> dict[str, Any]:
    return {"mode": mode, "amplitude": amplitude, "speed": speed}


async def _bluetooth_action() -> dict[str, Any]:
    return {"ok": True}


async def _start_bluetooth_pairing(duration_seconds: int) -> dict[str, Any]:
    return {"ok": True, "durationSeconds": duration_seconds}


async def _bluetooth_device_action(action: str, address: str) -> dict[str, Any]:
    return {"ok": True, "action": action, "address": address}


async def _set_default_audio_route(route_id: str) -> dict[str, Any]:
    return {"ok": True, "routeId": route_id}


async def _runtime_mode() -> str:
    return "active"


async def _sleep(seconds: float) -> None:
    return None


def _stop_processes(patterns: list[str]) -> dict[str, Any]:
    return {"patterns": patterns}


def _dataset_for_category(category: str) -> str:
    return f"dataset:{category}"


class CommandRuntime(CommandRouteRuntimeMixin):
    def __init__(self) -> None:
        self.DAEMON_URL = "http://daemon"
        self.TESTBENCH_URL = "http://testbench"
        self.get_json = _get_json
        self.post_json = _post_json
        self.stop_look_mode = _stop_look
        self.look_target_command = _look_target
        self.look_neutral_command = _look_neutral
        self.start_look_mode = _start_look_mode
        self.runtime_mode = _runtime_mode
        self.dataset_for_category = _dataset_for_category
        self.bluetooth_audio = SimpleNamespace(
            start_pairing=_start_bluetooth_pairing,
            stop_pairing=_bluetooth_action,
            device_action=_bluetooth_device_action,
            set_default_audio_route=_set_default_audio_route,
            restart_bluetooth_mixer=_bluetooth_action,
            restart_user_audio=_bluetooth_action,
            disconnect_connected_devices=_bluetooth_action,
        )
        self.asyncio = SimpleNamespace(sleep=_sleep)


class AppCommandOwnerTests(unittest.IsolatedAsyncioTestCase):
    def test_command_action_dependencies_read_explicit_runtime_asyncio_patch(self) -> None:
        async def fake_sleep(_seconds: float) -> None:
            return None

        runtime = CommandRuntime()
        runtime.asyncio = SimpleNamespace(sleep=fake_sleep)
        deps = runtime.command_action_dependencies()

        self.assertIs(deps.sleep, fake_sleep)

    def test_command_helpers_are_retired_from_app_module_lazy_exports(self) -> None:
        assert_app_module_names_absent(
            self,
            (
                "run_command",
                "route_run_command",
                "command_action_dependencies",
                "deep_standby",
                "apply_sleep_policy",
                "resume_robot",
                "stop_running_moves",
                "current_app_name",
                "stop_processes_by_pattern",
            ),
        )

    def test_command_action_dependencies_read_current_runtime_values(self) -> None:
        runtime = CommandRuntime()

        async def replacement_post_json(client: Any, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            return True, {"replacement": True}

        runtime.post_json = replacement_post_json
        deps = runtime.command_action_dependencies()

        self.assertEqual(deps.daemon_url, "http://daemon")
        self.assertIs(deps.post_json, replacement_post_json)
        self.assertIs(deps.stop_bluetooth_pairing, runtime.bluetooth_audio.stop_pairing)
        self.assertIs(deps.process_stopper, runtime.stop_processes_by_pattern)
        self.assertIs(deps.sleep, _sleep)

    async def test_run_command_builds_dependencies_from_current_runtime(self) -> None:
        runtime = CommandRuntime()
        seen: dict[str, Any] = {}

        async def replacement_get_json(client: Any, url: str) -> tuple[bool, Any]:
            return True, {"replacement": True}

        async def fake_dispatch(client: Any, command_id: str, params: dict[str, Any], deps: Any) -> tuple[bool, Any]:
            seen["client"] = client
            seen["command_id"] = command_id
            seen["params"] = params
            seen["deps"] = deps
            return True, {"ok": True}

        runtime.get_json = replacement_get_json
        client = object()

        with patch.object(app_route_runtime_commands, "dispatch_command", new=fake_dispatch):
            ok, payload = await runtime.run_command(client, "robot.resume", {"fast": True})  # type: ignore[arg-type]

        self.assertTrue(ok)
        self.assertEqual(payload, {"ok": True})
        self.assertIs(seen["client"], client)
        self.assertEqual(seen["command_id"], "robot.resume")
        self.assertEqual(seen["params"], {"fast": True})
        self.assertEqual(seen["deps"].daemon_url, "http://daemon")
        self.assertIs(seen["deps"].get_json, replacement_get_json)
        self.assertIs(seen["deps"].apply_sleep_policy.__self__, runtime)
        self.assertIs(seen["deps"].apply_sleep_policy.__func__, runtime.apply_sleep_policy.__func__)
        self.assertIs(seen["deps"].look_target, runtime.look_target_command)
        self.assertIs(seen["deps"].start_look_mode, runtime.start_look_mode)
        self.assertIs(seen["deps"].runtime_mode, runtime.runtime_mode)
        self.assertIs(seen["deps"].start_bluetooth_pairing, runtime.bluetooth_audio.start_pairing)
        self.assertIs(seen["deps"].bluetooth_device_action, runtime.bluetooth_audio.device_action)
        self.assertIs(seen["deps"].set_default_audio_route, runtime.bluetooth_audio.set_default_audio_route)
        self.assertIs(seen["deps"].restart_bluetooth_mixer, runtime.bluetooth_audio.restart_bluetooth_mixer)
        self.assertIs(seen["deps"].dataset_for_category, runtime.dataset_for_category)

    async def test_deep_standby_uses_current_runtime_sleep_policy(self) -> None:
        runtime = CommandRuntime()
        seen: dict[str, Any] = {}

        async def replacement_sleep_policy(client: Any, params: dict[str, Any]) -> tuple[bool, Any]:
            return True, {"replacement": params}

        async def fake_deep_standby(
            client: Any,
            params: dict[str, Any],
            deps: Any,
            sleep_policy_handler: Any,
        ) -> tuple[bool, Any]:
            seen["deps"] = deps
            seen["sleep_policy_handler"] = sleep_policy_handler
            return True, {"ok": True}

        runtime.apply_sleep_policy = replacement_sleep_policy

        with patch.object(app_route_runtime_commands, "deep_standby_from_service", new=fake_deep_standby):
            ok, payload = await runtime.deep_standby(object(), {"mode": "deep"})  # type: ignore[arg-type]

        self.assertTrue(ok)
        self.assertEqual(payload, {"ok": True})
        self.assertIs(seen["sleep_policy_handler"], replacement_sleep_policy)
        self.assertIs(seen["deps"].sleep, _sleep)

    async def test_route_runtime_command_dispatch_uses_runtime_run_command_override(self) -> None:
        runtime = app_module.APP_ROUTE_RUNTIME
        original_present = "run_command" in vars(runtime)
        original = vars(runtime).get("run_command")
        calls: list[tuple[str, dict[str, Any]]] = []

        async def fake_run_command(_client: object, command_id: str, params: dict[str, Any]) -> tuple[bool, Any]:
            calls.append((command_id, params))
            return True, {"patched": command_id}

        try:
            object.__setattr__(runtime, "run_command", fake_run_command)
            routed = await runtime.route_run_command(object(), "robot.stop", {"scope": "all"})  # type: ignore[arg-type]
            self.assertEqual(routed, (True, {"patched": "robot.stop"}))
            self.assertEqual(calls, [("robot.stop", {"scope": "all"})])
        finally:
            if original_present:
                object.__setattr__(runtime, "run_command", original)
            elif "run_command" in vars(runtime):
                delattr(runtime, "run_command")

    async def test_route_runtime_command_actions_keep_owner_signatures(self) -> None:
        runtime = app_module.APP_ROUTE_RUNTIME

        self.assertEqual(runtime.current_app_name({"info": {"app_name": "teleop"}}), "teleop")
        self.assertIsInstance(runtime.stop_processes_by_pattern(["reachy-*"]), dict)
        self.assertTrue(callable(runtime.command_action_dependencies))
        self.assertTrue(callable(runtime.command_dependencies))
        self.assertTrue(callable(runtime.deep_standby))
        self.assertTrue(callable(runtime.apply_sleep_policy))
        self.assertTrue(callable(runtime.resume_robot))
        self.assertTrue(callable(runtime.stop_running_moves))


if __name__ == "__main__":
    unittest.main()
