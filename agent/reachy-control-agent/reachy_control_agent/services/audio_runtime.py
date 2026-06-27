from __future__ import annotations

from typing import Any, Callable

from .audio import detect_reachy_speaker_files, libspa_bluetooth_present
from .audio_backend import detect_audio_backend
from .audio_playback import bluealsa_playback_status, restart_user_audio
from .audio_routes import audio_diagnostics, audio_routes, set_default_audio_route
from .controlled_commands import ControlledCommandRunner


class BluetoothAudioRuntimeService:
    """Audio backend, route, playback, and repair orchestration."""

    def __init__(
        self,
        *,
        runner: ControlledCommandRunner,
        mixer: Any,
        now: Callable[[], float],
    ) -> None:
        self.runner = runner
        self.mixer = mixer
        self.now = now

    async def audio_routes(self, backend: dict[str, Any]) -> dict[str, Any]:
        return await audio_routes(
            runner=self.runner,
            mixer=self.mixer,
            backend=backend,
            playback_status=self.bluealsa_playback_status,
            timestamp_ms=self._timestamp,
        )

    async def audio_diagnostics(self, backend: dict[str, Any], connected_devices: list[dict[str, Any]]) -> dict[str, Any]:
        return await audio_diagnostics(
            mixer=self.mixer,
            backend=backend,
            connected_devices=connected_devices,
            playback_status=self.bluealsa_playback_status,
            timestamp_ms=self._timestamp,
        )

    async def set_default_audio_route(self, route_id: str, routes: dict[str, Any]) -> dict[str, Any]:
        return await set_default_audio_route(
            runner=self.runner,
            route_id=route_id,
            routes=routes,
            timestamp_ms=self._timestamp,
        )

    async def bluealsa_playback_status(self) -> dict[str, Any]:
        return await bluealsa_playback_status(self.runner)

    async def restart_user_audio(self) -> dict[str, Any]:
        return await restart_user_audio(self.runner, self._timestamp)

    async def detect_audio_backend(
        self,
        *,
        libspa_bluetooth_present_fn: Callable[[], bool] = libspa_bluetooth_present,
        detect_reachy_speaker_files_fn: Callable[[], dict[str, Any]] = detect_reachy_speaker_files,
    ) -> dict[str, Any]:
        return await detect_audio_backend(
            self.runner,
            libspa_bluetooth_present_fn=libspa_bluetooth_present_fn,
            detect_reachy_speaker_files_fn=detect_reachy_speaker_files_fn,
        )

    def _timestamp(self) -> int:
        return int(self.now() * 1000)
