from __future__ import annotations

import mimetypes
from collections.abc import Awaitable, Callable
from pathlib import Path
from typing import Any

import httpx
from fastapi import HTTPException
from fastapi.responses import FileResponse, StreamingResponse

from ..clients.testbench import camera_stream_url

ClientJsonProvider = Callable[[httpx.AsyncClient], Awaitable[dict[str, Any]]]
MoveSimulationProvider = Callable[[str, str], dict[str, Any]]
MoveAudioPathProvider = Callable[[str, str], Path | None]
ModelRootProvider = Callable[[], Path | None]
SafeChildPath = Callable[[Path, str], Path]


async def json_from_client_provider(
    provider: ClientJsonProvider,
    timeout: Any,
) -> dict[str, Any]:
    async with httpx.AsyncClient(timeout=timeout) as client:
        return await provider(client)


def camera_stream_response(testbench_url: str) -> StreamingResponse:
    async def stream():
        async with httpx.AsyncClient(timeout=None) as client:
            async with client.stream("GET", camera_stream_url(testbench_url)) as response:
                async for chunk in response.aiter_bytes():
                    yield chunk

    return StreamingResponse(stream(), media_type="multipart/x-mixed-replace; boundary=frame")


def move_simulation(
    load_move_simulation: MoveSimulationProvider,
    move_type: str,
    name: str,
) -> dict[str, Any]:
    if move_type not in {"emotion", "dance"}:
        raise HTTPException(status_code=400, detail="move_type must be emotion or dance")
    return load_move_simulation(move_type, name)


def move_audio_response(
    move_audio_path: MoveAudioPathProvider,
    name: str,
) -> FileResponse:
    audio_path = move_audio_path("emotion", name)
    if not audio_path:
        raise HTTPException(status_code=404, detail=f"Audio not found: {name}")
    return FileResponse(audio_path, media_type="audio/wav")


def model_urdf_response(
    model_urdf_root: ModelRootProvider,
    safe_child_path: SafeChildPath,
    path: str,
) -> FileResponse:
    root = model_urdf_root()
    if not root:
        raise HTTPException(status_code=503, detail="URDF model assets are not available on this robot")
    try:
        file_path = safe_child_path(root, path)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="Invalid model path") from exc
    if not file_path.exists() or not file_path.is_file():
        raise HTTPException(status_code=404, detail=f"Model file not found: {path}")
    media_type = mimetypes.guess_type(file_path.name)[0] or "application/octet-stream"
    return FileResponse(file_path, media_type=media_type)
