from __future__ import annotations

import asyncio
import json
import math
import os
import re
import shutil
import time
from dataclasses import dataclass
from typing import Any

import httpx

from ..clients.netdata import netdata_charts, netdata_data, netdata_info

RANGE_SECONDS = {
    "live": 300,
    "5m": 300,
    "30m": 1800,
    "1h": 3600,
    "6h": 21600,
    "24h": 86400,
}

VIEW_IDS = {"overview", "disk", "network", "processes"}

IMPORTANT_CHARTS = (
    "system.cpu",
    "system.ram",
    "system.io",
    "net.wlan0",
    "disk_space./",
    "system.uptime",
)


@dataclass(frozen=True)
class ChartPayload:
    chart_id: str
    labels: list[str]
    rows: list[list[Any]]
    units: str = ""


def clamp_limit(value: int, *, minimum: int = 1, maximum: int = 360) -> int:
    return max(minimum, min(maximum, value))


def seconds_for_range(value: str) -> int:
    return RANGE_SECONDS.get(value, RANGE_SECONDS["live"])


def points_for_range(range_id: str, step: str) -> int:
    seconds = seconds_for_range(range_id)
    if step != "auto":
        try:
            requested_step = max(1, int(float(step)))
            return clamp_limit(math.ceil(seconds / requested_step))
        except (TypeError, ValueError):
            pass
    if seconds <= 300:
        return 60
    if seconds <= 1800:
        return 120
    return 180


def parse_chart_payload(chart_id: str, payload: Any, chart_meta: dict[str, Any] | None = None) -> ChartPayload:
    record = payload if isinstance(payload, dict) else {}
    labels = [str(item) for item in record.get("labels") or record.get("columns") or []]
    rows = record.get("data") if isinstance(record.get("data"), list) else []
    units = str(record.get("units") or (chart_meta or {}).get("units") or "")
    return ChartPayload(chart_id=chart_id, labels=labels, rows=rows, units=units)


def _timestamp_ms(value: Any) -> int:
    number = _number(value)
    if number is None:
        return int(time.time() * 1000)
    return int(number * 1000) if number < 100000000000 else int(number)


def _number(value: Any) -> float | None:
    if isinstance(value, bool):
        return float(value)
    if isinstance(value, (int, float)) and math.isfinite(value):
        return float(value)
    if isinstance(value, str):
        try:
            parsed = float(value.strip())
        except ValueError:
            return None
        return parsed if math.isfinite(parsed) else None
    return None


def _points(chart: ChartPayload, value_fn: Any) -> list[dict[str, float]]:
    points: list[dict[str, float]] = []
    for row in chart.rows:
        if not isinstance(row, list) or not row:
            continue
        value = value_fn(row)
        if value is None or not math.isfinite(value):
            continue
        points.append({"ts": _timestamp_ms(row[0]), "value": float(value)})
    return points


def _dimension_map(chart: ChartPayload, row: list[Any]) -> dict[str, float]:
    values: dict[str, float] = {}
    for index, label in enumerate(chart.labels[1:], start=1):
        if index >= len(row):
            continue
        value = _number(row[index])
        if value is not None:
            values[label] = value
    return values


def _latest_row(chart: ChartPayload) -> list[Any] | None:
    for row in reversed(chart.rows):
        if isinstance(row, list) and row:
            return row
    return None


def _sum_dimensions(chart: ChartPayload, row: list[Any], *, exclude: set[str] | None = None) -> float | None:
    values = _dimension_map(chart, row)
    exclude = exclude or set()
    selected = [value for key, value in values.items() if key not in exclude]
    if not selected:
        return None
    return sum(selected)


def _latest_sum(chart: ChartPayload, *, exclude: set[str] | None = None) -> float | None:
    row = _latest_row(chart)
    return None if row is None else _sum_dimensions(chart, row, exclude=exclude)


def _latest_dimension(chart: ChartPayload, names: tuple[str, ...]) -> float | None:
    row = _latest_row(chart)
    if row is None:
        return None
    values = _dimension_map(chart, row)
    for name in names:
        if name in values:
            return values[name]
    return None


def _rate_scale(units: str) -> float:
    normalized = units.lower()
    if "kilobit" in normalized or "kbit" in normalized:
        return 1 / 8
    return 1


