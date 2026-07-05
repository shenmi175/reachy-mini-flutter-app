from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from fastapi import APIRouter  # noqa: E402
from fastapi.responses import FileResponse, StreamingResponse  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from starlette.websockets import WebSocketDisconnect  # noqa: E402

from reachy_control_agent.app_factory import (  # noqa: E402
    ControlAgentRouteHandlers,
    ControlAgentServices,
    create_control_agent_app,
)


class AppFactoryTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.asset_path = Path(self.tmp.name) / "asset.txt"
        self.asset_path.write_text("asset")
        self.calls: list[tuple[str, Any]] = []

        async def health() -> dict[str, Any]:
            self.calls.append(("health", None))
            return {"mode": "active"}

        async def snapshot() -> dict[str, Any]:
            self.calls.append(("snapshot", None))
            return {"timestamp": 123}

        async def run_command(_client: object, command_id: str, params: dict[str, Any]) -> tuple[bool, Any]:
            self.calls.append(("command", {"id": command_id, "params": params}))
            return True, {"done": command_id}

        async def websocket_handler(_websocket: object) -> None:
            self.calls.append(("websocket", None))

        async def reject_deep_standby(message: str) -> None:
            self.calls.append(("guard", message))

        async def cameras() -> dict[str, Any]:
            self.calls.append(("cameras", None))
            return {"sources": []}

        async def camera_stream() -> StreamingResponse:
            self.calls.append(("camera_stream", None))
            return StreamingResponse(iter([b"frame"]), media_type="application/octet-stream")

        async def moves() -> dict[str, Any]:
            self.calls.append(("moves", None))
            return {"items": []}

        async def move_sim(move_type: str, name: str) -> dict[str, Any]:
            self.calls.append(("move_sim", {"type": move_type, "name": name}))
            return {"type": move_type, "name": name}

        async def file_response(_name: str) -> FileResponse:
            return FileResponse(self.asset_path)

        async def look_status() -> dict[str, Any]:
            return {"available": True}

        def look_modes() -> dict[str, Any]:
            return {"modes": []}

        async def metrics_catalog() -> dict[str, Any]:
            self.calls.append(("metrics_catalog", None))
            return {"source": {"kind": "netdata", "reachable": True}, "availableCharts": []}

        async def metrics_summary() -> dict[str, Any]:
            self.calls.append(("metrics_summary", None))
            return {"source": {"kind": "netdata", "reachable": True}, "cards": []}

        async def metrics_recent(view: str, range_id: str, step: str) -> dict[str, Any]:
            self.calls.append(("metrics_recent", {"view": view, "range": range_id, "step": step}))
            return {"view": view, "range": range_id, "series": []}

        handlers = ControlAgentRouteHandlers(
            health=health,
            snapshot=snapshot,
            run_command=run_command,  # type: ignore[arg-type]
            live_ws=websocket_handler,  # type: ignore[arg-type]
            daemon_webrtc_ws=websocket_handler,  # type: ignore[arg-type]
            reject_deep_standby=reject_deep_standby,
            cameras=cameras,
            camera_stream=camera_stream,
            moves=moves,
            move_sim=move_sim,
            move_audio=file_response,
            model_urdf=file_response,
            look_status=look_status,
            look_modes=look_modes,
            metrics_catalog=metrics_catalog,
            metrics_summary=metrics_summary,
            metrics_recent=metrics_recent,
        )
        modules_router = APIRouter()

        @modules_router.get("/api/v2/modules")
        async def modules() -> dict[str, Any]:
            return {"ok": True, "data": {"modules": []}}

        app = create_control_agent_app(
            title="Test Agent",
            version="test",
            handlers=handlers,
            services=ControlAgentServices(lambda: object(), lambda: object(), lambda: object(), lambda: "http://127.0.0.1:8000"),
            modules_router=modules_router,
        )
        self.client = TestClient(app)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_factory_registers_core_v2_routes_and_retires_v1(self) -> None:
        legacy_health = self.client.get("/api/v1/health")
        health_v2 = self.client.get("/api/v2/health")
        legacy_snapshot = self.client.get("/api/v1/snapshot")
        snapshot_v2 = self.client.get("/api/v2/snapshot")
        legacy_command = self.client.post("/api/v1/commands", json={"id": "ping", "params": {"x": 1}})
        command_v2 = self.client.post("/api/v2/commands", json={"id": "ping", "params": {"x": 1}})

        self.assertEqual(legacy_health.status_code, 404)
        self.assertEqual(health_v2.status_code, 200)
        self.assertTrue(health_v2.json()["ok"])
        self.assertEqual(legacy_snapshot.status_code, 404)
        self.assertEqual(snapshot_v2.status_code, 200)
        self.assertTrue(snapshot_v2.json()["ok"])
        self.assertEqual(legacy_command.status_code, 404)
        self.assertEqual(command_v2.status_code, 200)
        self.assertEqual(command_v2.json()["data"]["commandId"], "ping")

    def test_factory_registers_resource_and_look_routes(self) -> None:
        cameras_v2 = self.client.get("/api/v2/cameras")
        moves_v2 = self.client.get("/api/v2/moves")
        legacy_cameras = self.client.get("/api/v1/cameras")
        legacy_moves = self.client.get("/api/v1/moves")
        look_stop = self.client.post("/api/v2/commands", json={"id": "look.stop", "params": {}})
        look_target = self.client.post("/api/v2/commands", json={"id": "look.target", "params": {"yaw": 0.2}})
        legacy_look_target = self.client.post("/api/v1/look/target", json={"yaw": 0.2})
        look_status_v2 = self.client.get("/api/v2/look/status")
        look_modes_v2 = self.client.get("/api/v2/look/modes")
        metrics_catalog_v2 = self.client.get("/api/v2/metrics/catalog")
        metrics_summary_v2 = self.client.get("/api/v2/metrics/summary")
        metrics_recent_v2 = self.client.get("/api/v2/metrics/recent?view=network&range=5m&step=auto")

        self.assertTrue(cameras_v2.json()["ok"])
        self.assertEqual(cameras_v2.json()["meta"]["module"], "media")
        self.assertTrue(moves_v2.json()["ok"])
        self.assertEqual(moves_v2.json()["meta"]["module"], "moves")
        self.assertEqual(legacy_cameras.status_code, 404)
        self.assertEqual(legacy_moves.status_code, 404)
        self.assertTrue(look_stop.json()["ok"])
        self.assertEqual(look_stop.json()["data"]["commandId"], "look.stop")
        self.assertTrue(look_target.json()["ok"])
        self.assertEqual(look_target.json()["data"]["commandId"], "look.target")
        self.assertEqual(legacy_look_target.status_code, 404)
        self.assertTrue(look_status_v2.json()["ok"])
        self.assertEqual(look_status_v2.json()["meta"]["module"], "look")
        self.assertTrue(look_modes_v2.json()["ok"])
        self.assertEqual(look_modes_v2.json()["meta"]["module"], "look")
        self.assertTrue(metrics_catalog_v2.json()["ok"])
        self.assertEqual(metrics_catalog_v2.json()["meta"]["module"], "metrics")
        self.assertTrue(metrics_summary_v2.json()["ok"])
        self.assertEqual(metrics_summary_v2.json()["meta"]["module"], "metrics")
        self.assertTrue(metrics_recent_v2.json()["ok"])
        self.assertEqual(metrics_recent_v2.json()["data"]["view"], "network")

    def test_factory_retires_legacy_websocket_aliases(self) -> None:
        for path in ("/ws/live?topics=system", "/ws/daemon-webrtc"):
            with self.subTest(path=path), self.assertRaises(WebSocketDisconnect):
                with self.client.websocket_connect(path):
                    pass


if __name__ == "__main__":
    unittest.main()
