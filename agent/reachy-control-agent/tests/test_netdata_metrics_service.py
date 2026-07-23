from __future__ import annotations

import sys
import unittest
from pathlib import Path
from typing import Any
from unittest.mock import AsyncMock, patch

import httpx

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services.netdata_metrics import (  # noqa: E402
    metrics_catalog,
    metrics_recent,
    metrics_summary,
    parse_chart_payload,
    points_for_range,
)


BASE = "http://127.0.0.1:19999"


def chart_data(chart: str) -> dict[str, Any]:
    rows = [[1719900000, 1.0], [1719900001, 2.0], [1719900002, 3.0]]
    if chart == "system.cpu":
        return {
            "labels": ["time", "user", "system", "idle"],
            "data": [[1719900000, 5, 4, 91], [1719900001, 6, 4, 90], [1719900002, 7, 5, 88]],
            "units": "percentage",
        }
    if chart == "system.ram":
        return {
            "labels": ["time", "used", "free"],
            "data": [[1719900000, 2, 8], [1719900001, 3, 7], [1719900002, 4, 6]],
            "units": "GiB",
        }
    if chart == "system.io":
        return {
            "labels": ["time", "in", "out"],
            "data": [[1719900000, 100, 20], [1719900001, 120, 30], [1719900002, 130, 25]],
            "units": "KiB/s",
        }
    if chart == "net.wlan0":
        return {
            "labels": ["time", "received", "sent"],
            "data": [[1719900000, -8, 2], [1719900001, -9, 3], [1719900002, -10, 4]],
            "units": "kilobits/s",
        }
    if chart == "disk_space./":
        return {
            "labels": ["time", "avail", "used", "reserved"],
            "data": [[1719900000, 80, 20, 0], [1719900001, 79, 21, 0], [1719900002, 78, 22, 0]],
            "units": "GiB",
        }
    if chart == "disk_await.sda":
        return {
            "labels": ["time", "reads", "writes"],
            "data": [[1719900000, 1, 2], [1719900001, 2, 3], [1719900002, 3, 4]],
            "units": "ms",
        }
    if chart == "system.uptime":
        return {
            "labels": ["time", "uptime"],
            "data": [[1719900000, 1000], [1719900001, 1001], [1719900002, 1002]],
            "units": "seconds",
        }
    if chart == "app.reachy_daemon_cpu_utilization":
        return {
            "labels": ["time", "processes"],
            "data": [[1719900000, 10], [1719900001, 12], [1719900002, 14]],
            "units": "percentage",
        }
    if chart == "app.reachy_daemon_mem_usage":
        return {
            "labels": ["time", "rss"],
            "data": [[1719900000, 120], [1719900001, 122], [1719900002, 124]],
            "units": "MiB",
        }
    if chart == "app.reachy_control_agent_cpu_utilization":
        return {
            "labels": ["time", "processes"],
            "data": rows,
            "units": "percentage",
        }
    return {"labels": ["time"], "data": []}


def netdata_transport(*, fail_charts: bool = False) -> httpx.MockTransport:
    charts = {
        "system.cpu": {"units": "percentage"},
        "system.ram": {"units": "GiB"},
        "system.io": {"units": "KiB/s"},
        "net.wlan0": {"units": "kilobits/s"},
        "disk_space./": {"units": "GiB"},
        "disk_await.sda": {"units": "ms"},
        "system.uptime": {"units": "seconds"},
        "app.reachy_daemon_cpu_utilization": {"units": "percentage"},
        "app.reachy_daemon_mem_usage": {"units": "MiB"},
        "app.reachy_control_agent_cpu_utilization": {"units": "percentage"},
    }

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/api/v1/info":
            return httpx.Response(200, json={"version": "v2.10.3"})
        if request.url.path == "/api/v1/charts":
            if fail_charts:
                return httpx.Response(503, json={"error": "netdata down"})
            return httpx.Response(200, json={"charts": charts})
        if request.url.path == "/api/v1/data":
            chart = request.url.params.get("chart", "")
            return httpx.Response(200, json=chart_data(chart))
        return httpx.Response(404, json={"error": request.url.path})

    return httpx.MockTransport(handler)


