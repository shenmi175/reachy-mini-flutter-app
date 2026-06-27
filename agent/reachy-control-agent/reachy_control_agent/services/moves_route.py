from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from fastapi.responses import FileResponse

from ..schemas.envelope import envelope_ok
from ..schemas.moves import move_simulation_payload, moves_payload

JsonProvider = Callable[[], Awaitable[dict[str, Any]]]
MoveSimulationProvider = Callable[[str, str], Awaitable[dict[str, Any]]]
FileProvider = Callable[[str], Awaitable[FileResponse]]


class MovesRouteService:
    def __init__(
        self,
        moves_provider: JsonProvider,
        move_simulation_provider: MoveSimulationProvider,
        move_audio_provider: FileProvider,
        model_urdf_provider: FileProvider,
    ) -> None:
        self._moves_provider = moves_provider
        self._move_simulation_provider = move_simulation_provider
        self._move_audio_provider = move_audio_provider
        self._model_urdf_provider = model_urdf_provider

    async def moves(self) -> dict[str, Any]:
        return envelope_ok(moves_payload(await self._moves_provider()), "moves")

    async def move_simulation(self, move_type: str, name: str) -> dict[str, Any]:
        return move_simulation_payload(await self._move_simulation_provider(move_type, name))

    async def move_audio(self, name: str) -> FileResponse:
        return await self._move_audio_provider(name)

    async def model_urdf(self, path: str) -> FileResponse:
        return await self._model_urdf_provider(path)
