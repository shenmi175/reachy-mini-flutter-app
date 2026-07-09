from __future__ import annotations

from collections import deque
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any, Deque
from uuid import uuid4


@dataclass(frozen=True)
class LogEvent:
    id: str
    timestamp: str
    level: str
    module: str
    event: str
    message: str
    request_id: str | None = None
    error_code: str | None = None
    detail: Any | None = None

    def public_dict(self) -> dict[str, Any]:
        payload: dict[str, Any] = {
            "id": self.id,
            "timestamp": self.timestamp,
            "level": self.level,
            "module": self.module,
            "event": self.event,
            "message": self.message,
        }
        if self.request_id:
            payload["requestId"] = self.request_id
        if self.error_code:
            payload["errorCode"] = self.error_code
        if self.detail is not None:
            payload["detail"] = self.detail
        return payload


class InMemoryLogStore:
    def __init__(self, max_size: int = 200) -> None:
        self.max_size = max(1, int(max_size))
        self._events: Deque[LogEvent] = deque(maxlen=self.max_size)

    def configure(self, *, max_size: int) -> None:
        self.max_size = max(1, int(max_size))
        self._events = deque(self._events, maxlen=self.max_size)

    def append(
        self,
        *,
        level: str,
        module: str,
        event: str,
        message: str,
        request_id: str | None = None,
        error_code: str | None = None,
        detail: Any | None = None,
    ) -> LogEvent:
        log_event = LogEvent(
            id=uuid4().hex,
            timestamp=_utc_now(),
            level=level.upper(),
            module=module,
            event=event,
            message=message,
            request_id=request_id,
            error_code=error_code,
            detail=detail,
        )
        self._events.append(log_event)
        return log_event

    def recent(self, *, limit: int = 50, level: str | None = None) -> list[dict[str, Any]]:
        normalized_level = level.upper() if level else None
        matches = [
            event
            for event in reversed(self._events)
            if normalized_level is None or event.level == normalized_level
        ]
        return [event.public_dict() for event in matches[:limit]]


def _utc_now() -> str:
    return datetime.now(UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z")
