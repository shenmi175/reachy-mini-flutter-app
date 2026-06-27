from __future__ import annotations

from collections.abc import Callable
from typing import Any

from ..bluetooth_audio import BluetoothAudioService
from ..schemas.audio import audio_diagnostics_payload, audio_routes_payload
from ..schemas.envelope import envelope_ok

BluetoothAudioProvider = Callable[[], BluetoothAudioService]


class AudioRouteService:
    def __init__(self, bluetooth_audio_provider: BluetoothAudioProvider) -> None:
        self._bluetooth_audio_provider = bluetooth_audio_provider

    async def routes(self) -> dict[str, Any]:
        return envelope_ok(audio_routes_payload(await self._service().audio_routes()), "audio")

    async def diagnostics(self) -> dict[str, Any]:
        return envelope_ok(audio_diagnostics_payload(await self._service().audio_diagnostics()), "audio")

    def _service(self) -> BluetoothAudioService:
        return self._bluetooth_audio_provider()
