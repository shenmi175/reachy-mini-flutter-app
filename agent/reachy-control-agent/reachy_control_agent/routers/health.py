from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.health import HealthEnvelope
from ..services.health_route import HealthProvider, HealthRouteService


def create_health_router(health_provider: HealthProvider) -> APIRouter:
    router = APIRouter()
    service = HealthRouteService(health_provider)

    @router.get("/api/v2/health", response_model=HealthEnvelope, response_model_exclude_none=True)
    async def health_v2() -> dict[str, Any]:
        return await service.health()

    return router
