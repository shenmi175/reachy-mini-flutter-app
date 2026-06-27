from __future__ import annotations

import asyncio
from typing import Any, Awaitable, Callable

import httpx

from ..clients.daemon import daemon_status
from ..clients.testbench import connection_status

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]


def _format_error(value: Any) -> str:
    if isinstance(value, BaseException):
        return str(value) or value.__class__.__name__
    if isinstance(value, dict):
        for key in ("error", "detail", "message"):
            detail = value.get(key)
            if detail:
                return str(detail)
    return str(value)


async def _safe_probe(name: str, probe: Awaitable[tuple[bool, Any]]) -> tuple[bool, Any]:
    try:
        return await probe
    except Exception as exc:  # noqa: BLE001
        return False, {"error": _format_error(exc), "source": name}


async def build_health_payload(
    client: httpx.AsyncClient,
    get_json: JsonGetter,
    daemon_url: str,
    testbench_url: str,
    version: str,
    timestamp: int,
) -> dict[str, Any]:
    daemon_task = asyncio.create_task(_safe_probe("daemon", daemon_status(client, daemon_url, get_json)))
    testbench_task = asyncio.create_task(_safe_probe("testbench", connection_status(client, testbench_url, get_json)))
    daemon_ok, daemon = await daemon_task
    testbench_ok, testbench = await testbench_task
    mode = "active"
    if daemon_ok and isinstance(daemon, dict) and daemon.get("state") == "stopped":
        mode = "deep_standby"
    elif not daemon_ok:
        mode = "daemon_unreachable"
    issues: list[dict[str, Any]] = []
    if not daemon_ok:
        issues.append({"source": "daemon", "error": _format_error(daemon), "critical": True})
    if not testbench_ok:
        issues.append({"source": "testbench", "error": _format_error(testbench), "critical": False})
    return {
        "ok": True,
        "degraded": bool(issues),
        "issues": issues,
        "version": version,
        "mode": mode,
        "daemonReachable": daemon_ok,
        "testbenchReachable": testbench_ok,
        "timestamp": timestamp,
        "sources": {
            "daemon": {"url": daemon_url, "status": daemon},
            "testbench": {"url": testbench_url, "status": testbench},
        },
    }
