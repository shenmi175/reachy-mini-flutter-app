from __future__ import annotations

import asyncio
from collections.abc import Callable
from typing import Any

from ..bluetooth_audio import BluetoothAudioService
from ..schemas.audio import audio_diagnostics_payload, audio_routes_payload
from ..schemas.envelope import envelope_error, envelope_ok

BluetoothAudioProvider = Callable[[], BluetoothAudioService]


class AudioRouteService:
    def __init__(self, bluetooth_audio_provider: BluetoothAudioProvider, route_timeout_seconds: float = 3.0) -> None:
        self._bluetooth_audio_provider = bluetooth_audio_provider
        self._route_timeout_seconds = route_timeout_seconds

    async def routes(self) -> dict[str, Any]:
        try:
            data = await asyncio.wait_for(
                self._service().audio_routes(),
                timeout=self._route_timeout_seconds,
            )
        except TimeoutError:
            return envelope_error("audio_routes_timeout", "Audio routes timed out", "audio")
        except Exception as exc:  # noqa: BLE001
            return envelope_error("audio_routes_error", str(exc) or exc.__class__.__name__, "audio")
        return envelope_ok(audio_routes_payload(data), "audio")

    async def diagnostics(self) -> dict[str, Any]:
        try:
            data = await asyncio.wait_for(
                self._service().audio_diagnostics(),
                timeout=self._route_timeout_seconds,
            )
        except TimeoutError:
            return envelope_error("audio_diagnostics_timeout", "Audio diagnostics timed out", "audio")
        except Exception as exc:  # noqa: BLE001
            return envelope_error("audio_diagnostics_error", str(exc) or exc.__class__.__name__, "audio")
        return envelope_ok(audio_diagnostics_payload(data), "audio")

    def _service(self) -> BluetoothAudioService:
        return self._bluetooth_audio_provider()
