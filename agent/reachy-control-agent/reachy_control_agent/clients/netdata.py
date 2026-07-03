from __future__ import annotations

from typing import Any

import httpx


def _join_url(base_url: str, path: str) -> str:
    return f"{base_url.rstrip('/')}/{path.lstrip('/')}"


async def netdata_json(
    client: httpx.AsyncClient,
    base_url: str,
    path: str,
    *,
    params: dict[str, Any] | None = None,
) -> tuple[bool, Any]:
    try:
        response = await client.get(_join_url(base_url, path), params=params)
        response.raise_for_status()
        return True, response.json()
    except Exception as exc:  # noqa: BLE001
        return False, {"error": str(exc) or exc.__class__.__name__}


async def netdata_info(client: httpx.AsyncClient, base_url: str) -> tuple[bool, Any]:
    return await netdata_json(client, base_url, "/api/v1/info")


async def netdata_charts(client: httpx.AsyncClient, base_url: str) -> tuple[bool, Any]:
    return await netdata_json(client, base_url, "/api/v1/charts")


async def netdata_data(
    client: httpx.AsyncClient,
    base_url: str,
    chart: str,
    *,
    after_seconds: int,
    points: int,
    group: str = "average",
) -> tuple[bool, Any]:
    return await netdata_json(
        client,
        base_url,
        "/api/v1/data",
        params={
            "chart": chart,
            "after": -abs(after_seconds),
            "points": max(1, points),
            "group": group,
            "format": "json",
            "options": "seconds",
        },
    )
