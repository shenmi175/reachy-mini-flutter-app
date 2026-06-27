from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel, Field

from .envelope import ApiError, ApiMeta, dump_model


class BluetoothPairingState(BaseModel):
    active: bool | None = None
    expiresAt: float | None = None
    secondsRemaining: int | None = None
    timeoutSeconds: int | None = None
    agentActive: bool | None = None
    agentCapability: str | None = None
    latestRequest: dict[str, Any] | None = None

    class Config:
        extra = "allow"


class BluetoothDevicePayload(BaseModel):
    address: str
    name: str | None = None
    alias: str | None = None
    paired: bool | None = None
    trusted: bool | None = None
    connected: bool | None = None
    activeAudio: bool | None = None
    audioProfile: str | None = None
    blocked: bool | None = None
    supportsA2dp: bool | None = None
    capabilities: list[str] = Field(default_factory=list)
    uuids: list[str] = Field(default_factory=list)
    battery: int | None = None

    class Config:
        extra = "allow"


class BluetoothStatusPayload(BaseModel):
    available: bool | None = None
    controller: dict[str, Any] | None = None
    backend: dict[str, Any] | None = None
    pairing: BluetoothPairingState | None = None
    connectedDevices: list[BluetoothDevicePayload] = Field(default_factory=list)
    devices: list[BluetoothDevicePayload] = Field(default_factory=list)
    errors: list[dict[str, Any]] = Field(default_factory=list)
    repairActions: list[dict[str, Any]] = Field(default_factory=list)
    timestamp: int | None = None

    class Config:
        extra = "allow"


class BluetoothDevicesPayload(BaseModel):
    devices: list[BluetoothDevicePayload] = Field(default_factory=list)
    errors: list[dict[str, Any]] = Field(default_factory=list)
    timestamp: int | None = None

    class Config:
        extra = "allow"


def bluetooth_status_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(BluetoothStatusPayload(**dict(data)))


def bluetooth_devices_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(BluetoothDevicesPayload(**dict(data)))


class BluetoothStatusEnvelope(BaseModel):
    ok: bool
    data: BluetoothStatusPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"


class BluetoothDevicesEnvelope(BaseModel):
    ok: bool
    data: BluetoothDevicesPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
