from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from ..schemas.envelope import envelope_ok
from ..schemas.snapshot import snapshot_payload

SnapshotProvider = Callable[[], Awaitable[dict[str, Any]]]


class SnapshotRouteService:
    def __init__(self, snapshot_provider: SnapshotProvider) -> None:
        self._snapshot_provider = snapshot_provider

    async def snapshot(self) -> dict[str, Any]:
        return envelope_ok(snapshot_payload(await self._snapshot_provider()), "snapshot")
