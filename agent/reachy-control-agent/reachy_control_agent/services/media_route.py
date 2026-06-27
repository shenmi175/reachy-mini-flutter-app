from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from fastapi.responses import StreamingResponse

from ..schemas.envelope import envelope_ok
from ..schemas.media import cameras_payload

JsonProvider = Callable[[], Awaitable[dict[str, Any]]]
StreamProvider = Callable[[], Awaitable[StreamingResponse]]


class MediaRouteService:
    def __init__(
        self,
        cameras_provider: JsonProvider,
        camera_stream_provider: StreamProvider,
    ) -> None:
        self._cameras_provider = cameras_provider
        self._camera_stream_provider = camera_stream_provider

    async def cameras(self) -> dict[str, Any]:
        return envelope_ok(cameras_payload(await self._cameras_provider()), "media")

    async def camera_stream(self) -> StreamingResponse:
        return await self._camera_stream_provider()