def _disk_percent(chart: ChartPayload, row: list[Any]) -> float | None:
    values = _dimension_map(chart, row)
    used = abs(values.get("used", 0))
    total = sum(abs(value) for value in values.values())
    if total <= 0:
        return None
    return used / total * 100


def _memory_percent(chart: ChartPayload, row: list[Any]) -> float | None:
    values = _dimension_map(chart, row)
    used = abs(values.get("used", 0))
    total = sum(abs(value) for value in values.values())
    if total <= 0:
        return None
    return used / total * 100


def _chart_available(charts: dict[str, Any], chart_id: str) -> bool:
    return chart_id in charts


def _chart_meta(charts: dict[str, Any], chart_id: str) -> dict[str, Any]:
    value = charts.get(chart_id)
    return value if isinstance(value, dict) else {}


def _series(
    series_id: str,
    label: str,
    unit: str,
    chart: ChartPayload | None,
    value_fn: Any,
) -> dict[str, Any] | None:
    if chart is None:
        return None
    points = _points(chart, value_fn)
    if not points:
        return None
    return {"id": series_id, "label": label, "unit": unit, "points": points}


def _latest_from_series(series: dict[str, Any] | None) -> float | None:
    points = series.get("points") if isinstance(series, dict) else None
    if not points:
        return None
    value = points[-1].get("value")
    return _number(value)


def _safe_percent(value: float | None) -> float | None:
    if value is None:
        return None
    return max(0.0, min(100.0, value))


def _process_group_id(chart_id: str, suffix: str) -> str | None:
    match = re.fullmatch(rf"app\.(.+)_{re.escape(suffix)}", chart_id)
    return match.group(1) if match else None


def _display_group_name(group_id: str) -> str:
    known = {
        "reachy_daemon": "Reachy daemon",
        "reachy-mini-daemon": "Reachy daemon",
        "reachy_control_agent": "Control Agent",
        "reachy-control-agent": "Control Agent",
        "python": "Python processes (Reachy daemon, Agent API, workers)",
        "launcher": "Reachy daemon launcher",
        "netdata": "Netdata",
    }
    return known.get(group_id, group_id.replace("_", " "))


async def _fetch_chart(
    client: httpx.AsyncClient,
    netdata_url: str,
    charts: dict[str, Any],
    chart_id: str,
    *,
    after_seconds: int,
    points: int,
) -> ChartPayload | None:
    if chart_id not in charts:
        return None
    ok, payload = await netdata_data(client, netdata_url, chart_id, after_seconds=after_seconds, points=points)
    if not ok:
        return None
    return parse_chart_payload(chart_id, payload, _chart_meta(charts, chart_id))


def _chart_ids_with_prefix(charts: dict[str, Any], prefix: str) -> list[str]:
    return sorted(chart_id for chart_id in charts if chart_id.startswith(prefix))


def _first_chart(charts: dict[str, Any], prefixes: tuple[str, ...]) -> str | None:
    for prefix in prefixes:
        matches = _chart_ids_with_prefix(charts, prefix)
        if matches:
            return matches[0]
    return None


async def metrics_catalog(client: httpx.AsyncClient, netdata_url: str) -> dict[str, Any]:
    info_ok, info = await netdata_info(client, netdata_url)
    charts_ok, charts_payload = await netdata_charts(client, netdata_url)
    charts = charts_payload.get("charts", {}) if isinstance(charts_payload, dict) else {}
    if not charts_ok:
        return {
            "source": {"kind": "netdata", "url": netdata_url, "reachable": False},
            "availableCharts": [],
            "missingCharts": list(IMPORTANT_CHARTS),
            "processGroups": [],
            "error": charts_payload,
        }
    process_groups = sorted(
        {
            group
            for chart_id in charts
            for group in [_process_group_id(chart_id, "cpu_utilization")]
            if group
        }
    )
    return {
        "source": {
            "kind": "netdata",
            "url": netdata_url,
            "reachable": True,
            "version": info.get("version") if info_ok and isinstance(info, dict) else None,
        },
        "availableCharts": sorted(chart_id for chart_id in IMPORTANT_CHARTS if _chart_available(charts, chart_id)),
        "missingCharts": sorted(chart_id for chart_id in IMPORTANT_CHARTS if not _chart_available(charts, chart_id)),
        "chartCount": len(charts),
        "processGroups": [{"id": group, "label": _display_group_name(group)} for group in process_groups],
    }


