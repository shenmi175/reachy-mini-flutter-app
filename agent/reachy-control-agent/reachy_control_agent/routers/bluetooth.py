from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.bluetooth import BluetoothDevicesEnvelope, BluetoothStatusEnvelope
from ..services.bluetooth_route import BluetoothAudioProvider, BluetoothRouteService


def create_bluetooth_router(
    bluetooth_audio_provider: BluetoothAudioProvider,
) -> APIRouter:
    router = APIRouter()
    service = BluetoothRouteService(bluetooth_audio_provider)

    @router.get("/api/v2/bluetooth/status", response_model=BluetoothStatusEnvelope, response_model_exclude_none=True)
    async def bluetooth_status_v2() -> dict[str, Any]:
        return await service.status()

    @router.get("/api/v2/bluetooth/devices", response_model=BluetoothDevicesEnvelope, response_model_exclude_none=True)
    async def bluetooth_devices_v2() -> dict[str, Any]:
        return await service.devices()

    return router
