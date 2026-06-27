from __future__ import annotations

import time
from typing import Any

import httpx

from .app_runtime_config import runtime_config
from .services.camera import build_camera_catalog, first_resolution as first_resolution_from_service
from .services.health import build_health_payload
from .services.robot_state import normalize_robot as normalize_robot_from_service
from .services.runtime_mode import read_runtime_mode, reject_deep_standby as reject_deep_standby_from_service
from .services.snapshot_model import SnapshotDependencies
from .services.snapshot_payload import build_snapshot_payload, diagnostic_payload as diagnostic_payload_from_service


class CoreRouteRuntimeMixin:
    async def health(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=runtime_config(self, "TIMEOUT")) as client:
            return await build_health_payload(
                client,
                self.get_json,
                runtime_config(self, "DAEMON_URL"),
                runtime_config(self, "TESTBENCH_URL"),
                self.__version__,
                int(time.time() * 1000),
            )

    async def snapshot(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=runtime_config(self, "TIMEOUT")) as client:
            return await build_snapshot_payload(
                client,
                SnapshotDependencies(
                    daemon_url=runtime_config(self, "DAEMON_URL"),
                    testbench_url=runtime_config(self, "TESTBENCH_URL"),
                    health=self.health,
                    get_json=self.get_json,
                    camera_catalog=self.camera_catalog,
                    move_catalog=self.move_catalog,
                    look_status_payload=self.look_status_payload,
                    app_catalog=self.app_catalog,
                    bluetooth_status=self.bluetooth_audio.bluetooth_status,
                    bluetooth_devices=self.bluetooth_audio.bluetooth_devices,
                    audio_routes=self.bluetooth_audio.audio_routes,
                    normalize_robot=self.normalize_robot,
                    system_metrics=self.system_metrics,
                    top_processes=self.top_processes,
                    diagnostic_payload=self.diagnostic_payload,
                ),
                timeout_seconds=runtime_config(self, "SNAPSHOT_COLLECTOR_TIMEOUT_SECONDS"),
            )

    async def runtime_mode(self) -> str:
        async with httpx.AsyncClient(timeout=runtime_config(self, "TIMEOUT")) as client:
            return await read_runtime_mode(client, runtime_config(self, "DAEMON_URL"), self.get_json)

    async def reject_deep_standby(self, message: str) -> None:
        await reject_deep_standby_from_service(self.runtime_mode, message)

    async def camera_catalog(self, client: httpx.AsyncClient) -> dict[str, Any]:
        return await build_camera_catalog(client, runtime_config(self, "DAEMON_URL"), self.get_json)

    @staticmethod
    def diagnostic_payload(ok: bool, payload: Any) -> dict[str, Any]:
        return diagnostic_payload_from_service(ok, payload)

    @staticmethod
    def normalize_robot(status: Any, state: Any) -> dict[str, Any]:
        return normalize_robot_from_service(status, state)

    @staticmethod
    def first_resolution(specs: Any) -> dict[str, Any]:
        return first_resolution_from_service(specs)
