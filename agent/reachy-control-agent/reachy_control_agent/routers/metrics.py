from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Query

from ..schemas.metrics import MetricsEnvelope
from ..services.metrics_route import MetricsCatalogProvider, MetricsRecentProvider, MetricsRouteService, MetricsSummaryProvider


def create_metrics_router(
    catalog_provider: MetricsCatalogProvider,
    summary_provider: MetricsSummaryProvider,
    recent_provider: MetricsRecentProvider,
) -> APIRouter:
    router = APIRouter()
    service = MetricsRouteService(catalog_provider, summary_provider, recent_provider)

    @router.get("/api/v2/metrics/catalog", response_model=MetricsEnvelope, response_model_exclude_none=True)
    async def metrics_catalog_v2() -> dict[str, Any]:
        return await service.catalog()

    @router.get("/api/v2/metrics/summary", response_model=MetricsEnvelope, response_model_exclude_none=True)
    async def metrics_summary_v2() -> dict[str, Any]:
        return await service.summary()

    @router.get("/api/v2/metrics/recent", response_model=MetricsEnvelope, response_model_exclude_none=True)
    async def metrics_recent_v2(
        view: str = Query(default="overview"),
        range: str = Query(default="live"),  # noqa: A002
        step: str = Query(default="auto"),
    ) -> dict[str, Any]:
        return await service.recent(view, range, step)

    return router
