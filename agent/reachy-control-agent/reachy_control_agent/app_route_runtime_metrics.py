from __future__ import annotations

from typing import Any

import httpx

from .app_runtime_config import runtime_config
from .services.netdata_metrics import metrics_catalog as metrics_catalog_from_service
from .services.netdata_metrics import metrics_recent as metrics_recent_from_service
from .services.netdata_metrics import metrics_summary as metrics_summary_from_service


class MetricsRouteRuntimeMixin:
    async def metrics_catalog(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=runtime_config(self, "TIMEOUT")) as client:
            return await metrics_catalog_from_service(client, runtime_config(self, "NETDATA_URL"))

    async def metrics_summary(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=runtime_config(self, "TIMEOUT")) as client:
            return await metrics_summary_from_service(client, runtime_config(self, "NETDATA_URL"))

    async def metrics_recent(self, view: str, range_id: str, step: str) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=runtime_config(self, "TIMEOUT")) as client:
            return await metrics_recent_from_service(
                client,
                runtime_config(self, "NETDATA_URL"),
                view=view,
                range_id=range_id,
                step=step,
            )
