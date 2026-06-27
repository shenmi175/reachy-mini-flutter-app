from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel, Field

from .envelope import ApiError, ApiMeta, dump_model


class AudioRouteItem(BaseModel):
    id: str
    name: str | None = None
    kind: str | None = None
    default: bool | None = None
    available: bool | None = None
    volume: float | None = None
    isReachySpeaker: bool | None = None
    outputPcm: str | None = None

    class Config:
        extra = "allow"


class AudioRoutesPayload(BaseModel):
    routes: list[AudioRouteItem] = Field(default_factory=list)
    backend: dict[str, Any] | None = None
    defaultRouteId: str | None = None
    reachySpeakerRouteId: str | None = None
    playback: dict[str, Any] | None = None
    mixer: dict[str, Any] | None = None
    activeStream: dict[str, Any] | None = None
    audiblePathReady: bool | None = None
    errors: list[dict[str, Any]] = Field(default_factory=list)
    repairActions: list[dict[str, Any]] = Field(default_factory=list)
    timestamp: int | None = None

    class Config:
        extra = "allow"


class AudioDiagnosticsPayload(BaseModel):
    ok: bool | None = None
    backend: dict[str, Any] | None = None
    playback: dict[str, Any] | None = None
    mixer: dict[str, Any] | None = None
    connectedDevices: list[dict[str, Any]] = Field(default_factory=list)
    activeStream: dict[str, Any] | None = None
    audiblePathReady: bool | None = None
    reachySpeaker: dict[str, Any] | None = None
    alsa: Any | None = None
    errors: list[dict[str, Any]] = Field(default_factory=list)
    repairActions: list[dict[str, Any]] = Field(default_factory=list)
    timestamp: int | None = None

    class Config:
        extra = "allow"


def audio_routes_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(AudioRoutesPayload(**dict(data)))


def audio_diagnostics_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(AudioDiagnosticsPayload(**dict(data)))


class AudioRoutesEnvelope(BaseModel):
    ok: bool
    data: AudioRoutesPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"


class AudioDiagnosticsEnvelope(BaseModel):
    ok: bool
    data: AudioDiagnosticsPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
