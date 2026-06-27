from __future__ import annotations

from typing import Any

import httpx

from .app_runtime_config import runtime_config
from .services.app_catalog import (
    app_catalog_error_message as app_catalog_error_message_from_service,
    app_catalog_meta as app_catalog_meta_from_service,
    build_app_catalog,
)


class AppCatalogRouteRuntimeMixin:
    async def app_catalog(self, client: httpx.AsyncClient) -> dict[str, Any]:
        return await build_app_catalog(client, runtime_config(self, "DAEMON_URL"), self.get_json, self.APP_CATALOG_CACHE)

    def app_catalog_meta(self, key: str, ok: bool, now_ms: int) -> dict[str, Any]:
        return app_catalog_meta_from_service(self.APP_CATALOG_CACHE, key, ok, now_ms)

    @staticmethod
    def app_catalog_error_message(payload: Any) -> str:
        return app_catalog_error_message_from_service(payload)
