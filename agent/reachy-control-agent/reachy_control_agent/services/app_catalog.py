from __future__ import annotations

import time
from collections.abc import Awaitable, Callable
from typing import Any

import httpx

from ..clients.daemon import current_app_status, installed_apps

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]
AppCatalogCache = dict[str, dict[str, Any]]


def initial_app_catalog_cache() -> AppCatalogCache:
    return {
        "current": {"value": None, "updated_at": 0},
        "installed": {"value": [], "updated_at": 0},
    }


def app_catalog_meta(cache: AppCatalogCache, key: str, ok: bool, now_ms: int) -> dict[str, Any]:
    cached = cache[key]
    updated_at = int(cached.get("updated_at") or 0)
    source = "daemon" if ok else "cache" if updated_at else "unavailable"
    return {
        "source": source,
        "stale": source == "cache",
        "updatedAt": updated_at or None,
        "ageMs": max(0, now_ms - updated_at) if updated_at else None,
    }


def app_catalog_error_message(payload: Any) -> str:
    if isinstance(payload, dict):
        value = payload.get("error") or payload.get("message") or payload.get("detail")
        if value:
            return str(value)
    if isinstance(payload, str) and payload:
        return payload
    return "daemon app catalog endpoint is unavailable"


async def build_app_catalog(
    client: httpx.AsyncClient,
    daemon_url: str,
    get_json: JsonGetter,
    cache: AppCatalogCache,
) -> dict[str, Any]:
    current_ok, current = await current_app_status(client, daemon_url, get_json)
    installed_ok, installed = await installed_apps(client, daemon_url, get_json)
    return build_app_catalog_from_payloads(current_ok, current, installed_ok, installed, cache)


def build_app_catalog_from_payloads(
    current_ok: bool,
    current: Any,
    installed_ok: bool,
    installed: Any,
    cache: AppCatalogCache,
    now_ms: int | None = None,
) -> dict[str, Any]:
    now_ms = int(time.time() * 1000) if now_ms is None else now_ms
    if current_ok:
        cache["current"] = {"value": current, "updated_at": now_ms}
    if installed_ok:
        cache["installed"] = {"value": installed, "updated_at": now_ms}
    current_cached = cache["current"]
    installed_cached = cache["installed"]
    stale = {
        "current": not current_ok and bool(current_cached.get("updated_at")),
        "installed": not installed_ok and bool(installed_cached.get("updated_at")),
    }
    meta = {
        "current": app_catalog_meta(cache, "current", current_ok, now_ms),
        "installed": app_catalog_meta(cache, "installed", installed_ok, now_ms),
    }
    errors = []
    if not current_ok:
        errors.append({"code": "current_app_unavailable", "message": app_catalog_error_message(current), "severity": "warn"})
    if not installed_ok:
        errors.append({"code": "installed_apps_unavailable", "message": app_catalog_error_message(installed), "severity": "warn"})
    return {
        "current": current if current_ok else current_cached.get("value"),
        "installed": installed if installed_ok else installed_cached.get("value", []),
        "stale": stale,
        "meta": meta,
        "errors": errors,
    }
