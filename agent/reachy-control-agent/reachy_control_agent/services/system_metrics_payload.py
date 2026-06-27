from __future__ import annotations

import os
import time
from pathlib import Path
from typing import Any

import psutil

from .system_metrics_disk import disk_metrics
from .system_metrics_model import MediaConfigProvider, SystemMetricsRuntime
from .system_metrics_network import network_metrics


def cpu_temp(thermal_path: Path = Path("/sys/class/thermal/thermal_zone0/temp")) -> float | None:
    if thermal_path.exists():
        try:
            return round(int(thermal_path.read_text().strip()) / 1000, 1)
        except ValueError:
            return None
    return None


def system_metrics(
    runtime: SystemMetricsRuntime,
    media_config_provider: MediaConfigProvider | None = None,
) -> dict[str, Any]:
    now = time.time()
    cpu_cores = psutil.cpu_percent(percpu=True)
    memory = psutil.virtual_memory()
    net = psutil.net_io_counters()
    net_pernic = psutil.net_io_counters(pernic=True)
    disk_io = psutil.disk_io_counters()

    elapsed_net = max(0.001, now - (runtime.last_net_time or now))
    elapsed_disk = max(0.001, now - (runtime.last_disk_time or now))
    rx_kbps = ((net.bytes_recv - runtime.last_net.bytes_recv) / elapsed_net / 1024) if runtime.last_net else 0.0
    tx_kbps = ((net.bytes_sent - runtime.last_net.bytes_sent) / elapsed_net / 1024) if runtime.last_net else 0.0
    read_kbps = 0.0
    write_kbps = 0.0
    if disk_io and runtime.last_disk:
        read_kbps = (disk_io.read_bytes - runtime.last_disk.read_bytes) / elapsed_disk / 1024
        write_kbps = (disk_io.write_bytes - runtime.last_disk.write_bytes) / elapsed_disk / 1024
    networks = network_metrics(runtime, net_pernic, elapsed_net, rx_kbps, tx_kbps)
    runtime.last_net = net
    runtime.last_net_pernic = net_pernic
    runtime.last_net_time = now
    runtime.last_disk = disk_io
    runtime.last_disk_time = now
    return {
        "timestamp": int(now * 1000),
        "cpu": {
            "percent": psutil.cpu_percent(),
            "temperature_c": cpu_temp(),
            "cores": cpu_cores,
            "load_average": list(os.getloadavg()) if hasattr(os, "getloadavg") else [],
        },
        "memory": {
            "total_mb": round(memory.total / 1024 / 1024, 1),
            "used_mb": round(memory.used / 1024 / 1024, 1),
            "available_mb": round(memory.available / 1024 / 1024, 1),
            "percent": memory.percent,
        },
        "disks": disk_metrics(read_kbps, write_kbps, media_config_provider),
        "network": networks,
        "uptime_seconds": int(now - psutil.boot_time()),
    }
