from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel

from .envelope import ApiError, ApiMeta, dump_model


class MoveDescriptor(BaseModel):
    id: str | None = None
    name: str | None = None
    type: str | None = None
    category: str | None = None
    label: str | None = None
    tags: list[str] | None = None

    class Config:
        extra = "allow"


class MovesPayload(BaseModel):
    items: list[MoveDescriptor] | None = None
    categories: list[dict[str, Any]] | None = None
    stats: dict[str, Any] | None = None
    errors: list[dict[str, Any]] | None = None
    timestamp: int | None = None

    class Config:
        extra = "allow"


class MoveSimulationPayload(BaseModel):
    type: str | None = None
    name: str | None = None
    frames: list[Any] | None = None
    duration: float | None = None

    class Config:
        extra = "allow"


def moves_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(MovesPayload(**dict(data)))


def move_simulation_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(MoveSimulationPayload(**dict(data)))


class MovesEnvelope(BaseModel):
    ok: bool
    data: MovesPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
