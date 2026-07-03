from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from typing import Any

from fastapi.responses import StreamingResponse

from ..schemas.envelope import envelope_error, envelope_ok
from ..schemas.media import cameras_payload

JsonProvider = Callable[[], Awaitable[dict[str, Any]]]
StreamProvider = Callable[[], Awaitable[StreamingResponse]]


class MediaRouteService:
    def __init__(
        self,
        cameras_provider: JsonProvider,
        camera_stream_provider: StreamProvider,
        route_timeout_seconds: float = 3.0,
    ) -> None:
        self._cameras_provider = cameras_provider
        self._camera_stream_provider = camera_stream_provider
        self._route_timeout_seconds = route_timeout_seconds

    async def cameras(self) -> dict[str, Any]:
        try:
            data = await asyncio.wait_for(
                self._cameras_provider(),
                timeout=self._route_timeout_seconds,
            )
        except TimeoutError:
            return envelope_error(
                "media_cameras_timeout",
                "Camera catalog timed out",
                "media",
            )
        except Exception as exc:  # noqa: BLE001
            return envelope_error(
                "media_cameras_error",
                str(exc) or exc.__class__.__name__,
                "media",
            )
        return envelope_ok(cameras_payload(data), "media")

    async def camera_stream(self) -> StreamingResponse:
        return await self._camera_stream_provider()