async def metrics_recent(
    client: httpx.AsyncClient,
    netdata_url: str,
    *,
    view: str,
    range_id: str,
    step: str,
) -> dict[str, Any]:
    if view not in VIEW_IDS:
        view = "overview"
    seconds = seconds_for_range(range_id)
    points = points_for_range(range_id, step)
    started = time.monotonic()
    charts_ok, charts_payload = await netdata_charts(client, netdata_url)
    if not charts_ok:
        return {
            "view": view,
            "range": range_id,
            "source": {"kind": "netdata", "url": netdata_url, "reachable": False},
            "series": [],
            "cards": [],
            "tables": {},
            "events": [],
            "missingCharts": list(IMPORTANT_CHARTS),
            "error": charts_payload,
        }

    charts = charts_payload.get("charts", {}) if isinstance(charts_payload, dict) else {}
    fetched: dict[str, ChartPayload | None] = {}

    async def fetch(chart_id: str | None) -> ChartPayload | None:
        if not chart_id:
            return None
        if chart_id not in fetched:
            fetched[chart_id] = await _fetch_chart(
                client,
                netdata_url,
                charts,
                chart_id,
                after_seconds=seconds,
                points=points,
            )
        return fetched[chart_id]

    network_meta: dict[str, dict[str, Any]] = {}
    mount_meta: dict[str, dict[str, Any]] = {}
    net_chart_id: str | None = None
    await_chart_id = _first_chart(charts, ("disk_await.",))

    requested_chart_ids: list[str] = []
    if view == "overview":
        requested_chart_ids = ["system.cpu", "system.ram", "disk_space./"]
        if await_chart_id:
            requested_chart_ids.append(await_chart_id)
    elif view == "disk":
        requested_chart_ids = ["system.io", "disk_space./"]
        if await_chart_id:
            requested_chart_ids.append(await_chart_id)
        mount_meta = await _mount_metadata()
    elif view == "network":
        network_meta = await _network_metadata()
        net_chart_id = _preferred_network_chart(charts, network_meta)
        if net_chart_id:
            requested_chart_ids.append(net_chart_id)

    requested_chart_ids = list(dict.fromkeys(requested_chart_ids))
    requested_payloads = await asyncio.gather(*(fetch(chart_id) for chart_id in requested_chart_ids))
    requested = dict(zip(requested_chart_ids, requested_payloads))

    cpu = requested.get("system.cpu")
    ram = requested.get("system.ram")
    io = requested.get("system.io")
    net = requested.get(net_chart_id) if net_chart_id else None
    disk_space = requested.get("disk_space./")
    disk_await = requested.get(await_chart_id) if await_chart_id else None

    cpu_series = _series("cpu_percent", "CPU", "%", cpu, lambda row: _sum_dimensions(cpu, row, exclude={"idle"}) if cpu else None)
    mem_series = _series("memory_percent", "Memory", "%", ram, lambda row: _memory_percent(ram, row) if ram else None)
    disk_series = _series("disk_percent", "Disk", "%", disk_space, lambda row: _disk_percent(disk_space, row) if disk_space else None)
    disk_read_series = _series("disk_read_kbps", "Read", "KB/s", io, lambda row: abs(_dimension_map(io, row).get("in", 0)) if io else None)
    disk_write_series = _series("disk_write_kbps", "Write", "KB/s", io, lambda row: abs(_dimension_map(io, row).get("out", 0)) if io else None)
    scale = _rate_scale(net.units) if net else 1
    rx_series = _series("network_rx_kbps", "Download", "KB/s", net, lambda row: abs(_dimension_map(net, row).get("received", 0)) * scale if net else None)
    tx_series = _series("network_tx_kbps", "Upload", "KB/s", net, lambda row: abs(_dimension_map(net, row).get("sent", 0)) * scale if net else None)
    await_read_series = _series("disk_await_read_ms", "Read await", "ms", disk_await, lambda row: abs(_dimension_map(disk_await, row).get("reads", 0)) if disk_await else None)
    await_write_series = _series("disk_await_write_ms", "Write await", "ms", disk_await, lambda row: abs(_dimension_map(disk_await, row).get("writes", 0)) if disk_await else None)

    process_groups = (
        await _process_group_payload(client, netdata_url, charts, seconds=seconds, points=points)
        if view == "processes"
        else {"groups": [], "series": []}
    )
    fetch_latency_ms = int((time.monotonic() - started) * 1000)

    cards_by_view = {
        "overview": [
            _card("cpu", "CPU", _latest_from_series(cpu_series), "%", "memory"),
            _card("memory", "Memory", _latest_from_series(mem_series), "%", "storage"),
            _card("disk", "Disk", _latest_from_series(disk_series), "%", "disk"),
        ],
        "disk": [_card("disk", "Disk", _latest_from_series(disk_series), "%", "disk")],
        "network": [],
        "processes": [],
    }
    cards = [
        *cards_by_view[view],
        _card("latency", "Fetch latency", float(fetch_latency_ms), "ms", "latency"),
    ]
    series_by_view = {
        "overview": [cpu_series, mem_series, disk_series, await_read_series, await_write_series],
        "disk": [disk_read_series, disk_write_series, await_read_series, await_write_series],
        "network": [rx_series, tx_series],
        "processes": process_groups["series"],
    }
    tables = {
        "diskMounts": _disk_mounts(charts, disk_space, mount_meta) if view == "disk" else [],
        "networkInterfaces": _network_interfaces(charts, net, network_meta) if view == "network" else [],
        "processGroups": process_groups["groups"],
        "recentSamples": _recent_samples(series_by_view[view]),
    }
    required_charts = {
        "overview": ["system.cpu", "system.ram", "disk_space./", "disk_await.*"],
        "disk": ["system.io", "disk_space./", "disk_await.*"],
        "network": [net_chart_id or "net.*"],
        "processes": ["apps.*.cpu_utilization"],
    }[view]
    missing_charts = [
        chart_id
        for chart_id in required_charts
        if (
            not any(key.startswith(chart_id[:-1]) for key in charts)
            if chart_id.endswith("*")
            else chart_id not in charts
        )
    ]
    source_components = ["netdata_history"]
    if view == "disk":
        source_components.append("host_mount_snapshot")
    elif view == "network":
        source_components.append("host_network_snapshot")
    return {
        "view": view,
        "range": range_id,
        "step": step,
        "source": {
            "kind": "netdata",
            "url": netdata_url,
            "reachable": True,
            "latencyMs": fetch_latency_ms,
            "components": source_components,
            "observedAt": int(time.time() * 1000),
        },
        "series": [item for item in series_by_view[view] if item],
        "cards": [item for item in cards if item.get("value") is not None],
        "tables": tables,
        "events": _events(view, tables, cards),
        "missingCharts": sorted(missing_charts),
    }


