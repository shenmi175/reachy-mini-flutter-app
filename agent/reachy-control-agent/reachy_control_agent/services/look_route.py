from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from ..schemas.envelope import envelope_ok
from ..schemas.look import look_modes_payload, look_status_payload

LookStatusProvider = Callable[[], Awaitable[dict[str, Any]]]
LookModesProvider = Callable[[], dict[str, Any]]


class LookRouteService:
    def __init__(
        self,
        status_provider: LookStatusProvider,
        modes_provider: LookModesProvider,
    ) -> None:
        self._status_provider = status_provider
        self._modes_provider = modes_provider

    async def status(self) -> dict[str, Any]:
        return envelope_ok(look_status_payload(await self._status_provider()), "look")

    def modes(self) -> dict[str, Any]:
        return envelope_ok(look_modes_payload(self._modes_provider()), "look")
