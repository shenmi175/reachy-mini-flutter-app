from __future__ import annotations

import asyncio
import inspect
import uuid
from collections import OrderedDict
from collections.abc import Awaitable, Callable
from contextlib import asynccontextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from fastapi import HTTPException

from ..schemas.envelope import now_ms

OperationWork = Callable[[], Awaitable[Any] | Any]


class OperationFailed(Exception):
    def __init__(self, code: str, message: str, detail: Any | None = None) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.detail = detail


@dataclass
class OperationRecord:
    operation_id: str
    module: str
    kind: str
    resource_key: str
    status: str = "queued"
    created_at: int = 0
    updated_at: int = 0
    started_at: int | None = None
    finished_at: int | None = None
    result: Any | None = None
    error: dict[str, Any] | None = None

    def accepted_payload(self) -> dict[str, Any]:
        return {
            "operationId": self.operation_id,
            "module": self.module,
            "kind": self.kind,
            "resourceKey": self.resource_key,
            "status": self.status,
            "pollUrl": f"/api/v2/operations/{self.operation_id}",
            "accepted": True,
        }

    def status_payload(self) -> dict[str, Any]:
        payload = self.accepted_payload()
        payload.update(
            {
                "createdAt": self.created_at,
                "updatedAt": self.updated_at,
                "startedAt": self.started_at,
                "finishedAt": self.finished_at,
                "result": self.result,
                "error": self.error,
            }
        )
        return {key: value for key, value in payload.items() if value is not None}


class OperationManager:
    def __init__(self, completed_limit: int = 100) -> None:
        self._completed_limit = max(1, completed_limit)
        self._records: OrderedDict[str, OperationRecord] = OrderedDict()
        self._active_by_key: dict[tuple[str, str, str], str] = {}
        self._tasks: dict[str, asyncio.Task[None]] = {}
        self._lock = asyncio.Lock()

    async def submit(
        self,
        *,
        module: str,
        kind: str,
        resource_key: str,
        work: OperationWork,
        dedupe: bool = True,
    ) -> dict[str, Any]:
        active_key = (module, kind, resource_key)
        async with self._lock:
            if dedupe:
                existing_id = self._active_by_key.get(active_key)
                if existing_id:
                    existing = self._records.get(existing_id)
                    if existing and existing.status in {"queued", "running"}:
                        return existing.accepted_payload()
            timestamp = now_ms()
            operation_id = uuid.uuid4().hex
            record = OperationRecord(
                operation_id=operation_id,
                module=module,
                kind=kind,
                resource_key=resource_key,
                created_at=timestamp,
                updated_at=timestamp,
            )
            self._records[operation_id] = record
            self._active_by_key[active_key] = operation_id
            task = asyncio.create_task(self._run(operation_id, active_key, work))
            self._tasks[operation_id] = task
            return record.accepted_payload()

    async def get(self, operation_id: str) -> dict[str, Any] | None:
        async with self._lock:
            record = self._records.get(operation_id)
            return record.status_payload() if record else None

    async def wait(self, operation_id: str, timeout: float | None = None) -> dict[str, Any] | None:
        async with self._lock:
            task = self._tasks.get(operation_id)
        if task:
            await asyncio.wait_for(asyncio.shield(task), timeout=timeout)
        return await self.get(operation_id)

    async def _run(self, operation_id: str, active_key: tuple[str, str, str], work: OperationWork) -> None:
        await self._mark_running(operation_id)
        try:
            value = work()
            result = await value if inspect.isawaitable(value) else value
        except Exception as exc:  # noqa: BLE001
            await self._mark_failed(operation_id, active_key, _operation_error(exc))
            return
        await self._mark_succeeded(operation_id, active_key, result)

    async def _mark_running(self, operation_id: str) -> None:
        async with self._lock:
            record = self._records.get(operation_id)
            if not record:
                return
            timestamp = now_ms()
            record.status = "running"
            record.started_at = timestamp
            record.updated_at = timestamp

    async def _mark_succeeded(self, operation_id: str, active_key: tuple[str, str, str], result: Any) -> None:
        async with self._lock:
            record = self._records.get(operation_id)
            if not record:
                return
            timestamp = now_ms()
            record.status = "succeeded"
            record.result = result
            record.updated_at = timestamp
            record.finished_at = timestamp
            self._active_by_key.pop(active_key, None)
            self._prune_completed()

    async def _mark_failed(self, operation_id: str, active_key: tuple[str, str, str], error: dict[str, Any]) -> None:
        async with self._lock:
            record = self._records.get(operation_id)
            if not record:
                return
            timestamp = now_ms()
            record.status = "failed"
            record.error = error
            record.updated_at = timestamp
            record.finished_at = timestamp
            self._active_by_key.pop(active_key, None)
            self._prune_completed()

    def _prune_completed(self) -> None:
        completed_ids = [
            operation_id
            for operation_id, record in self._records.items()
            if record.status in {"succeeded", "failed"}
        ]
        excess = len(completed_ids) - self._completed_limit
        for operation_id in completed_ids[: max(0, excess)]:
            self._records.pop(operation_id, None)
            self._tasks.pop(operation_id, None)


