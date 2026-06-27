from __future__ import annotations

import os
from pathlib import Path
from typing import Any

import psutil

from .system_metrics_model import MediaConfigProvider


def should_probe_mount(mount: str, mounted_paths: set[str]) -> bool:
    if mount == "/":
        return True
    if os.name == "nt":
        return True
    return mount.rstrip("/") in mounted_paths


def disk_metrics(
    read_kbps: float,
    write_kbps: float,
    media_config_provider: MediaConfigProvider | None = None,
) -> list[dict[str, Any]]:
    candidates: list[tuple[str, str]] = [("root", "/")]
    partitions = psutil.disk_partitions(all=False)
    mounted_paths = {(partition.mountpoint.rstrip("/") or "/") for partition in partitions}
    if media_config_provider:
        try:
            config = media_config_provider()
            for key in ("mediaRoot", "nasRoot"):
                path = str(config.get(key) or "").strip()
                if path:
                    candidates.append(("media" if key == "mediaRoot" else "nas", path))
        except Exception:  # noqa: BLE001
            pass
    candidates.append(("reachy-media", "/mnt/reachy-media"))
    for partition in partitions:
        mountpoint = partition.mountpoint
        if mountpoint == "/" or mountpoint.startswith(("/mnt/", "/media/", "/data/")):
            candidates.append((Path(mountpoint).name or partition.device or mountpoint, mountpoint))

    rows: list[dict[str, Any]] = []
    seen: set[str] = set()
    for name, mount in candidates:
        normalized_mount = mount.rstrip("/") or "/"
        if not should_probe_mount(normalized_mount, mounted_paths):
            continue
        resolved = normalized_mount
        if resolved in seen:
            continue
        seen.add(resolved)
        try:
            usage = psutil.disk_usage(mount)
        except OSError:
            continue
        is_root = mount == "/"
        rows.append({
            "name": "root" if is_root else name,
            "mount": mount,
            "total_gb": round(usage.total / 1024 / 1024 / 1024, 1),
            "used_gb": round(usage.used / 1024 / 1024 / 1024, 1),
            "available_gb": round(usage.free / 1024 / 1024 / 1024, 1),
            "percent": usage.percent,
            "read_kbps": round(read_kbps, 1) if is_root else 0.0,
            "write_kbps": round(write_kbps, 1) if is_root else 0.0,
        })
    return rows
