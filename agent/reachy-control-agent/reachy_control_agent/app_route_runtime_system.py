from __future__ import annotations

from typing import Any

from . import app_system_metrics


class SystemMetricsRouteRuntimeMixin:
    @staticmethod
    def network_addresses() -> dict[str, str]:
        return app_system_metrics.network_addresses()

    @staticmethod
    def wireless_signal_percent() -> dict[str, float]:
        return app_system_metrics.wireless_signal_percent()

    def network_metrics(
        self,
        net_pernic: dict[str, Any],
        elapsed_net: float,
        rx_kbps: float,
        tx_kbps: float,
    ) -> list[dict[str, Any]]:
        return app_system_metrics.network_metrics(self, net_pernic, elapsed_net, rx_kbps, tx_kbps)

    def system_metrics(self) -> dict[str, Any]:
        return app_system_metrics.system_metrics(self)

    def disk_metrics(self, read_kbps: float, write_kbps: float) -> list[dict[str, Any]]:
        return app_system_metrics.disk_metrics(self, read_kbps, write_kbps)

    @staticmethod
    def top_processes(limit: int = 40) -> list[dict[str, Any]]:
        return app_system_metrics.top_processes(limit)

    @staticmethod
    def cpu_temp() -> float | None:
        return app_system_metrics.cpu_temp()
