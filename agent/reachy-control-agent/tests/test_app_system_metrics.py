from __future__ import annotations

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from reachy_control_agent import app_system_metrics  # noqa: E402
from tests.legacy_assertions import assert_app_module_names_absent  # noqa: E402


class AppSystemMetricsFacadeTests(unittest.TestCase):
    def test_network_metrics_uses_runtime_metrics_state(self) -> None:
        runtime_state = SimpleNamespace(last_net_pernic={})
        runtime = SimpleNamespace(SYSTEM_METRICS_RUNTIME=runtime_state)
        net_pernic = {"eth0": object()}
        expected = [{"name": "all", "rx_kbps": 1.0, "tx_kbps": 2.0}]

        with patch.object(app_system_metrics, "network_metrics_from_service", return_value=expected) as call:
            rows = app_system_metrics.network_metrics(runtime, net_pernic, 1.5, 1.0, 2.0)

        self.assertEqual(rows, expected)
        call.assert_called_once_with(runtime_state, net_pernic, 1.5, 1.0, 2.0)

    def test_system_and_disk_metrics_use_runtime_media_config_provider(self) -> None:
        runtime_state = object()
        media_library = SimpleNamespace(get_config=lambda: {"mediaRoot": "M:/reachy"})
        runtime = SimpleNamespace(SYSTEM_METRICS_RUNTIME=runtime_state, media_library=media_library)

        with (
            patch.object(app_system_metrics, "system_metrics_from_service", return_value={"ok": True}) as system_call,
            patch.object(app_system_metrics, "disk_metrics_from_service", return_value=[{"name": "media"}]) as disk_call,
        ):
            system = app_system_metrics.system_metrics(runtime)
            disks = app_system_metrics.disk_metrics(runtime, 12.3, 45.6)

        self.assertEqual(system, {"ok": True})
        self.assertEqual(disks, [{"name": "media"}])
        system_call.assert_called_once_with(runtime_state, media_library.get_config)
        disk_call.assert_called_once_with(12.3, 45.6, media_library.get_config)

    def test_system_metrics_helpers_are_retired_from_app_module_lazy_exports(self) -> None:
        assert_app_module_names_absent(
            self,
            (
                "network_addresses",
                "wireless_signal_percent",
                "network_metrics",
                "system_metrics",
                "disk_metrics",
                "top_processes",
                "cpu_temp",
            ),
        )


if __name__ == "__main__":
    unittest.main()
