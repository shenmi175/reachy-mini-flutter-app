from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel

from .envelope import ApiError, ApiMeta, dump_model


class SnapshotPayload(BaseModel):
    timestamp: Any | None = None
    robot: dict[str, Any] | None = None
    daemon: dict[str, Any] | None = None
    testbench: dict[str, Any] | None = None
    media: dict[str, Any] | None = None
    moves: dict[str, Any] | None = None
    look: dict[str, Any] | None = None
    system: dict[str, Any] | None = None
    metrics: dict[str, Any] | None = None
    features: dict[str, Any] | None = None
    diagnostics: dict[str, Any] | None = None

    class Config:
        extra = "allow"


def snapshot_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(SnapshotPayload(**dict(data)))


class SnapshotEnvelope(BaseModel):
    ok: bool
    data: SnapshotPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
