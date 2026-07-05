from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

import httpx

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import reachy_control_agent.app as app_module  # noqa: E402
from reachy_control_agent.clients.daemon import (  # noqa: E402
    acquire_media,
    camera_specs,
    current_app_status,
    daemon_start,
    daemon_status,
    endpoint,
    full_state,
    get_json,
    installed_apps,
    look_state,
    media_runtime_status,
    media_status,
    microphone_volume,
    motors_status,
    output_volume,
    play_move,
    play_recorded_move_dataset,
    post_json,
    release_media,
    restart_current_app,
    robot_app_lock_status,
    running_moves,
    runtime_mode,
    set_motors_mode,
    set_microphone_volume,
    set_media_runtime,
    set_move_target,
    set_output_volume,
    start_app,
    stop_current_app,
    stop_move,
    stop_sound,
)
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


class DaemonClientTests(unittest.IsolatedAsyncioTestCase):
    def test_endpoint_normalizes_base_and_path_slashes(self) -> None:
        self.assertEqual(endpoint("http://daemon/", "/api/daemon/status"), "http://daemon/api/daemon/status")
        self.assertEqual(endpoint("http://daemon", "api/media/status"), "http://daemon/api/media/status")

    def test_daemon_client_helpers_are_not_app_module_lazy_exports(self) -> None:
        assert_app_module_names_absent(self, ("get_json", "post_json", "get_json_from_client", "post_json_from_client"))

    async def test_route_runtime_daemon_helpers_keep_client_signature(self) -> None:
        async def handler(request: httpx.Request) -> httpx.Response:
            if request.method == "POST":
                return httpx.Response(200, json={"url": str(request.url), "body": request.content.decode("utf-8")})
            return httpx.Response(200, json={"url": str(request.url)})

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            get_result = await app_module.APP_ROUTE_RUNTIME.get_json(client, "http://daemon/status")
            post_result = await app_module.APP_ROUTE_RUNTIME.post_json(client, "http://daemon/start", {"ok": True})

        self.assertEqual(get_result, (True, {"url": "http://daemon/status"}))
        self.assertEqual(post_result, (True, {"url": "http://daemon/start", "body": '{"ok":true}'}))
        self.assertFalse(hasattr(app_module, "get_json_from_client"))
        self.assertFalse(hasattr(app_module, "post_json_from_client"))

    async def test_get_json_returns_json_payload_and_status(self) -> None:
        async def handler(request: httpx.Request) -> httpx.Response:
            self.assertEqual(str(request.url), "http://daemon/status")
            return httpx.Response(200, json={"ok": True})

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            ok, payload = await get_json(client, "http://daemon/status")

        self.assertTrue(ok)
        self.assertEqual(payload, {"ok": True})

    async def test_get_json_returns_text_payload_when_response_is_not_json(self) -> None:
        async def handler(_request: httpx.Request) -> httpx.Response:
            return httpx.Response(503, text="offline")

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            ok, payload = await get_json(client, "http://daemon/status")

        self.assertFalse(ok)
        self.assertEqual(payload, "offline")

    async def test_get_json_returns_readable_exception_payload(self) -> None:
        async def handler(_request: httpx.Request) -> httpx.Response:
            raise httpx.ReadTimeout("")

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            ok, payload = await get_json(client, "http://daemon/status")

        self.assertFalse(ok)
        self.assertEqual(payload["error"], "ReadTimeout")
        self.assertEqual(payload["errorType"], "ReadTimeout")
        self.assertEqual(payload["url"], "http://daemon/status")

    async def test_post_json_omits_json_body_when_payload_is_none(self) -> None:
        requests: list[httpx.Request] = []

        async def handler(request: httpx.Request) -> httpx.Response:
            requests.append(request)
            return httpx.Response(200, json={"accepted": True})

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            ok, payload = await post_json(client, "http://daemon/start")

        self.assertTrue(ok)
        self.assertEqual(payload, {"accepted": True})
        self.assertEqual(requests[0].content, b"")

    async def test_post_json_sends_json_body_when_payload_is_present(self) -> None:
        requests: list[httpx.Request] = []

        async def handler(request: httpx.Request) -> httpx.Response:
            requests.append(request)
            return httpx.Response(200, json={"accepted": True})

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            await post_json(client, "http://daemon/volume", {"volume": 42})

        self.assertEqual(requests[0].content, b'{"volume":42}')

    async def test_runtime_mode_detects_deep_standby_and_unreachable_daemon(self) -> None:
        async def stopped_getter(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/daemon/status"):
                return True, {"state": "stopped"}
            return True, {"released": False}

        async def released_getter(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            if url.endswith("/api/daemon/status"):
                return True, {"state": "running"}
            return True, {"released": True}

        async def unreachable_getter(_client: httpx.AsyncClient, _url: str) -> tuple[bool, Any]:
            return False, {"error": "offline"}

        async with httpx.AsyncClient() as client:
            self.assertEqual(await runtime_mode(client, "http://daemon", stopped_getter), "deep_standby")
            self.assertEqual(await runtime_mode(client, "http://daemon", released_getter), "deep_standby")
            self.assertEqual(await runtime_mode(client, "http://daemon", unreachable_getter), "daemon_unreachable")

    async def test_endpoint_helpers_use_daemon_api_paths(self) -> None:
        urls: list[str] = []

        async def fake_getter(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            urls.append(url)
            return True, {"url": url}

        async with httpx.AsyncClient() as client:
            await daemon_status(client, "http://daemon/", fake_getter)
            await full_state(client, "http://daemon/", fake_getter)
            await look_state(client, "http://daemon/", "/api/state/full?with_control_mode=true", fake_getter)
            await media_status(client, "http://daemon/", fake_getter)
            await media_runtime_status(client, "http://daemon/", fake_getter)
            await motors_status(client, "http://daemon/", fake_getter)
            await robot_app_lock_status(client, "http://daemon/", fake_getter)
            await output_volume(client, "http://daemon/", fake_getter)
            await microphone_volume(client, "http://daemon/", fake_getter)
            await camera_specs(client, "http://daemon/", fake_getter)
            await running_moves(client, "http://daemon/", fake_getter)
            await current_app_status(client, "http://daemon/", fake_getter)
            await installed_apps(client, "http://daemon/", fake_getter)

        self.assertEqual(
            urls,
            [
                "http://daemon/api/daemon/status",
                "http://daemon/api/state/full",
                "http://daemon/api/state/full?with_control_mode=true",
                "http://daemon/api/media/status",
                "http://daemon/api/media/runtime",
                "http://daemon/api/motors/status",
                "http://daemon/api/daemon/robot-app-lock-status",
                "http://daemon/api/volume/current",
                "http://daemon/api/volume/microphone/current",
                "http://daemon/api/camera/specs",
                "http://daemon/api/move/running",
                "http://daemon/api/apps/current-app-status",
                "http://daemon/api/apps/list-available/installed",
            ],
        )

    async def test_post_endpoint_helpers_use_paths_encoding_and_payloads(self) -> None:
        posts: list[tuple[str, Any | None]] = []

        async def fake_poster(_client: httpx.AsyncClient, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            posts.append((url, payload))
            return True, {"url": url, "payload": payload}

        async with httpx.AsyncClient() as client:
            await daemon_start(client, "http://daemon/", False, fake_poster)
            await set_motors_mode(client, "http://daemon/", "gravity_compensation", fake_poster)
            await play_move(client, "http://daemon/", "wave hello", fake_poster)
            await play_recorded_move_dataset(client, "http://daemon/", "dataset/emotion", "wave hello", fake_poster)
            await stop_move(client, "http://daemon/", "uuid-1", fake_poster)
            await start_app(client, "http://daemon/", "reachy app", fake_poster)
            await stop_current_app(client, "http://daemon/", fake_poster)
            await restart_current_app(client, "http://daemon/", fake_poster)
            await stop_sound(client, "http://daemon/", fake_poster)
            await set_output_volume(client, "http://daemon/", 150, fake_poster)
            await set_microphone_volume(client, "http://daemon/", -5, fake_poster)
            await release_media(client, "http://daemon/", fake_poster)
            await acquire_media(client, "http://daemon/", fake_poster)
            await set_media_runtime(client, "http://daemon/", {"camera": True, "reason": "test"}, fake_poster)
            await set_move_target(client, "http://daemon/", {"target": True}, fake_poster)

        self.assertEqual(
            posts,
            [
                ("http://daemon/api/daemon/start?wake_up=false", None),
                ("http://daemon/api/motors/set_mode/gravity_compensation", None),
                ("http://daemon/api/move/play/wave%20hello", None),
                ("http://daemon/api/move/play/recorded-move-dataset/dataset%2Femotion/wave%20hello", None),
                ("http://daemon/api/move/stop", {"uuid": "uuid-1"}),
                ("http://daemon/api/apps/start-app/reachy%20app", None),
                ("http://daemon/api/apps/stop-current-app", None),
                ("http://daemon/api/apps/restart-current-app", None),
                ("http://daemon/api/media/stop_sound", None),
                ("http://daemon/api/volume/set", {"volume": 100}),
                ("http://daemon/api/volume/microphone/set", {"volume": 0}),
                ("http://daemon/api/media/release", None),
                ("http://daemon/api/media/acquire", None),
                ("http://daemon/api/media/runtime", {"camera": True, "reason": "test"}),
                ("http://daemon/api/move/set_target", {"target": True}),
            ],
        )


if __name__ == "__main__":
    unittest.main()
