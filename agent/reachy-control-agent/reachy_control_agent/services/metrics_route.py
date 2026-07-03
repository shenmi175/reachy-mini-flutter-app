from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from ..schemas.envelope import envelope_ok

MetricsCatalogProvider = Callable[[], Awaitable[dict[str, Any]]]
MetricsSummaryProvider = Callable[[], Awaitable[dict[str, Any]]]
MetricsRecentProvider = Callable[[str, str, str], Awaitable[dict[str, Any]]]


class MetricsRouteService:
    def __init__(
        self,
        catalog_provider: MetricsCatalogProvider,
        summary_provider: MetricsSummaryProvider,
        recent_provider: MetricsRecentProvider,
    ) -> None:
        self._catalog_provider = catalog_provider
        self._summary_provider = summary_provider
        self._recent_provider = recent_provider

    async def catalog(self) -> dict[str, Any]:
        return envelope_ok(await self._catalog_provider(), "metrics")

    async def summary(self) -> dict[str, Any]:
        return envelope_ok(await self._summary_provider(), "metrics")

    async def recent(self, view: str, range_id: str, step: str) -> dict[str, Any]:
        return envelope_ok(await self._recent_provider(view, range_id, step), "metrics")
