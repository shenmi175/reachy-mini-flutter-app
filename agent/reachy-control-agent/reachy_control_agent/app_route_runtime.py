from __future__ import annotations

import asyncio
from types import ModuleType
from typing import Any

import httpx

from . import config
from .app_runtime import ControlAgentRuntimeState, create_runtime_state
from .app_route_runtime_catalog import AppCatalogRouteRuntimeMixin
from .app_route_runtime_commands import CommandRouteRuntimeMixin
from .app_route_runtime_core import CoreRouteRuntimeMixin
from .app_route_runtime_live import LiveRouteRuntimeMixin
from .app_route_runtime_look import LookRouteRuntimeMixin
from .app_route_runtime_metrics import MetricsRouteRuntimeMixin
from .app_route_runtime_moves import MoveCatalogRouteRuntimeMixin
from .app_route_runtime_patch import PatchModuleRouteRuntimeMixin
from .app_route_runtime_resources import ResourceRouteRuntimeMixin
from .app_route_runtime_state import RuntimeStateRouteRuntimeMixin
from .app_route_runtime_system import SystemMetricsRouteRuntimeMixin
from .clients import daemon as daemon_client
from .services.live_topics import LiveTopicState


class ControlAgentRouteRuntime(
    PatchModuleRouteRuntimeMixin,
    RuntimeStateRouteRuntimeMixin,
    CoreRouteRuntimeMixin,
    CommandRouteRuntimeMixin,
    AppCatalogRouteRuntimeMixin,
    LiveRouteRuntimeMixin,
    LookRouteRuntimeMixin,
    MetricsRouteRuntimeMixin,
    MoveCatalogRouteRuntimeMixin,
    ResourceRouteRuntimeMixin,
    SystemMetricsRouteRuntimeMixin,
):
    """Explicit runtime owner for production route wiring.

    The optional patch module keeps old tests and compatibility callers working
    while app.py stops being the production runtime object.
    """

    def __init__(
        self,
        *,
        version: str,
        state: ControlAgentRuntimeState | None = None,
        patch_module: ModuleType | None = None,
    ) -> None:
        object.__setattr__(self, "__version__", version)
        object.__setattr__(self, "_state", state or create_runtime_state())
        object.__setattr__(self, "_patch_module", patch_module)
        object.__setattr__(self, "asyncio", asyncio)
        object.__setattr__(self, "LiveTopicState", LiveTopicState)
        for name in config.config_export_names():
            object.__setattr__(self, name, getattr(config, name))

    async def get_json(self, client: httpx.AsyncClient, url: str) -> tuple[bool, Any]:
        return await daemon_client.get_json(client, url)

    async def post_json(
        self,
        client: httpx.AsyncClient,
        url: str,
        payload: Any | None = None,
    ) -> tuple[bool, Any]:
        return await daemon_client.post_json(client, url, payload)


def create_route_runtime(*, version: str, patch_module: ModuleType | None = None) -> ControlAgentRouteRuntime:
    return ControlAgentRouteRuntime(version=version, patch_module=patch_module)
