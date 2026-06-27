from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel

from .envelope import ApiError, ApiMeta, dump_model


class LookStatusPayload(BaseModel):
    available: bool | None = None
    ready: bool | None = None
    active: bool | None = None
    mode: str | None = None
    target: dict[str, Any] | None = None
    current: dict[str, Any] | None = None
    limits: dict[str, Any] | None = None
    errors: list[dict[str, Any]] | None = None
    timestamp: int | None = None

    class Config:
        extra = "allow"


class LookModeDescriptor(BaseModel):
    id: str
    label: str | None = None
    description: str | None = None

    class Config:
        extra = "allow"


class LookModesPayload(BaseModel):
    modes: list[LookModeDescriptor] | None = None
    defaultMode: str | None = None

    class Config:
        extra = "allow"


def look_status_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(LookStatusPayload(**dict(data)))


def look_modes_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(LookModesPayload(**dict(data)))


class LookStatusEnvelope(BaseModel):
    ok: bool
    data: LookStatusPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"


class LookModesEnvelope(BaseModel):
    ok: bool
    data: LookModesPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