class NetdataMetricsServiceTests(unittest.IsolatedAsyncioTestCase):
    def test_parse_chart_payload_supports_labels_and_units(self) -> None:
        payload = parse_chart_payload("system.cpu", {"labels": ["time", "idle"], "data": [[1, 99]]}, {"units": "%"})

        self.assertEqual(payload.chart_id, "system.cpu")
        self.assertEqual(payload.labels, ["time", "idle"])
        self.assertEqual(payload.units, "%")

    def test_points_for_range_clamps_manual_step(self) -> None:
        self.assertEqual(points_for_range("5m", "60"), 5)
        self.assertEqual(points_for_range("24h", "1"), 360)

    async def test_catalog_reports_netdata_charts_and_process_groups(self) -> None:
        async with httpx.AsyncClient(transport=netdata_transport()) as client:
            payload = await metrics_catalog(client, BASE)

        self.assertTrue(payload["source"]["reachable"])
        self.assertEqual(payload["source"]["version"], "v2.10.3")
        self.assertIn("system.cpu", payload["availableCharts"])
        self.assertIn({"id": "reachy_daemon", "label": "Reachy daemon"}, payload["processGroups"])

    async def test_recent_processes_uses_netdata_app_plugin_groups(self) -> None:
        async with httpx.AsyncClient(transport=netdata_transport()) as client:
            payload = await metrics_recent(client, BASE, view="processes", range_id="live", step="auto")

        self.assertTrue(payload["source"]["reachable"])
        self.assertEqual(payload["view"], "processes")
        self.assertGreaterEqual(len(payload["series"]), 1)
        groups = payload["tables"]["processGroups"]
        self.assertEqual(groups[0]["id"], "reachy_daemon")
        self.assertEqual(groups[0]["label"], "Reachy daemon")
        self.assertEqual(groups[0]["cpuPercent"], 14)
        self.assertEqual(groups[0]["memoryMb"], 124)
        self.assertNotIn("top_processes", str(payload))
        self.assertNotIn("psutil", str(payload))

    async def test_summary_uses_recent_netdata_payload(self) -> None:
        async with httpx.AsyncClient(transport=netdata_transport()) as client:
            payload = await metrics_summary(client, BASE)

        self.assertTrue(payload["source"]["reachable"])
        self.assertTrue(payload["cards"])
        self.assertIn("recentSamples", payload["tables"])

    async def test_recent_tables_include_real_metadata_fields(self) -> None:
        mount_metadata = {
            "/": {
                "name": "root",
                "mount": "/",
                "filesystem": "ext4",
                "kind": "local",
                "device": "/dev/mmcblk0p2",
                "status": "mounted",
                "isNas": False,
                "totalGb": 100.0,
                "usedGb": 22.0,
                "availableGb": 78.0,
            },
            "/mnt/nas": {
                "name": "nas-share",
                "mount": "/mnt/nas",
                "filesystem": "nfs",
                "kind": "nas",
                "device": "nas:/share",
                "status": "mounted",
                "isNas": True,
                "totalGb": 500.0,
                "usedGb": 128.0,
                "availableGb": 372.0,
            },
        }
        network_metadata = {
            "wlan0": {
                "ip": "192.168.1.108",
                "status": "connected",
                "signalPercent": 92.0,
                "signalDbm": -54.0,
                "ssid": "Reachy-Mini",
                "band": "5 GHz",
                "channel": 44,
                "gateway": "192.168.1.1",
                "dns": ["192.168.1.1"],
                "linkSpeedMbps": 150.0,
                "latencyMs": 3.0,
                "packetLossPercent": 0.0,
            }
        }
        with patch(
            "reachy_control_agent.services.netdata_metrics._mount_metadata",
            new=AsyncMock(return_value=mount_metadata),
        ), patch(
            "reachy_control_agent.services.netdata_metrics._network_metadata",
            new=AsyncMock(return_value=network_metadata),
        ):
            async with httpx.AsyncClient(transport=netdata_transport()) as client:
                payload = await metrics_recent(client, BASE, view="disk", range_id="live", step="auto")
                network_payload = await metrics_recent(
                    client,
                    BASE,
                    view="network",
                    range_id="live",
                    step="auto",
                )

        disks = payload["tables"]["diskMounts"]
        self.assertEqual(disks[0]["filesystem"], "ext4")
        self.assertEqual(disks[0]["totalGb"], 100.0)
        self.assertEqual(disks[-1]["mount"], "/mnt/nas")
        self.assertTrue(disks[-1]["isNas"])
        self.assertEqual(payload["source"]["components"], ["netdata_history", "host_mount_snapshot"])
        iface = network_payload["tables"]["networkInterfaces"][0]
        self.assertEqual(iface["ip"], "192.168.1.108")
        self.assertEqual(iface["ssid"], "Reachy-Mini")
        self.assertEqual(iface["latencyMs"], 3.0)

    async def test_unavailable_netdata_returns_structured_degraded_payload(self) -> None:
        async with httpx.AsyncClient(transport=netdata_transport(fail_charts=True)) as client:
            payload = await metrics_recent(client, BASE, view="overview", range_id="live", step="auto")

        self.assertFalse(payload["source"]["reachable"])
        self.assertEqual(payload["series"], [])
        self.assertEqual(payload["cards"], [])
        self.assertIn("error", payload)


if __name__ == "__main__":
    unittest.main()
