from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.snapshot import SnapshotEnvelope
from ..services.snapshot_route import SnapshotProvider, SnapshotRouteService


def create_snapshot_router(snapshot_provider: SnapshotProvider) -> APIRouter:
    router = APIRouter()
    service = SnapshotRouteService(snapshot_provider)

    @router.get("/api/v2/snapshot", response_model=SnapshotEnvelope, response_model_exclude_none=True)
    async def snapshot_v2() -> dict[str, Any]:
        return await service.snapshot()

    return router