class ResourceLockRegistry:
    def __init__(self) -> None:
        self._locks: dict[str, asyncio.Lock] = {}
        self._registry_lock = asyncio.Lock()

    @asynccontextmanager
    async def acquire(self, *resource_keys: str) -> Any:
        keys = _ordered_resource_keys(resource_keys)
        locks = [await self._lock_for(key) for key in keys]
        acquired: list[asyncio.Lock] = []
        try:
            for lock in locks:
                await lock.acquire()
                acquired.append(lock)
            yield
        finally:
            for lock in reversed(acquired):
                lock.release()

    async def _lock_for(self, resource_key: str) -> asyncio.Lock:
        async with self._registry_lock:
            lock = self._locks.get(resource_key)
            if lock is None:
                lock = asyncio.Lock()
                self._locks[resource_key] = lock
            return lock


def nas_global_key() -> str:
    return "nas-global"


def mount_key(path: str | Path) -> str:
    return f"mount:{_path_key(path)}"


def recording_key(identifier: str | None = None) -> str:
    value = (identifier or "default").rstrip("/") or "default"
    return f"recording:{value}"


def media_root_key(path: str | Path) -> str:
    return f"media-root:{_path_key(path)}"


def _operation_error(exc: Exception) -> dict[str, Any]:
    if isinstance(exc, OperationFailed):
        return _error_payload(exc.code, exc.message, exc.detail)
    if isinstance(exc, HTTPException):
        detail = exc.detail
        if isinstance(detail, dict):
            return _error_payload(
                str(detail.get("code") or "operation_http_error"),
                str(detail.get("message") or "Operation failed"),
                dict(detail),
            )
        return _error_payload(
            "operation_http_error",
            str(detail or "Operation failed"),
            {"statusCode": exc.status_code, "detail": detail},
        )
    return _error_payload("operation_failed", str(exc) or exc.__class__.__name__)


def _error_payload(code: str, message: str, detail: Any | None = None) -> dict[str, Any]:
    payload: dict[str, Any] = {"code": code, "message": message}
    if detail is not None:
        payload["detail"] = detail
    return payload


def _ordered_resource_keys(resource_keys: tuple[str, ...]) -> list[str]:
    return sorted(set(resource_keys), key=lambda key: (_resource_rank(key), key))


def _resource_rank(resource_key: str) -> int:
    if resource_key == "nas-global":
        return 0
    if resource_key.startswith("mount:"):
        return 1
    if resource_key.startswith("recording:"):
        return 2
    if resource_key.startswith("media-root:"):
        return 3
    return 99


def _path_key(path: str | Path) -> str:
    raw = str(path).replace("\\", "/").rstrip("/")
    return raw or "/"
