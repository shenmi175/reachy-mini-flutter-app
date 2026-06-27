from __future__ import annotations

import asyncio
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent import app as app_module  # noqa: E402
from reachy_control_agent import app_route_runtime_commands  # noqa: E402
from reachy_control_agent import app_route_runtime_catalog  # noqa: E402
from reachy_control_agent import app_route_runtime_core  # noqa: E402
from reachy_control_agent import app_route_runtime_live  # noqa: E402
from reachy_control_agent import app_route_runtime_look  # noqa: E402
from reachy_control_agent import app_route_runtime_moves  # noqa: E402
from reachy_control_agent import app_route_runtime_resources  # noqa: E402
from reachy_control_agent import app_system_metrics  # noqa: E402
from reachy_control_agent.app_route_runtime import ControlAgentRouteRuntime  # noqa: E402
from reachy_control_agent.app_route_runtime_patch import PatchModuleRouteRuntimeMixin  # noqa: E402
from reachy_control_agent.app_route_runtime_state import RuntimeStateRouteRuntimeMixin  # noqa: E402
from reachy_control_agent.app_runtime import create_runtime_state  # noqa: E402
from reachy_control_agent.app_wiring import build_route_handlers  # noqa: E402


class AppRouteRuntimeTests(unittest.TestCase):
    def test_runtime_composes_patch_and_state_owner_mixins(self) -> None:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())

        self.assertIsInstance(runtime, PatchModuleRouteRuntimeMixin)
        self.assertIsInstance(runtime, RuntimeStateRouteRuntimeMixin)

    def test_patch_module_mixin_reads_and_writes_public_overrides(self) -> None:
        patch_module = SimpleNamespace(__version__="patched", TIMEOUT=1)
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state(), patch_module=patch_module)  # type: ignore[arg-type]

        self.assertEqual(runtime.__version__, "patched")
        self.assertEqual(runtime.TIMEOUT, 1)

        runtime.TIMEOUT = 2
        self.assertEqual(patch_module.TIMEOUT, 2)

    def test_runtime_state_mixin_owns_shared_state_accessors(self) -> None:
        state = create_runtime_state()
        runtime = ControlAgentRouteRuntime(version="unit", state=state)
        move_cache = {"moves": []}
        app_cache = {"apps": []}
        media_library = object()

        runtime.MOVE_CATALOG_CACHE = move_cache
        runtime.APP_CATALOG_CACHE = app_cache
        runtime.media_library = media_library

        self.assertIs(runtime.APP_RUNTIME_STATE, state)
        self.assertIs(state.move_catalog_cache, move_cache)
        self.assertIs(state.app_catalog_cache, app_cache)
        self.assertIs(state.media_library, media_library)

    def test_runtime_calls_health_service_by_default(self) -> None:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())

        async def fake_health(_client: object, _get_json: object, _daemon_url: str, _testbench_url: str, _version: str, _timestamp: int) -> dict[str, object]:
            return {"owner": "core"}

        with patch.object(app_route_runtime_core, "build_health_payload", side_effect=fake_health) as health_call:
            self.assertEqual(asyncio.run(runtime.health()), {"owner": "core"})

        health_call.assert_called_once()
        health_args = health_call.call_args.args
        self.assertEqual(health_args[2], "http://127.0.0.1:8000")
        self.assertEqual(health_args[3], "http://127.0.0.1:8042")
        self.assertEqual(health_args[4], "unit")

    def test_runtime_calls_move_catalog_services_by_default(self) -> None:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())
        client = object()
        runtime.MOVE_CATALOG_CACHE = {"items": [{"id": "emotion:wave"}]}

        async def fake_running_moves(_client: object, _daemon_url: str, _get_json: object) -> tuple[bool, object]:
            return True, [{"id": "emotion:wave"}]

        with (
            patch.object(app_route_runtime_moves, "running_moves_from_client", side_effect=fake_running_moves) as running_call,
            patch.object(app_route_runtime_moves, "load_move_simulation_from_service", return_value={"owner": "resources"}) as resources_call,
            patch.object(app_route_runtime_moves, "humanize_move_name_from_service", return_value="Humanized") as format_call,
        ):
            catalog = asyncio.run(runtime.move_catalog(client))  # type: ignore[arg-type]
            self.assertEqual(runtime.load_move_simulation("emotion", "wave"), {"owner": "resources"})
            self.assertEqual(runtime.humanize_move_name("hello_world"), "Humanized")

        self.assertEqual(catalog["status"], {"playing": True, "running": [{"id": "emotion:wave"}]})
        running_call.assert_called_once()
        self.assertIs(running_call.call_args.args[0], client)
        self.assertEqual(running_call.call_args.args[1], "http://127.0.0.1:8000")
        resources_call.assert_called_once()
        self.assertEqual(resources_call.call_args.args[:2], ("emotion", "wave"))
        format_call.assert_called_once_with("hello_world")

    def test_runtime_calls_look_services_by_default(self) -> None:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())
        client = object()

        async def fake_status(*_args: object) -> dict[str, object]:
            return {"owner": "runtime"}

        with (
            patch.object(app_route_runtime_look, "look_status_payload_from_service", side_effect=fake_status) as runtime_call,
            patch.object(app_route_runtime_look, "look_target_from_request_payload", return_value={"owner": "static"}) as static_call,
            patch.object(app_route_runtime_look, "look_modes_catalog_from_service", return_value=[{"id": "static"}]) as static_catalog_call,
        ):
            self.assertEqual(asyncio.run(runtime.look_status_payload(client)), {"owner": "runtime"})  # type: ignore[arg-type]
            self.assertEqual(runtime.look_modes_payload()["modes"], [{"id": "static"}])
            self.assertEqual(runtime.look_target_from_request({"yaw": 0}), {"owner": "static"})
            self.assertEqual(runtime.look_modes_catalog(), [{"id": "static"}])

        runtime_call.assert_called_once()
        self.assertIs(runtime_call.call_args.args[0], runtime.LOOK_RUNTIME)
        self.assertEqual(runtime_call.call_args.args[1], "http://127.0.0.1:8000")
        static_call.assert_called_once()
        self.assertEqual(static_call.call_args.args[0], {"yaw": 0})
        self.assertEqual(static_catalog_call.call_count, 2)

    def test_runtime_calls_resource_runtime_service_by_default(self) -> None:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())

        async def fake_json_provider(provider: object, _timeout: object) -> dict[str, object]:
            return {"owner": getattr(provider, "__name__", "unknown")}

        def fake_model_urdf(_root_provider: object, _safe_path: object, _path: str) -> object:
            return {"owner": "model"}

        with (
            patch.object(app_route_runtime_resources, "json_from_client_provider", side_effect=fake_json_provider) as json_call,
            patch.object(app_route_runtime_resources, "model_urdf_response", side_effect=fake_model_urdf) as model_call,
        ):
            self.assertEqual(asyncio.run(runtime.cameras()), {"owner": "camera_catalog"})
            self.assertEqual(asyncio.run(runtime.moves()), {"owner": "move_catalog"})
            self.assertEqual(asyncio.run(runtime.model_urdf("robot.urdf")), {"owner": "model"})

        self.assertEqual(json_call.call_count, 2)
        self.assertIs(json_call.call_args_list[0].args[0].__self__, runtime)
        self.assertEqual(json_call.call_args_list[0].args[0].__name__, "camera_catalog")
        self.assertIs(json_call.call_args_list[1].args[0].__self__, runtime)
        self.assertEqual(json_call.call_args_list[1].args[0].__name__, "move_catalog")
        model_call.assert_called_once()
        self.assertIs(model_call.call_args.args[0].__self__, runtime)
        self.assertEqual(model_call.call_args.args[1].__name__, "safe_child_path")
        self.assertEqual(model_call.call_args.args[2], "robot.urdf")

    def test_runtime_calls_command_services_by_default(self) -> None:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())
        client = object()

        async def fake_dispatch(_client: object, _command_id: str, _params: dict[str, object], _deps: object) -> tuple[bool, object]:
            return True, {"owner": "dispatch"}

        with (
            patch.object(app_route_runtime_commands, "dispatch_command", side_effect=fake_dispatch) as dispatch_call,
            patch.object(app_route_runtime_commands, "current_app_name_from_service", return_value="owner-app") as action_call,
        ):
            self.assertEqual(asyncio.run(runtime.run_command(client, "stop", {"force": True})), (True, {"owner": "dispatch"}))  # type: ignore[arg-type]
            self.assertEqual(runtime.current_app_name({"name": "ignored"}), "owner-app")

        dispatch_call.assert_called_once()
        self.assertIs(dispatch_call.call_args.args[0], client)
        self.assertEqual(dispatch_call.call_args.args[1], "stop")
        self.assertEqual(dispatch_call.call_args.args[2], {"force": True})
        self.assertEqual(dispatch_call.call_args.args[3].daemon_url, "http://127.0.0.1:8000")
        action_call.assert_called_once_with({"name": "ignored"})

    def test_runtime_calls_live_services_and_webrtc_service_by_default(self) -> None:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())

        with (
            patch.object(app_route_runtime_live, "normalize_live_topic_from_service", return_value="system") as topic_call,
            patch.object(app_route_runtime_live, "live_topic_payload_from_service", return_value={"owner": "live"}) as payload_call,
            patch.object(app_route_runtime_live, "daemon_webrtc_url_from_service", return_value="ws://owner") as webrtc_call,
        ):
            self.assertEqual(runtime.normalize_live_topic("System"), "system")
            self.assertEqual(runtime.live_topic_payload({"system": {}}, "system"), {"owner": "live"})
            self.assertEqual(runtime.daemon_webrtc_url(), "ws://owner")

        topic_call.assert_called_once()
        self.assertEqual(topic_call.call_args.args[0], "System")
        payload_call.assert_called_once()
        self.assertEqual(payload_call.call_args.args[0], {"system": {}})
        self.assertEqual(payload_call.call_args.args[1], "system")
        webrtc_call.assert_called_once_with("http://127.0.0.1:8000", "")

    def test_runtime_calls_app_catalog_service_and_system_owner_by_default(self) -> None:
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state())
        client = object()

        async def fake_app_catalog(_client: object, _daemon_url: str, _get_json: object, _cache: object) -> dict[str, object]:
            return {"owner": "catalog"}

        with (
            patch.object(app_route_runtime_catalog, "build_app_catalog", side_effect=fake_app_catalog) as catalog_call,
            patch.object(app_system_metrics, "system_metrics", return_value={"owner": "system"}) as system_call,
            patch.object(app_system_metrics, "network_addresses", return_value={"eth0": "127.0.0.1"}) as network_call,
        ):
            self.assertEqual(asyncio.run(runtime.app_catalog(client)), {"owner": "catalog"})  # type: ignore[arg-type]
            self.assertEqual(runtime.system_metrics(), {"owner": "system"})
            self.assertEqual(runtime.network_addresses(), {"eth0": "127.0.0.1"})

        catalog_call.assert_called_once()
        catalog_args = catalog_call.call_args.args
        self.assertIs(catalog_args[0], client)
        self.assertEqual(catalog_args[1], "http://127.0.0.1:8000")
        self.assertIs(catalog_args[3], runtime.APP_CATALOG_CACHE)
        system_call.assert_called_once_with(runtime)
        network_call.assert_called_once_with()

    def test_patch_module_override_keeps_legacy_route_tests_working(self) -> None:
        async def health_v1() -> dict[str, object]:
            return {"version": 1}

        async def health_v2() -> dict[str, object]:
            return {"version": 2}

        patch_module = SimpleNamespace(health=health_v1)
        runtime = ControlAgentRouteRuntime(version="unit", state=create_runtime_state(), patch_module=patch_module)  # type: ignore[arg-type]
        handlers = build_route_handlers(runtime)

        self.assertEqual(asyncio.run(handlers.health()), {"version": 1})
        patch_module.health = health_v2
        self.assertEqual(asyncio.run(handlers.health()), {"version": 2})

    def test_app_module_uses_explicit_route_runtime(self) -> None:
        self.assertIsInstance(app_module.APP_ROUTE_RUNTIME, ControlAgentRouteRuntime)
        self.assertIsNot(app_module.APP_ROUTE_RUNTIME, app_module)
        self.assertIs(app_module.route_services().media_library_provider(), app_module.APP_ROUTE_RUNTIME.media_library)


if __name__ == "__main__":
    unittest.main()
