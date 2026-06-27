from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any

import httpx

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.clients.testbench import (  # noqa: E402
    audio_list,
    camera_list,
    camera_stream_url,
    connection_status,
    continuous_move_status,
    daemon_status,
    go_to_zero,
    last_rotation_result,
    motor_presets,
    motor_serial_info,
    motor_status,
    reconnect,
    robot_info,
    status,
    stop_continuous_move,
)


class TestbenchClientTests(unittest.IsolatedAsyncioTestCase):
    async def test_get_helpers_use_testbench_api_paths(self) -> None:
        urls: list[str] = []

        async def fake_getter(_client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
            urls.append(url)
            return True, {"url": url}

        async with httpx.AsyncClient() as client:
            await connection_status(client, "http://testbench/", fake_getter)
            await daemon_status(client, "http://testbench/", fake_getter)
            await status(client, "http://testbench/", fake_getter)
            await robot_info(client, "http://testbench/", fake_getter)
            await camera_list(client, "http://testbench/", fake_getter)
            await audio_list(client, "http://testbench/", fake_getter)
            await last_rotation_result(client, "http://testbench/", fake_getter)
            await motor_serial_info(client, "http://testbench/", fake_getter)
            await motor_presets(client, "http://testbench/", fake_getter)
            await continuous_move_status(client, "http://testbench/", fake_getter)
            await motor_status(client, "http://testbench/", fake_getter)

        self.assertEqual(
            urls,
            [
                "http://testbench/api/connection_status",
                "http://testbench/api/daemon_status",
                "http://testbench/api/status",
                "http://testbench/api/robot_info",
                "http://testbench/api/camera/list",
                "http://testbench/api/audio/list",
                "http://testbench/api/test/last_rotation_result",
                "http://testbench/api/motors/serial_info",
                "http://testbench/api/motors/presets",
                "http://testbench/api/continuous_move/status",
                "http://testbench/api/motor_status",
            ],
        )

    async def test_post_helpers_and_stream_url_use_testbench_paths(self) -> None:
        posts: list[tuple[str, Any | None]] = []

        async def fake_poster(_client: httpx.AsyncClient, url: str, payload: Any | None = None) -> tuple[bool, Any]:
            posts.append((url, payload))
            return True, {"url": url, "payload": payload}

        async with httpx.AsyncClient() as client:
            await go_to_zero(client, "http://testbench/", fake_poster)
            await reconnect(client, "http://testbench/", fake_poster)
            await stop_continuous_move(client, "http://testbench/", fake_poster)

        self.assertEqual(
            posts,
            [
                ("http://testbench/api/go_to_zero", None),
                ("http://testbench/api/reconnect", None),
                ("http://testbench/api/continuous_move/stop", None),
            ],
        )
        self.assertEqual(camera_stream_url("http://testbench/"), "http://testbench/api/camera/stream")


if __name__ == "__main__":
    unittest.main()
