from __future__ import annotations

from typing import Any

from .app_runtime_config import runtime_config
from .services.resource_runtime import (
    camera_stream_response,
    json_from_client_provider,
    model_urdf_response,
    move_audio_response,
    move_simulation,
)


class ResourceRouteRuntimeMixin:
    async def cameras(self) -> dict[str, Any]:
        return await json_from_client_provider(self.camera_catalog, runtime_config(self, "TIMEOUT"))

    async def camera_stream(self) -> Any:
        return camera_stream_response(runtime_config(self, "TESTBENCH_URL"))

    async def moves(self) -> dict[str, Any]:
        return await json_from_client_provider(self.move_catalog, runtime_config(self, "TIMEOUT"))

    async def move_sim(self, move_type: str, name: str) -> dict[str, Any]:
        return move_simulation(self.load_move_simulation, move_type, name)

    async def move_audio(self, name: str) -> Any:
        return move_audio_response(self.move_audio_path, name)

    async def model_urdf(self, path: str) -> Any:
        return model_urdf_response(self.model_urdf_root, self.safe_child_path, path)
