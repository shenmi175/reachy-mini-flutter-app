from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any
from urllib.parse import quote

import httpx

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]
JsonPoster = Callable[[httpx.AsyncClient, str, Any | None], Awaitable[tuple[bool, Any]]]


def _exception_payload(exc: Exception, url: str) -> dict[str, Any]:
    message = str(exc) or exc.__class__.__name__
    return {
        "error": message,
        "errorType": exc.__class__.__name__,
        "url": url,
    }


def endpoint(base_url: str, path: str) -> str:
    return f"{base_url.rstrip('/')}/{path.lstrip('/')}"


async def get_json(client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
    try:
        response = await client.get(url)
        text = response.text
        try:
            data: Any = response.json()
        except ValueError:
            data = text
        return response.is_success, data
    except Exception as exc:  # noqa: BLE001
        return False, _exception_payload(exc, url)


async def post_json(client: httpx.AsyncClient, url: str, payload: Any | None = None) -> tuple[bool, Any]:
    try:
        response = await client.post(url, json=payload) if payload is not None else await client.post(url)
        try:
            data: Any = response.json()
        except ValueError:
            data = response.text
        return response.is_success, data
    except Exception as exc:  # noqa: BLE001
        return False, _exception_payload(exc, url)


async def runtime_mode(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> str:
    daemon_ok, daemon = await daemon_status(client, daemon_url, getter)
    media_ok, media = await media_status(client, daemon_url, getter)
    if daemon_ok and isinstance(daemon, dict) and daemon.get("state") == "stopped":
        return "deep_standby"
    if media_ok and isinstance(media, dict) and media.get("released") is True:
        return "deep_standby"
    if not daemon_ok:
        return "daemon_unreachable"
    return "active"


async def daemon_status(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/daemon/status"))


async def full_state(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/state/full"))


async def look_state(
    client: httpx.AsyncClient,
    daemon_url: str,
    query: str,
    getter: JsonGetter = get_json,
) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, query))


async def media_status(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/media/status"))


async def motors_status(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/motors/status"))


async def robot_app_lock_status(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/daemon/robot-app-lock-status"))


async def output_volume(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/volume/current"))


async def microphone_volume(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/volume/microphone/current"))


async def camera_specs(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/camera/specs"))


async def camera_capture(
    client: httpx.AsyncClient,
    daemon_url: str,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/camera/capture"), None)


async def recording_start(
    client: httpx.AsyncClient,
    daemon_url: str,
    output_path: str,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/recordings/start"), {"outputPath": output_path})


async def recording_stop(
    client: httpx.AsyncClient,
    daemon_url: str,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/recordings/stop"), None)


async def recording_status(
    client: httpx.AsyncClient,
    daemon_url: str,
    getter: JsonGetter = get_json,
) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/media/recordings/status"))


async def stream_quality(
    client: httpx.AsyncClient,
    daemon_url: str,
    getter: JsonGetter = get_json,
) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/media/stream-quality"))


async def media_runtime_status(
    client: httpx.AsyncClient,
    daemon_url: str,
    getter: JsonGetter = get_json,
) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/media/runtime"))


async def set_media_runtime(
    client: httpx.AsyncClient,
    daemon_url: str,
    payload: dict[str, Any],
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/runtime"), payload)


async def running_moves(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/move/running"))


async def current_app_status(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/apps/current-app-status"))


async def installed_apps(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/apps/list-available/installed"))


async def daemon_start(
    client: httpx.AsyncClient,
    daemon_url: str,
    wake_up: bool = False,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    wake_up_value = str(wake_up).lower()
    return await poster(client, endpoint(daemon_url, f"/api/daemon/start?wake_up={wake_up_value}"), None)


async def set_motors_mode(
    client: httpx.AsyncClient,
    daemon_url: str,
    mode: str,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, f"/api/motors/set_mode/{quote(mode, safe='')}"), None)


async def play_move(
    client: httpx.AsyncClient,
    daemon_url: str,
    name: str,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, f"/api/move/play/{quote(name, safe='')}"), None)


async def play_recorded_move_dataset(
    client: httpx.AsyncClient,
    daemon_url: str,
    dataset: str,
    name: str,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    dataset_path = quote(dataset, safe="")
    move_path = quote(name, safe="")
    return await poster(client, endpoint(daemon_url, f"/api/move/play/recorded-move-dataset/{dataset_path}/{move_path}"), None)


async def stop_move(
    client: httpx.AsyncClient,
    daemon_url: str,
    move_uuid: str,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/move/stop"), {"uuid": move_uuid})


async def start_app(
    client: httpx.AsyncClient,
    daemon_url: str,
    app_name: str,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, f"/api/apps/start-app/{quote(app_name, safe='')}"), None)


async def stop_current_app(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/apps/stop-current-app"), None)


async def restart_current_app(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/apps/restart-current-app"), None)


async def stop_sound(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/stop_sound"), None)


async def clear_incoming_audio(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/clear_incoming_audio"), None)


async def audio_mixer_status(client: httpx.AsyncClient, daemon_url: str, getter: JsonGetter = get_json) -> tuple[bool, Any]:
    return await getter(client, endpoint(daemon_url, "/api/media/audio-mixer/status"))


async def start_bluetooth_audio(
    client: httpx.AsyncClient,
    daemon_url: str,
    address: str | None = None,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    payload = {"address": address} if address else {}
    return await poster(client, endpoint(daemon_url, "/api/media/audio-mixer/bluetooth/start"), payload)


async def stop_bluetooth_audio(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/audio-mixer/bluetooth/stop"), None)


async def clear_audio_mixer(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/audio-mixer/clear"), None)


async def start_webrtc_ptt(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/audio-mixer/webrtc/ptt/start"), None)


async def stop_webrtc_ptt(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/audio-mixer/webrtc/ptt/stop"), None)


async def set_output_volume(
    client: httpx.AsyncClient,
    daemon_url: str,
    volume: int,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/volume/set"), {"volume": max(0, min(100, volume))})


async def set_microphone_volume(
    client: httpx.AsyncClient,
    daemon_url: str,
    volume: int,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/volume/microphone/set"), {"volume": max(0, min(100, volume))})


async def release_media(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/release"), None)


async def acquire_media(client: httpx.AsyncClient, daemon_url: str, poster: JsonPoster = post_json) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/media/acquire"), None)


async def set_move_target(
    client: httpx.AsyncClient,
    daemon_url: str,
    payload: Any,
    poster: JsonPoster = post_json,
) -> tuple[bool, Any]:
    return await poster(client, endpoint(daemon_url, "/api/move/set_target"), payload)
