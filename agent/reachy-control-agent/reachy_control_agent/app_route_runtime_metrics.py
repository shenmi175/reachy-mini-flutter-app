from __future__ import annotations

from typing import Any

import httpx

from .app_runtime_config import runtime_config
from .services.netdata_metrics import metrics_catalog as metrics_catalog_from_service
from .services.netdata_metrics import metrics_recent as metrics_recent_from_service
from .services.netdata_metrics import metrics_summary as metrics_summary_from_service


class MetricsRouteRuntimeMixin:
    def _netdata_client(self) -> httpx.AsyncClient:
        state = self.APP_RUNTIME_STATE
        client = state.netdata_http_client
        if client is None or client.is_closed:
            client = httpx.AsyncClient(
                timeout=runtime_config(self, "TIMEOUT"),
                limits=httpx.Limits(max_connections=8, max_keepalive_connections=4),
            )
            state.netdata_http_client = client
        return client

    async def close_metrics_client(self) -> None:
        state = self.APP_RUNTIME_STATE
        client = state.netdata_http_client
        state.netdata_http_client = None
        if client is not None and not client.is_closed:
            await client.aclose()

    async def metrics_catalog(self) -> dict[str, Any]:
        return await metrics_catalog_from_service(self._netdata_client(), runtime_config(self, "NETDATA_URL"))

    async def metrics_summary(self) -> dict[str, Any]:
        return await metrics_summary_from_service(self._netdata_client(), runtime_config(self, "NETDATA_URL"))

    async def metrics_recent(self, view: str, range_id: str, step: str) -> dict[str, Any]:
        return await metrics_recent_from_service(
            self._netdata_client(),
            runtime_config(self, "NETDATA_URL"),
            view=view,
            range_id=range_id,
            step=step,
        )
