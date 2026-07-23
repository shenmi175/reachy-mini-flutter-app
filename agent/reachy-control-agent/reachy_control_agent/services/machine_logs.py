from __future__ import annotations

from datetime import datetime
import hashlib
from typing import Any

from ..schemas.envelope import envelope_ok
from .command_route import recent_command_log_entries
from .controlled_commands import ControlledCommandRunner


class MachineLogService:
    def __init__(self, runner: ControlledCommandRunner | None = None) -> None:
        self._runner = runner or ControlledCommandRunner()

    async def recent(self, *, limit: int = 80, since_id: str | None = None) -> dict[str, Any]:
        effective_limit = max(1, min(limit, 200))
        errors: list[dict[str, Any]] = []
        entries = recent_command_log_entries(limit=effective_limit, since_id=since_id)
        journal_entries, journal_error = await self._journal_entries()
        if journal_error is not None:
            errors.append(journal_error)
        entries = [*entries, *journal_entries]
        entries.sort(key=lambda item: str(item.get("timestamp") or ""))
        entries = entries[-effective_limit:]
        next_since_id = _next_since_id(entries, since_id)
        return envelope_ok(
            {
                "entries": entries,
                "nextSinceId": next_since_id,
                "degraded": bool(errors),
                "errors": errors,
            },
            "logs",
        )

    async def _journal_entries(self) -> tuple[list[dict[str, Any]], dict[str, Any] | None]:
        if not self._runner.exists("journalctl") or not self._runner.exists("sudo"):
            return [], {"code": "journalctl_unavailable", "message": "journalctl is not available"}
        output = await self._runner.run(
            [
                "sudo",
                "-n",
                "journalctl",
                "-u",
                "reachy-control-agent.service",
                "-u",
                "reachy-mini-daemon.service",
                "-n",
                "80",
                "--no-pager",
                "-o",
                "short-iso",
            ],
            timeout=3,
        )
        if not output.ok:
            return [], {
                "code": "journal_read_failed",
                "message": output.stderr or output.stdout or "journalctl failed",
                "detail": output.as_dict(),
            }
        return [
            _journal_entry(line)
            for line in output.stdout.splitlines()
            if line.strip() and not _is_log_poll_access(line)
        ], None


def _journal_entry(line: str) -> dict[str, Any]:
    timestamp, message = _split_journal_line(line)
    source = "daemon" if "reachy-mini-daemon" in line else "control-agent"
    return {
        "id": f"journal:{_stable_id(line)}",
        "timestamp": timestamp,
        "domain": "machine",
        "source": source,
        "level": _journal_level(message),
        "category": "journal",
        "message": message,
        "details": {"raw": line},
    }


def _split_journal_line(line: str) -> tuple[str, str]:
    parts = line.split(" ", 3)
    if len(parts) >= 4 and _looks_iso(parts[0]):
        return parts[0], parts[3].strip()
    return datetime.utcnow().isoformat(timespec="milliseconds") + "Z", line.strip()


def _journal_level(message: str) -> str:
    lowered = message.lower()
    if "error" in lowered or "failed" in lowered or "traceback" in lowered:
        return "error"
    if "warn" in lowered or "degraded" in lowered:
        return "warn"
    return "info"


def _looks_iso(value: str) -> bool:
    return len(value) >= 10 and value[4] == "-" and value[7] == "-"


def _stable_id(value: str) -> str:
    return hashlib.sha1(value.encode("utf-8", errors="replace")).hexdigest()[:16]


def _is_log_poll_access(line: str) -> bool:
    return '\"GET /api/v2/logs/recent?' in line or '\"GET /api/v2/logs/recent ' in line


def _next_since_id(entries: list[dict[str, Any]], fallback: str | None) -> str | None:
    numeric_ids = []
    for entry in entries:
        try:
            numeric_ids.append(int(str(entry.get("id"))))
        except (TypeError, ValueError):
            continue
    if numeric_ids:
        return str(max(numeric_ids))
    return fallback
