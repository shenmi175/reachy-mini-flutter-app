from __future__ import annotations

from typing import Any

from fastapi import APIRouter
from fastapi.responses import FileResponse

from ..schemas.moves import MoveSimulationPayload, MovesEnvelope
from ..services.moves_route import FileProvider, JsonProvider, MoveSimulationProvider, MovesRouteService


def create_moves_router(
    moves_provider: JsonProvider,
    move_simulation_provider: MoveSimulationProvider,
    move_audio_provider: FileProvider,
    model_urdf_provider: FileProvider,
) -> APIRouter:
    router = APIRouter()
    service = MovesRouteService(moves_provider, move_simulation_provider, move_audio_provider, model_urdf_provider)

    @router.get("/api/v2/moves", response_model=MovesEnvelope, response_model_exclude_none=True)
    async def moves_v2() -> dict[str, Any]:
        return await service.moves()

    @router.get("/api/v2/moves/sim/{move_type}/{name}", response_model=MoveSimulationPayload, response_model_exclude_none=True)
    async def move_sim_v2(move_type: str, name: str) -> dict[str, Any]:
        return await service.move_simulation(move_type, name)

    @router.get("/api/v2/moves/audio/emotion/{name}")
    async def move_audio_v2(name: str) -> FileResponse:
        return await service.move_audio(name)

    @router.get("/api/v2/model/urdf/{path:path}")
    async def model_urdf_v2(path: str) -> FileResponse:
        return await service.model_urdf(path)

    return router
