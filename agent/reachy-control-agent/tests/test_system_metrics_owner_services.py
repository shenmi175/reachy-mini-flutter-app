from __future__ import annotations

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services import (  # noqa: E402
    system_metrics_disk,
    system_metrics_model,
    system_metrics_network,
    system_metrics_payload,
    system_metrics_process,
)


class SystemMetricsOwnerServiceTests(unittest.TestCase):
    def test_owner_modules_expose_route_runtime_dependencies(self) -> None:
        self.assertTrue(callable(system_metrics_model.SystemMetricsRuntime))
        self.assertTrue(callable(system_metrics_disk.should_probe_mount))
        self.assertTrue(callable(system_metrics_network.network_metrics))
        self.assertTrue(callable(system_metrics_disk.disk_metrics))
        self.assertTrue(callable(system_metrics_payload.system_metrics))
        self.assertTrue(callable(system_metrics_process.top_processes))

    def test_payload_owner_updates_runtime_sampling_state(self) -> None:
        runtime = system_metrics_model.SystemMetricsRuntime(
            last_net=SimpleNamespace(bytes_recv=1024, bytes_sent=2048),
            last_disk=SimpleNamespace(read_bytes=4096, write_bytes=8192),
            last_net_time=90.0,
            last_disk_time=90.0,
        )
        memory = SimpleNamespace(total=8 * 1024**3, used=2 * 1024**3, available=6 * 1024**3, percent=25.0)
        net = SimpleNamespace(bytes_recv=2048, bytes_sent=4096)
        disk_io = SimpleNamespace(read_bytes=8192, write_bytes=12288)

        with (
            patch.object(system_metrics_payload.time, "time", return_value=100.0),
            patch.object(system_metrics_payload.psutil, "cpu_percent", side_effect=[[1.0, 2.0], 12.5]),
            patch.object(system_metrics_payload.psutil, "virtual_memory", return_value=memory),
            patch.object(system_metrics_payload.psutil, "net_io_counters", side_effect=[net, {"eth0": net}]),
            patch.object(system_metrics_payload.psutil, "disk_io_counters", return_value=disk_io),
            patch.object(system_metrics_payload.psutil, "boot_time", return_value=10.0),
            patch.object(system_metrics_payload, "cpu_temp", return_value=42.0),
            patch.object(system_metrics_payload, "network_metrics", return_value=[{"name": "eth0"}]) as network_call,
            patch.object(system_metrics_payload, "disk_metrics", return_value=[{"name": "root"}]) as disk_call,
        ):
            payload = system_metrics_payload.system_metrics(runtime, lambda: {"mediaRoot": "M:/media"})

        self.assertEqual(payload["timestamp"], 100000)
        self.assertEqual(payload["cpu"]["temperature_c"], 42.0)
        self.assertEqual(payload["memory"]["total_mb"], 8192.0)
        self.assertEqual(payload["network"], [{"name": "eth0"}])
        self.assertEqual(payload["disks"], [{"name": "root"}])
        self.assertIs(runtime.last_net, net)
        self.assertIs(runtime.last_disk, disk_io)
        network_call.assert_called_once()
        disk_call.assert_called_once()
        self.assertAlmostEqual(disk_call.call_args.args[0], 0.4, places=1)
        self.assertAlmostEqual(disk_call.call_args.args[1], 0.4, places=1)

    def test_process_owner_sorts_by_cpu_and_limits_rows(self) -> None:
        proc_low = SimpleNamespace(info={
            "pid": 1,
            "name": "low",
            "username": "user",
            "status": "running",
            "cpu_percent": 1.0,
            "memory_percent": 2.345,
            "memory_info": SimpleNamespace(rss=10 * 1024 * 1024),
            "cmdline": ["low"],
            "num_threads": 2,
        })
        proc_high = SimpleNamespace(info={
            "pid": 2,
            "name": "high",
            "username": "user",
            "status": "running",
            "cpu_percent": 9.0,
            "memory_percent": 1.0,
            "memory_info": SimpleNamespace(rss=20 * 1024 * 1024),
            "cmdline": ["high"],
            "num_threads": 3,
        })

        with patch.object(system_metrics_process.psutil, "process_iter", return_value=[proc_low, proc_high]):
            rows = system_metrics_process.top_processes(limit=1)

        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["name"], "high")
        self.assertEqual(rows[0]["memory_rss_mb"], 20.0)

    def test_process_identity_uses_real_reachy_command_lines_only(self) -> None:
        self.assertEqual(
            system_metrics_process.process_identity(
                "python",
                ["python", "-u", "-m", "reachy_mini.daemon.app.main", "--wireless-version"],
            ),
            {"display_name": "Reachy daemon", "owner_kind": "reachy-daemon"},
        )
        self.assertEqual(
            system_metrics_process.process_identity(
                "python",
                ["/opt/reachy-control-agent/.venv/bin/python", "-m", "reachy_control_agent.app"],
            ),
            {"display_name": "Control Agent API", "owner_kind": "control-agent"},
        )
        self.assertEqual(system_metrics_process.process_identity("python", ["python", "script.py"]), {})
        self.assertEqual(system_metrics_process.process_identity("kworker/u1:0", []), {})


if __name__ == "__main__":
    unittest.main()
