from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any, Protocol

import httpx

from ..schemas.commands import CommandRequestV2, command_error_detail, command_result_payload
from ..schemas.envelope import envelope_error, envelope_ok

CommandRunner = Callable[[httpx.AsyncClient, str, dict[str, Any]], Awaitable[tuple[bool, Any]]]
CommandRunnerProvider = Callable[[], CommandRunner]


class AsyncClientContext(Protocol):
    async def __aenter__(self) -> httpx.AsyncClient: ...

    async def __aexit__(self, exc_type: object, exc: object, tb: object) -> object: ...


CommandClientFactory = Callable[[], AsyncClientContext]


def default_command_client_factory() -> AsyncClientContext:
    return httpx.AsyncClient(timeout=httpx.Timeout(15.0, connect=2.0))


class CommandRouteService:
    def __init__(
        self,
        command_runner_provider: CommandRunnerProvider,
        client_factory: CommandClientFactory = default_command_client_factory,
    ) -> None:
        self._command_runner_provider = command_runner_provider
        self._client_factory = client_factory

    async def execute(self, request: CommandRequestV2) -> dict[str, Any]:
        async with self._client_factory() as client:
            ok, data = await self._command_runner_provider()(client, request.id, request.params)
        if not ok:
            return envelope_error(
                "command_failed",
                "Command failed",
                "commands",
                detail=command_error_detail(request.id, data),
            )
        return envelope_ok(command_result_payload(request.id, data), "commands")
