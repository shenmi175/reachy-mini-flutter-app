from __future__ import annotations

from typing import Any

from ..schemas.envelope import envelope_ok
from ..schemas.modules import modules_payload
from .modules import module_registry


class ModulesRouteService:
    def modules(self) -> dict[str, Any]:
        return envelope_ok(modules_payload(module_registry()), "modules")
