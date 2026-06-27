from __future__ import annotations

from typing import Any

import httpx

from .daemon import JsonGetter, JsonPoster, endpoint, get_json, post_json


async def connection_status(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/connection_status"))


async def daemon_status(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/daemon_status"))


async def status(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/status"))


async def robot_info(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/robot_info"))


async def camera_list(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/camera/list"))


async def audio_list(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/audio/list"))


async def last_rotation_result(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/test/last_rotation_result"))


async def motor_serial_info(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/motors/serial_info"))


async def motor_presets(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/motors/presets"))


async def continuous_move_status(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/continuous_move/status"))


async def motor_status(client: httpx.AsyncClient, testbench_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(testbench_url, "/api/motor_status"))


async def go_to_zero(client: httpx.AsyncClient, testbench_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(testbench_url, "/api/go_to_zero"), None)


async def reconnect(client: httpx.AsyncClient, testbench_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(testbench_url, "/api/reconnect"), None)


async def stop_continuous_move(client: httpx.AsyncClient, testbench_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(testbench_url, "/api/continuous_move/stop"), None)


def camera_stream_url(testbench_url: str) -> str:
    return endpoint(testbench_url, "/api/camera/stream")