async def metrics_summary(client: httpx.AsyncClient, netdata_url: str) -> dict[str, Any]:
    payload = await metrics_recent(client, netdata_url, view="overview", range_id="live", step="auto")
    return {
        "source": payload.get("source"),
        "cards": payload.get("cards", []),
        "tables": payload.get("tables", {}),
        "missingCharts": payload.get("missingCharts", []),
    }


def _card(card_id: str, label: str, value: float | None, unit: str, icon: str) -> dict[str, Any]:
    return {
        "id": card_id,
        "label": label,
        "value": _safe_percent(value) if unit == "%" else value,
        "unit": unit,
        "icon": icon,
    }


async def _process_group_payload(
    client: httpx.AsyncClient,
    netdata_url: str,
    charts: dict[str, Any],
    *,
    seconds: int,
    points: int,
) -> dict[str, Any]:
    cpu_charts = {
        group: chart_id
        for chart_id in charts
        for group in [_process_group_id(chart_id, "cpu_utilization")]
        if group
    }
    mem_charts = {
        group: chart_id
        for chart_id in charts
        for group in [_process_group_id(chart_id, "mem_usage")]
        if group
    }
    groups: list[dict[str, Any]] = []
    series: list[dict[str, Any]] = []

    async def fetch_group(group_id: str, chart_id: str) -> tuple[str, str, ChartPayload | None, ChartPayload | None]:
        mem_chart_id = mem_charts.get(group_id)
        cpu_chart, mem_chart = await asyncio.gather(
            _fetch_chart(client, netdata_url, charts, chart_id, after_seconds=seconds, points=points),
            _fetch_chart(client, netdata_url, charts, mem_chart_id, after_seconds=seconds, points=points)
            if mem_chart_id
            else asyncio.sleep(0, result=None),
        )
        return group_id, chart_id, cpu_chart, mem_chart

    group_payloads = await asyncio.gather(
        *(fetch_group(group_id, chart_id) for group_id, chart_id in sorted(cpu_charts.items()))
    )
    for group_id, chart_id, cpu_chart, mem_chart in group_payloads:
        if cpu_chart is None:
            continue
        cpu_value = _latest_sum(cpu_chart)
        mem_chart_id = mem_charts.get(group_id)
        mem_mb = _latest_sum(mem_chart) if mem_chart else None
        label = _display_group_name(group_id)
        groups.append(
            {
                "id": group_id,
                "label": label,
                "cpuPercent": cpu_value,
                "memoryMb": mem_mb,
                "cpuChart": chart_id,
                "memoryChart": mem_chart_id,
            }
        )
        group_series = _series(
            f"process.{group_id}.cpu",
            label,
            "%",
            cpu_chart,
            lambda row, chart=cpu_chart: _sum_dimensions(chart, row),
        )
        if group_series:
            series.append(group_series)
    groups.sort(key=lambda item: item.get("cpuPercent") or 0, reverse=True)
    return {"groups": groups[:24], "series": series[:10]}


