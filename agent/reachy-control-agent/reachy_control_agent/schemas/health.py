from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel

from .envelope import ApiError, ApiMeta, dump_model


class HealthPayload(BaseModel):
    mode: str | None = None
    agent: dict[str, Any] | None = None
    daemon: dict[str, Any] | None = None
    testbench: dict[str, Any] | None = None
    runtime: dict[str, Any] | None = None
    diagnostics: dict[str, Any] | None = None

    class Config:
        extra = "allow"


def health_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(HealthPayload(**dict(data)))


class HealthEnvelope(BaseModel):
    ok: bool
    data: HealthPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
