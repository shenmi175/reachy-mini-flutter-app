from __future__ import annotations

import asyncio
import logging
from typing import Any
from urllib.parse import urlparse, urlunparse

import websockets
from fastapi import WebSocket, WebSocketDisconnect

LOGGER = logging.getLogger(__name__)


def daemon_webrtc_url(daemon_url: str, daemon_webrtc_url_override: str = "") -> str:
    if daemon_webrtc_url_override:
        return daemon_webrtc_url_override
    parsed = urlparse(daemon_url)
    scheme = "wss" if parsed.scheme == "https" else "ws"
    host = parsed.hostname or "127.0.0.1"
    if ":" in host and not host.startswith("["):
        host = f"[{host}]"
    return urlunparse((scheme, f"{host}:8443", "/", "", "", "")).rstrip("/")


async def run_daemon_webrtc_proxy(websocket: WebSocket, daemon_url: str) -> None:
    await websocket.accept()
    try:
        async with websockets.connect(daemon_url, ping_interval=None, max_size=None) as daemon:
            browser_to_daemon = asyncio.create_task(proxy_browser_to_daemon(websocket, daemon))
            daemon_to_browser = asyncio.create_task(proxy_daemon_to_browser(websocket, daemon))
            done, pending = await asyncio.wait(
                {browser_to_daemon, daemon_to_browser},
                return_when=asyncio.FIRST_COMPLETED,
            )
            for task in pending:
                task.cancel()
            for task in done:
                task.result()
    except WebSocketDisconnect:
        return
    except Exception as exc:  # noqa: BLE001
        LOGGER.warning(
            "daemon WebRTC proxy failed: %s",
            str(exc) or exc.__class__.__name__,
            extra={"daemon_webrtc_url": daemon_url, "error_type": exc.__class__.__name__},
        )
        try:
            await websocket.close(code=1011, reason=f"daemon WebRTC proxy failed: {str(exc)[:90]}")
        except RuntimeError:
            return


async def proxy_browser_to_daemon(websocket: WebSocket, daemon: Any) -> None:
    while True:
        message = await websocket.receive()
        if message["type"] == "websocket.disconnect":
            await daemon.close()
            return
        if message.get("text") is not None:
            await daemon.send(message["text"])
        elif message.get("bytes") is not None:
            await daemon.send(message["bytes"])


async def proxy_daemon_to_browser(websocket: WebSocket, daemon: Any) -> None:
    async for message in daemon:
        if isinstance(message, bytes):
            await websocket.send_bytes(message)
        else:
            await websocket.send_text(message)
