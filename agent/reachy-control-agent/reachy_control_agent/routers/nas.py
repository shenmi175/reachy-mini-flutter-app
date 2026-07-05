from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.envelope import ApiEnvelope
from ..schemas.nas import NasConfigRequest
from ..services.nas_route import OperationManagerProvider, ResourceLockProvider, NasProvider, NasRouteService


def create_nas_router(
    nas_provider: NasProvider,
    operation_manager_provider: OperationManagerProvider | None = None,
    resource_locks_provider: ResourceLockProvider | None = None,
) -> APIRouter:
    router = APIRouter()
    service = NasRouteService(nas_provider, operation_manager_provider, resource_locks_provider)

    @router.get("/api/v2/nas/config", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def nas_config_v2() -> dict[str, Any]:
        return service.config()

    @router.put("/api/v2/nas/config", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def nas_update_config_v2(request: NasConfigRequest) -> dict[str, Any]:
        return service.update_config(request)

    @router.get("/api/v2/nas/status", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def nas_status_v2() -> dict[str, Any]:
        return await service.status()

    @router.post("/api/v2/nas/discover", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def nas_discover_v2() -> dict[str, Any]:
        return await service.discover()

    @router.post("/api/v2/nas/mount", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def nas_mount_v2() -> dict[str, Any]:
        return await service.mount()

    @router.post("/api/v2/nas/unmount", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def nas_unmount_v2() -> dict[str, Any]:
        return await service.unmount()

    @router.post("/api/v2/nas/test", response_model=ApiEnvelope, response_model_exclude_none=True)
    async def nas_test_v2() -> dict[str, Any]:
        return await service.read_write_test()

    return router
