from __future__ import annotations

import asyncio
from collections.abc import Callable
from typing import Any

from ..bluetooth_audio import BluetoothAudioService
from ..schemas.bluetooth import bluetooth_devices_payload, bluetooth_status_payload
from ..schemas.envelope import envelope_error, envelope_ok

BluetoothAudioProvider = Callable[[], BluetoothAudioService]


class BluetoothRouteService:
    def __init__(self, bluetooth_audio_provider: BluetoothAudioProvider, route_timeout_seconds: float = 3.0) -> None:
        self._bluetooth_audio_provider = bluetooth_audio_provider
        self._route_timeout_seconds = route_timeout_seconds

    async def status(self) -> dict[str, Any]:
        try:
            data = await asyncio.wait_for(
                self._service().bluetooth_status(),
                timeout=self._route_timeout_seconds,
            )
        except TimeoutError:
            return envelope_error("bluetooth_status_timeout", "Bluetooth status timed out", "bluetooth")
        except Exception as exc:  # noqa: BLE001
            return envelope_error("bluetooth_status_error", str(exc) or exc.__class__.__name__, "bluetooth")
        return envelope_ok(bluetooth_status_payload(data), "bluetooth")

    async def devices(self) -> dict[str, Any]:
        try:
            data = await asyncio.wait_for(
                self._service().bluetooth_devices(),
                timeout=self._route_timeout_seconds,
            )
        except TimeoutError:
            return envelope_error("bluetooth_devices_timeout", "Bluetooth devices timed out", "bluetooth")
        except Exception as exc:  # noqa: BLE001
            return envelope_error("bluetooth_devices_error", str(exc) or exc.__class__.__name__, "bluetooth")
        return envelope_ok(bluetooth_devices_payload(data), "bluetooth")

    def _service(self) -> BluetoothAudioService:
        return self._bluetooth_audio_provider()
