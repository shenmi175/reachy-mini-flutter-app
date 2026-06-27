from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

import httpx
from fastapi import HTTPException

from ..clients.daemon import runtime_mode as runtime_mode_from_client

RuntimeModeProvider = Callable[[], Awaitable[str]]
JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]


async def read_runtime_mode(client: httpx.AsyncClient, daemon_url: str, get_json: JsonGetter) -> str:
    return await runtime_mode_from_client(client, daemon_url, get_json)


async def reject_deep_standby(runtime_mode: RuntimeModeProvider, message: str) -> None:
    if await runtime_mode() == "deep_standby":
        raise HTTPException(status_code=409, detail={"code": "deep_standby", "message": message})
