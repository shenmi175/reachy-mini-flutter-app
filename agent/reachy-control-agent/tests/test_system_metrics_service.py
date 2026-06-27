from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent.services import (  # noqa: E402
    system_metrics_disk,
    system_metrics_model,
    system_metrics_network,
)


class SystemMetricsServiceTests(unittest.TestCase):
    def test_wireless_signal_percent_parses_proc_wireless_quality(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            wireless = Path(tmp) / "wireless"
            wireless.write_text(
                "Inter-| sta-|   Quality        |   Discarded packets               | Missed | WE\n"
                " face | tus | link level noise |  nwid  crypt   frag  retry   misc | beacon | 22\n"
                "wlan0: 0000   35.  -60.  -256        0      0      0      0      0        0\n",
            )

            self.assertEqual(system_metrics_network.wireless_signal_percent(wireless), {"wlan0": 50.0})

    def test_network_metrics_uses_previous_per_interface_counters(self) -> None:
        runtime = system_metrics_model.SystemMetricsRuntime(
            last_net_pernic={"eth0": SimpleNamespace(bytes_recv=1000, bytes_sent=2000)}
        )
        net_pernic = {
            "eth0": SimpleNamespace(bytes_recv=3048, bytes_sent=3024),
            "lo": SimpleNamespace(bytes_recv=9999, bytes_sent=9999),
        }

        with (
            patch.object(system_metrics_network, "network_addresses", return_value={"eth0": "192.168.1.20"}),
            patch.object(system_metrics_network, "wireless_signal_percent", return_value={"eth0": 87.5}),
            patch.object(system_metrics_network.psutil, "net_if_stats", return_value={"eth0": SimpleNamespace(isup=True)}),
        ):
            rows = system_metrics_network.network_metrics(runtime, net_pernic, elapsed_net=2.0, rx_kbps=9.0, tx_kbps=8.0)

        self.assertEqual(
            rows,
            [{
                "name": "eth0",
                "rx_kbps": 1.0,
                "tx_kbps": 0.5,
                "connected": True,
                "address": "192.168.1.20",
                "signal_percent": 87.5,
            }],
        )

    def test_disk_metrics_includes_media_and_nas_config_candidates(self) -> None:
        usage = SimpleNamespace(total=10 * 1024**3, used=3 * 1024**3, free=7 * 1024**3, percent=30.0)

        with (
            patch.object(system_metrics_disk.psutil, "disk_partitions", return_value=[]),
            patch.object(system_metrics_disk.psutil, "disk_usage", return_value=usage),
        ):
            rows = system_metrics_disk.disk_metrics(
                12.345,
                67.891,
                lambda: {"mediaRoot": "M:/reachy-media", "nasRoot": "N:/reachy-nas"},
            )

        names = [row["name"] for row in rows]
        self.assertIn("root", names)
        self.assertIn("media", names)
        self.assertIn("nas", names)
        root = next(row for row in rows if row["name"] == "root")
        self.assertEqual(root["read_kbps"], 12.3)
        self.assertEqual(root["write_kbps"], 67.9)

    def test_disk_metrics_skips_unmounted_posix_media_paths(self) -> None:
        usage = SimpleNamespace(total=10 * 1024**3, used=3 * 1024**3, free=7 * 1024**3, percent=30.0)
        disk_usage_calls: list[str] = []

        def disk_usage(path: str) -> Any:
            disk_usage_calls.append(path)
            return usage

        with (
            patch.object(system_metrics_disk.os, "name", "posix"),
            patch.object(system_metrics_disk.psutil, "disk_partitions", return_value=[SimpleNamespace(mountpoint="/", device="/dev/root")]),
            patch.object(system_metrics_disk.psutil, "disk_usage", side_effect=disk_usage),
        ):
            rows = system_metrics_disk.disk_metrics(
                12.345,
                67.891,
                lambda: {"mediaRoot": "/mnt/reachy-media", "nasRoot": "/mnt/reachy-media"},
            )

        self.assertEqual([row["name"] for row in rows], ["root"])
        self.assertEqual(disk_usage_calls, ["/"])


if __name__ == "__main__":
    unittest.main()
