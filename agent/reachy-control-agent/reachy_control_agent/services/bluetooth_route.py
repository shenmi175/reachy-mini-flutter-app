from __future__ import annotations

from collections.abc import Callable
from typing import Any

from ..bluetooth_audio import BluetoothAudioService
from ..schemas.bluetooth import bluetooth_devices_payload, bluetooth_status_payload
from ..schemas.envelope import envelope_ok

BluetoothAudioProvider = Callable[[], BluetoothAudioService]


class BluetoothRouteService:
    def __init__(self, bluetooth_audio_provider: BluetoothAudioProvider) -> None:
        self._bluetooth_audio_provider = bluetooth_audio_provider

    async def status(self) -> dict[str, Any]:
        return envelope_ok(bluetooth_status_payload(await self._service().bluetooth_status()), "bluetooth")

    async def devices(self) -> dict[str, Any]:
        return envelope_ok(bluetooth_devices_payload(await self._service().bluetooth_devices()), "bluetooth")

    def _service(self) -> BluetoothAudioService:
        return self._bluetooth_audio_provider()
