from __future__ import annotations

from typing import Any

from fastapi import APIRouter

from ..schemas.commands import CommandEnvelope, CommandRequestV2
from ..services.command_route import CommandClientFactory, CommandRouteService, CommandRunnerProvider


def create_commands_router(
    command_runner_provider: CommandRunnerProvider,
    client_factory: CommandClientFactory | None = None,
) -> APIRouter:
    router = APIRouter()
    service = CommandRouteService(command_runner_provider) if client_factory is None else CommandRouteService(command_runner_provider, client_factory)

    @router.post("/api/v2/commands", response_model=CommandEnvelope, response_model_exclude_none=True)
    async def command_v2(request: CommandRequestV2) -> dict[str, Any]:
        return await service.execute(request)

    return router
