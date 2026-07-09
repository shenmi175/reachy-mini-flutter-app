from __future__ import annotations

from typing import Any

import psutil


def top_processes(limit: int = 40) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for proc in psutil.process_iter(["pid", "name", "username", "status", "cpu_percent", "memory_percent", "memory_info", "cmdline", "num_threads"]):
        try:
            info = proc.info
            cmdline = info.get("cmdline") or []
            identity = process_identity(info.get("name"), cmdline)
            rows.append({
                "pid": info["pid"],
                "name": info.get("name") or f"pid {info['pid']}",
                "username": info.get("username"),
                "status": info.get("status"),
                "cpu_percent": info.get("cpu_percent") or 0,
                "memory_percent": round(info.get("memory_percent") or 0, 2),
                "memory_rss_mb": round((info.get("memory_info").rss if info.get("memory_info") else 0) / 1024 / 1024, 1),
                "threads": info.get("num_threads"),
                "cmdline": cmdline,
                **identity,
            })
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue
    return sorted(rows, key=lambda item: item["cpu_percent"], reverse=True)[:limit]


def process_identity(name: str | None, cmdline: list[str]) -> dict[str, str]:
    command = " ".join(str(part) for part in cmdline if part).strip()
    if "launcher.sh" in command and "reachy_mini" in command:
        return {"display_name": "Reachy daemon launcher", "owner_kind": "reachy-daemon-launcher"}
    if "reachy_mini.daemon.app.main" in command:
        return {"display_name": "Reachy daemon", "owner_kind": "reachy-daemon"}
    if "reachy_control_agent.workers.official_webrtc_media_worker" in command:
        return {"display_name": "Agent WebRTC worker", "owner_kind": "agent-webrtc-worker"}
    if "reachy_control_agent.app" in command or "/opt/reachy-control-agent" in command:
        return {"display_name": "Control Agent API", "owner_kind": "control-agent"}
    return {}
