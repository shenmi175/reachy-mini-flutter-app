from __future__ import annotations

import sys
import asyncio
import time
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from reachy_control_agent.routers.operations import create_operations_router  # noqa: E402
from reachy_control_agent.routers.nas import create_nas_router  # noqa: E402
from reachy_control_agent.services.concurrency import OperationManager, ResourceLockRegistry  # noqa: E402
from reachy_control_agent.services.nas_route import NasRouteService  # noqa: E402


class FakeNasService:
    def __init__(self) -> None:
        self.updated: Any = None
        self.mounted = False

    def get_config(self) -> dict[str, Any]:
        return {
            "enabled": True,
            "protocol": "nfs",
            "host": "192.168.1.105",
            "exportPath": "/volume3/reachy-media",
            "mountPoint": "/mnt/reachy-media",
            "label": "Reachy NAS",
        }

    def update_config(self, request: Any) -> dict[str, Any]:
        self.updated = request
        return {
            "enabled": request.enabled,
            "protocol": request.protocol,
            "host": request.host,
            "exportPath": request.exportPath,
            "mountPoint": request.mountPoint,
            "label": request.label,
        }

    def status(self) -> dict[str, Any]:
        return {"ok": self.mounted, "enabled": True, "config": self.get_config(), "mounted": self.mounted, "errors": []}

    def discover(self) -> dict[str, Any]:
        return {
            "ok": False,
            "enabled": True,
            "config": self.get_config(),
            "mounted": False,
            "errors": [{"code": "nas_export_not_authorized", "message": "blocked"}],
        }

    def mount(self) -> dict[str, Any]:
        self.mounted = True
        return self.status()

    def unmount(self) -> dict[str, Any]:
        self.mounted = False
        return self.status()

    def read_write_test(self) -> dict[str, Any]:
        return {"ok": True, "path": "/mnt/reachy-media", "bytesWritten": 32, "elapsedMs": 1}


class SlowControlNasService(FakeNasService):
    def __init__(self) -> None:
        super().__init__()
        self.mount_calls = 0
        self.events: list[str] = []

    def mount(self) -> dict[str, Any]:
        self.mount_calls += 1
        self.events.append("mount:start")
        time.sleep(0.05)
        body = super().mount()
        self.events.append("mount:end")
        return body

    def unmount(self) -> dict[str, Any]:
        self.events.append("unmount:start")
        time.sleep(0.01)
        body = super().unmount()
        self.events.append("unmount:end")
        return body


class NasRouterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.service = FakeNasService()
        self.operation_manager = OperationManager()
        self.resource_locks = ResourceLockRegistry()
        app = FastAPI()
        app.include_router(create_operations_router(lambda: self.operation_manager))
        app.include_router(
            create_nas_router(
                lambda: self.service,  # type: ignore[arg-type]
                lambda: self.operation_manager,
                lambda: self.resource_locks,
            )
        )
        self.client = TestClient(app)

    def test_v2_nas_routes_return_envelopes(self) -> None:
        config = self.client.get("/api/v2/nas/config")
        discover = self.client.post("/api/v2/nas/discover")
        mount = self.client.post("/api/v2/nas/mount")
        mount_result = self._wait_for_operation(mount.json()["data"]["operationId"])
        test = self.client.post("/api/v2/nas/test")
        test_result = self._wait_for_operation(test.json()["data"]["operationId"])
        unmount = self.client.post("/api/v2/nas/unmount")
        unmount_result = self._wait_for_operation(unmount.json()["data"]["operationId"])

        self.assertTrue(config.json()["ok"])
        self.assertEqual(config.json()["meta"]["module"], "nas")
        self.assertFalse(discover.json()["data"]["ok"])
        self.assertEqual(discover.json()["data"]["errors"][0]["code"], "nas_export_not_authorized")
        self.assertTrue(mount_result["result"]["mounted"])
        self.assertTrue(test_result["result"]["ok"])
        self.assertFalse(unmount_result["result"]["mounted"])

    def test_update_config_uses_request_model(self) -> None:
        response = self.client.put(
            "/api/v2/nas/config",
            json={
                "enabled": True,
                "protocol": "nfs",
                "host": "192.168.1.105",
                "exportPath": "/volume3/reachy-media",
                "mountPoint": "/mnt/reachy-media",
                "label": "Lab NAS",
            },
        )

        self.assertTrue(response.json()["ok"])
        self.assertEqual(response.json()["data"]["label"], "Lab NAS")
        self.assertEqual(self.service.updated.host, "192.168.1.105")

    def _wait_for_operation(self, operation_id: str) -> dict[str, Any]:
        deadline = time.time() + 2
        while time.time() < deadline:
            body = self.client.get(f"/api/v2/operations/{operation_id}").json()
            if body["ok"] and body["data"]["status"] in {"succeeded", "failed"}:
                return body["data"]
            time.sleep(0.01)
        self.fail(f"operation did not finish: {operation_id}")


class NasRouteServiceOperationTests(unittest.IsolatedAsyncioTestCase):
    async def test_duplicate_mount_returns_existing_operation(self) -> None:
        nas = SlowControlNasService()
        manager = OperationManager()
        locks = ResourceLockRegistry()
        service = NasRouteService(lambda: nas, lambda: manager, lambda: locks)  # type: ignore[arg-type]

        first, second = await asyncio.gather(service.mount(), service.mount())
        status = await manager.wait(first["data"]["operationId"], timeout=1)

        self.assertEqual(first["data"]["operationId"], second["data"]["operationId"])
        self.assertEqual(status["status"], "succeeded")
        self.assertEqual(nas.mount_calls, 1)

    async def test_mount_and_unmount_are_serialized_by_mount_lock(self) -> None:
        nas = SlowControlNasService()
        manager = OperationManager()
        locks = ResourceLockRegistry()
        service = NasRouteService(lambda: nas, lambda: manager, lambda: locks)  # type: ignore[arg-type]

        mount = await service.mount()
        unmount = await service.unmount()
        await manager.wait(mount["data"]["operationId"], timeout=1)
        await manager.wait(unmount["data"]["operationId"], timeout=1)

        self.assertEqual(nas.events, ["mount:start", "mount:end", "unmount:start", "unmount:end"])


if __name__ == "__main__":
    unittest.main()
