from __future__ import annotations

from typing import Any

import httpx

from .snapshot_collectors import collect_snapshot_data, create_snapshot_tasks
from .snapshot_compose import compose_snapshot_payload
from .snapshot_model import SnapshotDependencies


def diagnostic_payload(ok: bool, payload: Any) -> dict[str, Any]:
    return {"ok": ok, "payload": payload}


async def build_snapshot_payload(
    client: httpx.AsyncClient,
    deps: SnapshotDependencies,
    *,
    timeout_seconds: float = 3.0,
) -> dict[str, Any]:
    tasks = create_snapshot_tasks(client, deps)
    data = await collect_snapshot_data(tasks, timeout_seconds=timeout_seconds)
    return compose_snapshot_payload(data, deps)
