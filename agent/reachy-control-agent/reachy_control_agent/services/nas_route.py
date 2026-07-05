from __future__ import annotations

import asyncio
from collections.abc import Callable
from typing import Any

from fastapi import HTTPException

from ..schemas.envelope import envelope_error, envelope_ok
from ..schemas.nas import NasConfigRequest, nas_config_payload, nas_status_payload, nas_test_payload
from .concurrency import (
    OperationManager,
    ResourceLockRegistry,
    mount_key,
    nas_global_key,
)
from .nas import NasService

NasProvider = Callable[[], NasService]
OperationManagerProvider = Callable[[], Any]
ResourceLockProvider = Callable[[], Any]


class NasRouteService:
    def __init__(
        self,
        nas_provider: NasProvider,
        operation_manager_provider: OperationManagerProvider | None = None,
        resource_locks_provider: ResourceLockProvider | None = None,
        route_timeout_seconds: float = 8.0,
    ) -> None:
        self._nas_provider = nas_provider
        self._local_operation_manager = OperationManager()
        self._operation_manager_provider = operation_manager_provider
        self._local_resource_locks = ResourceLockRegistry()
        self._resource_locks_provider = resource_locks_provider
        self._route_timeout_seconds = route_timeout_seconds

    def config(self) -> dict[str, Any]:
        return envelope_ok(nas_config_payload(self._service().get_config()), "nas")

    def update_config(self, request: NasConfigRequest) -> dict[str, Any]:
        try:
            data = self._service().update_config(request)
        except HTTPException as exc:
            return _http_exception_envelope(exc)
        return envelope_ok(nas_config_payload(data), "nas")

    async def status(self) -> dict[str, Any]:
        return await self._status_call("nas_status_timeout", "NAS status timed out", self._service().status)

    async def discover(self) -> dict[str, Any]:
        return await self._status_call("nas_discover_timeout", "NAS discovery timed out", self._service().discover)

    async def mount(self) -> dict[str, Any]:
        return await self._submit_control_operation("nas.mount", self._service().mount, nas_status_payload)

    async def unmount(self) -> dict[str, Any]:
        return await self._submit_control_operation("nas.unmount", self._service().unmount, nas_status_payload)

    async def read_write_test(self) -> dict[str, Any]:
        return await self._submit_control_operation("nas.read_write_test", self._service().read_write_test, nas_test_payload)

    async def _submit_control_operation(
        self,
        kind: str,
        fn: Callable[[], dict[str, Any]],
        payload_fn: Callable[[dict[str, Any]], dict[str, Any]],
    ) -> dict[str, Any]:
        try:
            config = self._service().get_config()
            resource_key = mount_key(str(config.get("mountPoint") or "default"))
        except HTTPException as exc:
            return _http_exception_envelope(exc)
        except Exception as exc:  # noqa: BLE001
            return envelope_error("nas_operation_failed", str(exc) or exc.__class__.__name__, "nas")

        async def work() -> dict[str, Any]:
            async with self._locks().acquire(nas_global_key(), resource_key):
                data = await asyncio.to_thread(fn)
            return payload_fn(data)

        operation = await self._operations().submit(
            module="nas",
            kind=kind,
            resource_key=resource_key,
            work=work,
            dedupe=True,
        )
        return envelope_ok(operation, "nas")

    async def _status_call(self, timeout_code: str, timeout_message: str, fn: Callable[[], dict[str, Any]]) -> dict[str, Any]:
        try:
            data = await asyncio.wait_for(asyncio.to_thread(fn), timeout=self._route_timeout_seconds)
        except TimeoutError:
            return envelope_error(timeout_code, timeout_message, "nas")
        except HTTPException as exc:
            return _http_exception_envelope(exc)
        except Exception as exc:  # noqa: BLE001
            return envelope_error("nas_status_failed", str(exc) or exc.__class__.__name__, "nas")
        return envelope_ok(nas_status_payload(data), "nas")

    def _service(self) -> NasService:
        return self._nas_provider()

    def _operations(self) -> OperationManager:
        manager = self._operation_manager_provider() if self._operation_manager_provider else None
        return manager if isinstance(manager, OperationManager) else self._local_operation_manager

    def _locks(self) -> ResourceLockRegistry:
        locks = self._resource_locks_provider() if self._resource_locks_provider else None
        return locks if isinstance(locks, ResourceLockRegistry) else self._local_resource_locks


def _http_exception_envelope(exc: HTTPException) -> dict[str, Any]:
    detail = exc.detail
    if isinstance(detail, dict):
        return envelope_error(
            str(detail.get("code") or "nas_error"),
            str(detail.get("message") or "NAS operation failed"),
            "nas",
            detail=dict(detail),
        )
    return envelope_error("nas_error", str(detail or "NAS operation failed"), "nas", detail={"statusCode": exc.status_code, "detail": detail})
