from __future__ import annotations

from collections.abc import Awaitable, Callable

from fastapi import APIRouter, WebSocket

WebSocketHandler = Callable[[WebSocket], Awaitable[None]]


def create_live_router(live_handler: WebSocketHandler, daemon_webrtc_handler: WebSocketHandler) -> APIRouter:
    router = APIRouter()

    @router.websocket("/ws/v2/live")
    async def ws_live_v2(websocket: WebSocket) -> None:
        await live_handler(websocket)

    @router.websocket("/ws/v2/daemon-webrtc")
    async def ws_daemon_webrtc_v2(websocket: WebSocket) -> None:
        await daemon_webrtc_handler(websocket)

    return router
