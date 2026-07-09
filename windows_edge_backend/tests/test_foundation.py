from __future__ import annotations

import unittest

from fastapi.testclient import TestClient

from windows_edge_backend.app import create_app
from windows_edge_backend.config import EdgeBackendConfig
from windows_edge_backend.log_store import InMemoryLogStore


class WindowsEdgeBackendFoundationTest(unittest.TestCase):
    def setUp(self) -> None:
        self.config = EdgeBackendConfig(
            robot_daemon_url="http://robot.local:8000",
            machine_agent_url="http://robot.local:8044",
            log_retention_limit=20,
        )
        self.app = create_app(
            config=self.config,
            log_store=InMemoryLogStore(max_size=20),
        )
        self.client = TestClient(self.app)

    def test_health_returns_request_id_envelope(self) -> None:
        response = self.client.get("/api/v1/health", headers={"X-Request-ID": "req-health-1"})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.headers["X-Request-ID"], "req-health-1")
        body = response.json()
        self.assertTrue(body["ok"])
        self.assertEqual(body["request_id"], "req-health-1")
        self.assertEqual(body["error"], None)
        self.assertEqual(body["data"]["service"], "windows-edge-backend")
        self.assertEqual(body["data"]["checks"]["mediaPipeline"], "not_started")

    def test_status_reports_configured_not_probed_without_media_fallback(self) -> None:
        response = self.client.get("/api/v1/status")

        self.assertEqual(response.status_code, 200)
        data = response.json()["data"]
        self.assertEqual(data["connections"]["robotDaemon"]["state"], "configured_not_probed")
        self.assertEqual(data["connections"]["machineAgent"]["state"], "configured_not_probed")
        self.assertEqual(data["media"]["pipeline"], "not_started")
        self.assertEqual(data["media"]["fallback"], "not_available")

    def test_config_get_and_update_are_sanitized(self) -> None:
        initial = self.client.get("/api/v1/config").json()["data"]
        self.assertEqual(initial["robotDaemonUrl"], "http://robot.local:8000")
        self.assertFalse(initial["mediaPipeline"]["enabled"])

        response = self.client.put(
            "/api/v1/config",
            json={
                "backendMode": "windows_edge_backend",
                "robotDaemonUrl": "http://reachy-mini.local:8000/",
                "machineAgentUrl": "http://reachy-mini.local:8044/",
                "logLevel": "debug",
                "logRetentionLimit": 10,
            },
            headers={"X-Request-ID": "req-config-1"},
        )

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body["request_id"], "req-config-1")
        data = body["data"]
        self.assertEqual(data["robotDaemonUrl"], "http://reachy-mini.local:8000")
        self.assertEqual(data["machineAgentUrl"], "http://reachy-mini.local:8044")
        self.assertEqual(data["logLevel"], "DEBUG")
        self.assertEqual(data["logRetentionLimit"], 10)

    def test_invalid_config_returns_structured_error_and_log(self) -> None:
        response = self.client.put(
            "/api/v1/config",
            json={"robotDaemonUrl": "not-a-url"},
            headers={"X-Request-ID": "req-bad-config"},
        )

        self.assertEqual(response.status_code, 400)
        body = response.json()
        self.assertFalse(body["ok"])
        self.assertEqual(body["request_id"], "req-bad-config")
        self.assertEqual(body["data"], None)
        self.assertEqual(body["error"]["code"], "edge_config_invalid_url")
        self.assertEqual(body["error"]["detail"]["field"], "robotDaemonUrl")

        logs = self.client.get("/api/v1/logs?limit=20").json()["data"]["events"]
        matching = [
            event
            for event in logs
            if event.get("requestId") == "req-bad-config"
            and event.get("errorCode") == "edge_config_invalid_url"
        ]
        self.assertTrue(matching)

    def test_logs_limit_validation_uses_error_envelope(self) -> None:
        response = self.client.get("/api/v1/logs?limit=0", headers={"X-Request-ID": "req-logs"})

        self.assertEqual(response.status_code, 400)
        body = response.json()
        self.assertFalse(body["ok"])
        self.assertEqual(body["request_id"], "req-logs")
        self.assertEqual(body["error"]["code"], "edge_logs_limit_out_of_range")


if __name__ == "__main__":
    unittest.main()
