from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.look import LookModesEnvelope, LookStatusEnvelope
from ..services.look_route import LookModesProvider, LookRouteService, LookStatusProvider


def create_look_router(
    status_provider: LookStatusProvider,
    modes_provider: LookModesProvider,
) -> APIRouter:
    router = APIRouter()
    service = LookRouteService(status_provider, modes_provider)

    @router.get("/api/v2/look/status", response_model=LookStatusEnvelope, response_model_exclude_none=True)
    async def look_status_v2() -> dict[str, Any]:
        return await service.status()

    @router.get("/api/v2/look/modes", response_model=LookModesEnvelope, response_model_exclude_none=True)
    async def look_modes_v2() -> dict[str, Any]:
        return service.modes()

    return router
