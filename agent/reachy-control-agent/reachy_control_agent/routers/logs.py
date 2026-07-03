from __future__ import annotations

from fastapi import APIRouter, Query

from ..services.machine_logs import MachineLogService


def create_logs_router(service: MachineLogService | None = None) -> APIRouter:
    router = APIRouter(tags=["logs"])
    log_service = service or MachineLogService()

    @router.get("/api/v2/logs/recent")
    async def recent_logs(
        limit: int = Query(80, ge=1, le=200),
        since_id: str | None = None,
    ) -> dict:
        return await log_service.recent(limit=limit, since_id=since_id)

    return router
