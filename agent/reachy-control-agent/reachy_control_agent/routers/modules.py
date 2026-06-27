from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.modules import ModulesEnvelope
from ..services.modules_route import ModulesRouteService

router = APIRouter()
service = ModulesRouteService()


@router.get("/api/v2/modules", response_model=ModulesEnvelope, response_model_exclude_none=True)
async def modules_v2() -> dict[str, Any]:
    return service.modules()