def _disk_mounts(
    charts: dict[str, Any],
    root_chart: ChartPayload | None,
    mount_meta: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    represented_mounts: set[str] = set()
    for chart_id in sorted(chart for chart in charts if chart.startswith("disk_space.")):
        mount = _mount_from_disk_chart(chart_id)
        represented_mounts.add(mount)
        meta = _metadata_for_mount(mount, mount_meta)
        if chart_id == "disk_space./" and root_chart is not None:
            latest = _latest_row(root_chart)
            percent = _disk_percent(root_chart, latest) if latest else None
            values = _dimension_map(root_chart, latest) if latest else {}
            used = abs(values.get("used", 0)) or _number(meta.get("usedGb"))
            available = abs(values.get("avail", 0)) or _number(meta.get("availableGb"))
            reserved = abs(values.get("reserved", 0))
            total = used + available + reserved if used is not None and available is not None else _number(meta.get("totalGb"))
            rows.append(
                {
                    "name": meta.get("name") or "root",
                    "mount": mount,
                    "usedGb": used,
                    "availableGb": available,
                    "totalGb": total,
                    "percent": percent,
                    "filesystem": meta.get("filesystem"),
                    "kind": meta.get("kind"),
                    "device": meta.get("device"),
                    "status": meta.get("status") or "mounted",
                    "isNas": bool(meta.get("isNas")),
                    "sourceChart": chart_id,
                }
            )
        else:
            row: dict[str, Any] = {
                "name": meta.get("name") or _mount_name(mount) or chart_id,
                "mount": mount,
                "sourceChart": chart_id,
            }
            row.update({key: value for key, value in meta.items() if value is not None})
            rows.append(row)
    for mount, meta in sorted(mount_meta.items()):
        if mount in represented_mounts:
            continue
        if not meta.get("isNas"):
            continue
        row = {"name": meta.get("name") or _mount_name(mount), "mount": mount, "sourceChart": None}
        row.update({key: value for key, value in meta.items() if value is not None})
        rows.append(row)
    return rows


def _network_interfaces(
    charts: dict[str, Any],
    net: ChartPayload | None,
    network_meta: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    chart_names = {
        chart_id.removeprefix("net.")
        for chart_id in charts
        if chart_id.startswith("net.") and chart_id not in {"net.lo"}
    }
    names = sorted(chart_names | set(network_meta))
    for name in names:
        meta = dict(network_meta.get(name, {}))
        row: dict[str, Any] = {"name": name, **meta}
        if net is not None and name == net.chart_id.removeprefix("net."):
            latest = _latest_row(net)
            if latest is not None:
                values = _dimension_map(net, latest)
                scale = _rate_scale(net.units)
                row.update(
                    {
                        "rxKbps": abs(values.get("received", 0)) * scale,
                        "txKbps": abs(values.get("sent", 0)) * scale,
                        "sourceChart": net.chart_id,
                    }
                )
        elif name in chart_names:
            row["sourceChart"] = f"net.{name}"
        rows.append(row)
    return rows


def _legacy_network_interfaces(net: ChartPayload | None) -> list[dict[str, Any]]:
    if net is None:
        return []
    row = _latest_row(net)
    if row is None:
        return []
    values = _dimension_map(net, row)
    scale = _rate_scale(net.units)
    return [
        {
            "name": net.chart_id.removeprefix("net."),
            "rxKbps": abs(values.get("received", 0)) * scale,
            "txKbps": abs(values.get("sent", 0)) * scale,
            "sourceChart": net.chart_id,
        }
    ]


def _recent_samples(series: list[dict[str, Any] | None]) -> list[dict[str, Any]]:
    keyed = {item["id"]: item["points"] for item in series if item and item.get("points")}
    timestamps = sorted({point["ts"] for points in keyed.values() for point in points}, reverse=True)[:8]
    rows: list[dict[str, Any]] = []
    for timestamp in timestamps:
        row: dict[str, Any] = {"ts": timestamp}
        for key, points in keyed.items():
            for point in reversed(points):
                if point["ts"] == timestamp:
                    row[key] = point["value"]
                    break
        rows.append(row)
    return rows


def _events(view: str, tables: dict[str, Any], cards: list[dict[str, Any]]) -> list[dict[str, Any]]:
    events: list[dict[str, Any]] = []
    for card in cards:
        value = card.get("value")
        if card.get("unit") == "%" and isinstance(value, (int, float)) and value >= 85:
            events.append({"level": "warn", "message": f"{card['label']} high: {value:.0f}%", "source": "netdata"})
    if view == "processes" and not tables.get("processGroups"):
        events.append({"level": "warn", "message": "No Netdata process groups reported", "source": "netdata"})
    if view == "disk":
        for mount in tables.get("diskMounts", []):
            percent = _number(mount.get("percent")) if isinstance(mount, dict) else None
            if percent is not None and percent >= 90:
                events.append({"level": "warn", "message": f"Disk mount {mount.get('mount')} is {percent:.0f}% used", "source": "netdata"})
            if isinstance(mount, dict) and mount.get("isNas") and mount.get("status") != "mounted":
                events.append({"level": "warn", "message": f"NAS mount {mount.get('mount')} is not mounted", "source": "mount"})
    if view == "network":
        for iface in tables.get("networkInterfaces", []):
            if not isinstance(iface, dict):
                continue
            signal = _number(iface.get("signalPercent"))
            if signal is not None and signal < 45:
                events.append({"level": "warn", "message": f"WiFi signal on {iface.get('name')} is {signal:.0f}%", "source": "iw"})
            loss = _number(iface.get("packetLossPercent"))
            if loss is not None and loss > 0:
                events.append({"level": "warn", "message": f"Gateway ping loss on {iface.get('name')}: {loss:.0f}%", "source": "ping"})
    return events[:8]


async def _run_command(args: list[str], *, timeout: float = 1.2) -> str | None:
    if not args or shutil.which(args[0]) is None:
        return None
    try:
        process = await asyncio.create_subprocess_exec(
            *args,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.DEVNULL,
        )
        stdout, _ = await asyncio.wait_for(process.communicate(), timeout=timeout)
    except (OSError, asyncio.TimeoutError):
        return None
    if process.returncode != 0:
        return None
    return stdout.decode("utf-8", errors="replace").strip()


async def _mount_metadata() -> dict[str, dict[str, Any]]:
    output = await _run_command(["findmnt", "-J", "-b", "-o", "TARGET,SOURCE,FSTYPE,SIZE,USED,AVAIL,OPTIONS"])
    if not output:
        return {}
    try:
        payload = json.loads(output)
    except json.JSONDecodeError:
        return {}
    rows: dict[str, dict[str, Any]] = {}

    def visit(items: Any) -> None:
        if not isinstance(items, list):
            return
        for item in items:
            if not isinstance(item, dict):
                continue
            target = str(item.get("target") or "")
            if target:
                rows[target] = _mount_row(target, item)
            visit(item.get("children"))

    visit(payload.get("filesystems"))
    return rows


def _mount_row(target: str, item: dict[str, Any]) -> dict[str, Any]:
    fstype = str(item.get("fstype") or "")
    source = str(item.get("source") or "")
    size_gb = _bytes_to_gb(_number(item.get("size")))
    used_gb = _bytes_to_gb(_number(item.get("used")))
    available_gb = _bytes_to_gb(_number(item.get("avail")))
    percent = used_gb / size_gb * 100 if used_gb is not None and size_gb and size_gb > 0 else None
    is_nas = _is_nas_mount(fstype, source, target)
    return {
        "name": "root" if target == "/" else ("nas-share" if is_nas else _mount_name(target)),
        "mount": target,
        "device": source or None,
        "filesystem": fstype or None,
        "kind": "nas" if is_nas else ("virtual" if fstype in {"tmpfs", "devtmpfs", "overlay"} else "local"),
        "status": "mounted",
        "isNas": is_nas,
        "totalGb": size_gb,
        "usedGb": used_gb,
        "availableGb": available_gb,
        "percent": percent,
    }


def _mount_from_disk_chart(chart_id: str) -> str:
    mount = chart_id.removeprefix("disk_space.")
    if mount == "_":
        return "/"
    return mount or chart_id


def _metadata_for_mount(mount: str, metadata: dict[str, dict[str, Any]]) -> dict[str, Any]:
    if mount in metadata:
        return metadata[mount]
    if mount and not mount.startswith("/"):
        candidate = "/" + mount.replace("_", "/")
        if candidate in metadata:
            return metadata[candidate]
    return {}


def _mount_name(mount: str) -> str:
    if mount == "/":
        return "root"
    normalized = mount.rstrip("/")
    return os.path.basename(normalized) if normalized else mount


def _bytes_to_gb(value: float | None) -> float | None:
    if value is None or value <= 0:
        return None
    return value / 1024 / 1024 / 1024


def _is_nas_mount(fstype: str, source: str, target: str) -> bool:
    normalized_fs = fstype.lower()
    normalized_source = source.lower()
    normalized_target = target.lower()
    return (
        normalized_fs in {"nfs", "nfs4", "cifs", "smb3", "sshfs"}
        or ":" in source
        or normalized_source.startswith("//")
        or "nas" in normalized_target
    )


async def _network_metadata() -> dict[str, dict[str, Any]]:
    metadata: dict[str, dict[str, Any]] = {}
    await _merge_ip_metadata(metadata)
    await _merge_route_metadata(metadata)
    await _merge_dns_metadata(metadata)
    await _merge_wifi_metadata(metadata)
    await _merge_gateway_latency(metadata)
    return metadata


async def _merge_ip_metadata(metadata: dict[str, dict[str, Any]]) -> None:
    output = await _run_command(["ip", "-j", "addr"])
    if not output:
        return
    try:
        rows = json.loads(output)
    except json.JSONDecodeError:
        return
    if not isinstance(rows, list):
        return
    for item in rows:
        if not isinstance(item, dict):
            continue
        name = str(item.get("ifname") or "")
        if not name or name == "lo":
            continue
        row = metadata.setdefault(name, {})
        state = str(item.get("operstate") or "").lower()
        if state:
            row["status"] = "connected" if state == "up" else state
        for addr in item.get("addr_info") or []:
            if isinstance(addr, dict) and addr.get("family") == "inet" and addr.get("local"):
                row["ip"] = str(addr["local"])
                break


async def _merge_route_metadata(metadata: dict[str, dict[str, Any]]) -> None:
    output = await _run_command(["ip", "route"])
    if not output:
        return
    for line in output.splitlines():
        parts = line.split()
        if not parts or parts[0] != "default" or "dev" not in parts:
            continue
        dev = parts[parts.index("dev") + 1] if parts.index("dev") + 1 < len(parts) else None
        if not dev:
            continue
        row = metadata.setdefault(dev, {})
        if "via" in parts and parts.index("via") + 1 < len(parts):
            row["gateway"] = parts[parts.index("via") + 1]


async def _merge_dns_metadata(metadata: dict[str, dict[str, Any]]) -> None:
    dns_by_iface: dict[str, list[str]] = {}
    output = await _run_command(["resolvectl", "dns"])
    if output:
        for line in output.splitlines():
            match = re.match(r"Link\s+\d+\s+\(([^)]+)\):\s+(.+)", line.strip())
            if match:
                dns_by_iface[match.group(1)] = match.group(2).split()
    if not dns_by_iface:
        nameservers: list[str] = []
        try:
            with open("/etc/resolv.conf", "r", encoding="utf-8", errors="replace") as handle:
                for line in handle:
                    parts = line.split()
                    if len(parts) >= 2 and parts[0] == "nameserver":
                        nameservers.append(parts[1])
        except OSError:
            nameservers = []
        if nameservers:
            for name in metadata:
                metadata[name]["dns"] = nameservers
            return
    for name, dns in dns_by_iface.items():
        if name in metadata:
            metadata[name]["dns"] = dns


async def _merge_wifi_metadata(metadata: dict[str, dict[str, Any]]) -> None:
    candidates = [name for name in metadata if name.startswith(("wl", "wlan", "wifi"))]
    if not candidates:
        output = await _run_command(["iw", "dev"])
        candidates = re.findall(r"Interface\s+(\S+)", output or "")
    for name in candidates:
        output = await _run_command(["iw", "dev", name, "link"])
        if not output or "Not connected" in output:
            continue
        row = metadata.setdefault(name, {})
        row["status"] = "connected"
        for line in output.splitlines():
            text = line.strip()
            if text.startswith("SSID:"):
                row["ssid"] = text.split(":", 1)[1].strip()
            elif text.startswith("signal:"):
                dbm = _number(text.split(":", 1)[1].replace("dBm", "").strip())
                if dbm is not None:
                    row["signalDbm"] = dbm
                    row["signalPercent"] = max(0.0, min(100.0, 2 * (dbm + 100)))
            elif text.startswith("tx bitrate:"):
                match = re.search(r"([0-9.]+)\s*MBit/s", text)
                if match:
                    row["linkSpeedMbps"] = _number(match.group(1))
            elif text.startswith("freq:"):
                freq = _number(text.split(":", 1)[1])
                if freq is not None:
                    row["band"] = "6 GHz" if freq >= 5925 else ("5 GHz" if freq >= 4900 else "2.4 GHz")
                    row["channel"] = _wifi_channel(freq)


async def _merge_gateway_latency(metadata: dict[str, dict[str, Any]]) -> None:
    for row in metadata.values():
        gateway = row.get("gateway")
        if not gateway:
            continue
        output = await _run_command(["ping", "-c", "1", "-W", "1", str(gateway)], timeout=1.5)
        if not output:
            row["packetLossPercent"] = 100.0
            continue
        loss = re.search(r"([0-9.]+)%\s*packet loss", output)
        if loss:
            row["packetLossPercent"] = _number(loss.group(1))
        latency = re.search(r"time=([0-9.]+)\s*ms", output)
        if latency:
            row["latencyMs"] = _number(latency.group(1))


def _wifi_channel(freq: float) -> int | None:
    if 2412 <= freq <= 2484:
        return 14 if freq == 2484 else int((freq - 2407) / 5)
    if 5000 <= freq <= 5895:
        return int((freq - 5000) / 5)
    if 5955 <= freq <= 7115:
        return int((freq - 5950) / 5)
    return None


def _preferred_network_chart(charts: dict[str, Any], metadata: dict[str, dict[str, Any]]) -> str | None:
    if "net.wlan0" in charts:
        return "net.wlan0"
    connected_wifi = [
        name
        for name, row in metadata.items()
        if name.startswith(("wl", "wlan", "wifi")) and row.get("status") == "connected"
    ]
    for name in connected_wifi:
        chart_id = f"net.{name}"
        if chart_id in charts:
            return chart_id
    for chart_id in sorted(charts):
        if chart_id.startswith("net.") and chart_id != "net.lo":
            return chart_id
    return None
