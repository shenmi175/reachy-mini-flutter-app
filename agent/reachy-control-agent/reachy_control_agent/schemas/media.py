from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel

from .envelope import ApiError, ApiMeta, dump_model


class CameraDescriptor(BaseModel):
    name: str | None = None
    id: str | None = None
    label: str | None = None
    available: bool | None = None
    width: int | None = None
    height: int | None = None
    fps: float | None = None
    resolution: dict[str, Any] | None = None
    streamUrl: str | None = None

    class Config:
        extra = "allow"


class CamerasPayload(BaseModel):
    cameras: list[CameraDescriptor] | None = None
    defaultCamera: str | None = None
    errors: list[dict[str, Any]] | None = None
    timestamp: int | None = None

    class Config:
        extra = "allow"


def cameras_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(CamerasPayload(**dict(data)))


class CamerasEnvelope(BaseModel):
    ok: bool
    data: CamerasPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
