from __future__ import annotations

from typing import Any

import psutil


def top_processes(limit: int = 40) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for proc in psutil.process_iter(["pid", "name", "username", "status", "cpu_percent", "memory_percent", "memory_info", "cmdline", "num_threads"]):
        try:
            info = proc.info
            rows.append({
                "pid": info["pid"],
                "name": info.get("name") or f"pid {info['pid']}",
                "username": info.get("username"),
                "status": info.get("status"),
                "cpu_percent": info.get("cpu_percent") or 0,
                "memory_percent": round(info.get("memory_percent") or 0, 2),
                "memory_rss_mb": round((info.get("memory_info").rss if info.get("memory_info") else 0) / 1024 / 1024, 1),
                "threads": info.get("num_threads"),
                "cmdline": info.get("cmdline") or [],
            })
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue
    return sorted(rows, key=lambda item: item["cpu_percent"], reverse=True)[:limit]
