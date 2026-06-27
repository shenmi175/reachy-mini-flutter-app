from __future__ import annotations

import socket
from pathlib import Path
from typing import Any

import psutil

from .system_metrics_model import SystemMetricsRuntime


def network_addresses() -> dict[str, str]:
    addresses: dict[str, str] = {}
    for name, rows in psutil.net_if_addrs().items():
        for row in rows:
            if row.family == socket.AF_INET and row.address and not row.address.startswith("127."):
                addresses[name] = row.address
                break
    return addresses


def wireless_signal_percent(wireless_path: Path = Path("/proc/net/wireless")) -> dict[str, float]:
    if not wireless_path.exists():
        return {}

    signals: dict[str, float] = {}
    try:
        lines = wireless_path.read_text(encoding="utf-8", errors="ignore").splitlines()[2:]
    except OSError:
        return signals

    for line in lines:
        if ":" not in line:
            continue
        name, payload = line.split(":", 1)
        fields = payload.split()
        if len(fields) < 2:
            continue
        try:
            quality = float(fields[1].rstrip("."))
        except ValueError:
            continue
        signals[name.strip()] = round(max(0.0, min(100.0, quality / 70.0 * 100.0)), 1)
    return signals


def network_metrics(
    runtime: SystemMetricsRuntime,
    net_pernic: dict[str, Any],
    elapsed_net: float,
    rx_kbps: float,
    tx_kbps: float,
) -> list[dict[str, Any]]:
    addresses = network_addresses()
    wireless = wireless_signal_percent()
    stats = psutil.net_if_stats()
    rows: list[dict[str, Any]] = []

    for name, counters in sorted(net_pernic.items()):
        if name == "lo":
            continue
        previous = runtime.last_net_pernic.get(name)
        rx_rate = ((counters.bytes_recv - previous.bytes_recv) / elapsed_net / 1024) if previous else 0.0
        tx_rate = ((counters.bytes_sent - previous.bytes_sent) / elapsed_net / 1024) if previous else 0.0
        row: dict[str, Any] = {
            "name": name,
            "rx_kbps": round(max(0.0, rx_rate), 1),
            "tx_kbps": round(max(0.0, tx_rate), 1),
            "connected": bool(stats.get(name).isup) if name in stats else None,
        }
        if name in addresses:
            row["address"] = addresses[name]
        if name in wireless:
            row["signal_percent"] = wireless[name]
        rows.append(row)

    if rows:
        return rows

    return [{
        "name": "all",
        "rx_kbps": round(rx_kbps, 1),
        "tx_kbps": round(tx_kbps, 1),
    }]
