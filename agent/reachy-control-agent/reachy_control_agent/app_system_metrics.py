from __future__ import annotations

from typing import Any

from .services.system_metrics_disk import disk_metrics as disk_metrics_from_service
from .services.system_metrics_network import (
    network_addresses as network_addresses_from_service,
    network_metrics as network_metrics_from_service,
    wireless_signal_percent as wireless_signal_percent_from_service,
)
from .services.system_metrics_payload import cpu_temp as cpu_temp_from_service
from .services.system_metrics_payload import system_metrics as system_metrics_from_service
from .services.system_metrics_process import top_processes as top_processes_from_service


def network_addresses() -> dict[str, str]:
    return network_addresses_from_service()


def wireless_signal_percent() -> dict[str, float]:
    return wireless_signal_percent_from_service()


def network_metrics(
    runtime: Any,
    net_pernic: dict[str, Any],
    elapsed_net: float,
    rx_kbps: float,
    tx_kbps: float,
) -> list[dict[str, Any]]:
    return network_metrics_from_service(runtime.SYSTEM_METRICS_RUNTIME, net_pernic, elapsed_net, rx_kbps, tx_kbps)


def system_metrics(runtime: Any) -> dict[str, Any]:
    return system_metrics_from_service(runtime.SYSTEM_METRICS_RUNTIME, runtime.media_library.get_config)


def disk_metrics(runtime: Any, read_kbps: float, write_kbps: float) -> list[dict[str, Any]]:
    return disk_metrics_from_service(read_kbps, write_kbps, runtime.media_library.get_config)


def top_processes(limit: int = 40) -> list[dict[str, Any]]:
    return top_processes_from_service(limit)


def cpu_temp() -> float | None:
    return cpu_temp_from_service()
