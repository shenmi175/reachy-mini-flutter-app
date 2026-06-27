from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from ..schemas.envelope import envelope_ok
from ..schemas.health import health_payload

HealthProvider = Callable[[], Awaitable[dict[str, Any]]]


class HealthRouteService:
    def __init__(self, health_provider: HealthProvider) -> None:
        self._health_provider = health_provider

    async def health(self) -> dict[str, Any]:
        return envelope_ok(health_payload(await self._health_provider()), "health")
