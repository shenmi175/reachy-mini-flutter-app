from __future__ import annotations

from collections.abc import Callable
from typing import Any

from fastapi import APIRouter

from ..schemas.envelope import ApiEnvelope, envelope_error, envelope_ok
from ..services.concurrency import OperationManager

OperationManagerProvider = Callable[[], Any]


def create_operations_router(operation_manager_provider: OperationManagerProvider) -> APIRouter:
    router = APIRouter()

    @router.get("/api/v2/operations/{operation_id}", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def operation_status_v2(operation_id: str) -> dict[str, Any]:
        manager = operation_manager_provider()
        if not isinstance(manager, OperationManager):
            return envelope_error("operation_manager_unavailable", "Operation manager is unavailable", "operations")
        payload = await manager.get(operation_id)
        if payload is None:
            return envelope_error(
                "operation_not_found",
                "Operation was not found",
                "operations",
                detail={"operationId": operation_id},
            )
        return envelope_ok(payload, "operations")

    return router
