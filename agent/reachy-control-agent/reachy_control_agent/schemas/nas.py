from __future__ import annotations

from typing import Any

from pydantic import BaseModel, Field

from .envelope import ApiEnvelope, dump_model


class NasConfigRequest(BaseModel):
    enabled: bool = True
    protocol: str = Field(default="nfs", min_length=1, max_length=16)
    host: str = Field(default="", max_length=255)
    exportPath: str = Field(default="", max_length=512)
    mountPoint: str = Field(default="/mnt/reachy-media", min_length=1, max_length=256)
    label: str | None = Field(default=None, max_length=128)


class NasConfigPayload(BaseModel):
    enabled: bool
    protocol: str
    host: str
    exportPath: str
    mountPoint: str
    label: str | None = None

    class Config:
        extra = "allow"


class NasStatusPayload(BaseModel):
    ok: bool
    enabled: bool
    config: dict[str, Any]
    mounted: bool | None = None
    readable: bool | None = None
    writable: bool | None = None
    errors: list[dict[str, Any]] | None = None

    class Config:
        extra = "allow"


class NasTestPayload(BaseModel):
    ok: bool
    path: str | None = None
    bytesWritten: int | None = None
    elapsedMs: int | None = None

    class Config:
        extra = "allow"


NasEnvelope = ApiEnvelope


def nas_config_payload(data: dict[str, Any]) -> dict[str, Any]:
    return dump_model(NasConfigPayload(**data))


def nas_status_payload(data: dict[str, Any]) -> dict[str, Any]:
    return dump_model(NasStatusPayload(**data))


def nas_test_payload(data: dict[str, Any]) -> dict[str, Any]:
    return dump_model(NasTestPayload(**data))
