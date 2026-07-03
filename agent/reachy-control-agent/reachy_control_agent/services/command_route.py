from __future__ import annotations

from collections.abc import Awaitable, Callable
import logging
import time
from typing import Any, Protocol
from uuid import uuid4

import httpx

from ..schemas.commands import CommandRequestV2, command_error_detail, command_result_payload
from ..schemas.envelope import envelope_error, envelope_ok

CommandRunner = Callable[[httpx.AsyncClient, str, dict[str, Any]], Awaitable[tuple[bool, Any]]]
CommandRunnerProvider = Callable[[], CommandRunner]


class AsyncClientContext(Protocol):
    async def __aenter__(self) -> httpx.AsyncClient: ...

    async def __aexit__(self, exc_type: object, exc: object, tb: object) -> object: ...


CommandClientFactory = Callable[[], AsyncClientContext]
logger = logging.getLogger(__name__)


class CommandLogBuffer:
    def __init__(self, max_entries: int = 200) -> None:
        self.max_entries = max_entries
        self._entries: list[dict[str, Any]] = []
        self._next_id = 1

    def add(
        self,
        *,
        timestamp_ms: int,
        level: str,
        message: str,
        request_id: str,
        command_id: str,
        latency_ms: int | None = None,
        details: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        entry = {
            "id": str(self._next_id),
            "timestamp": timestamp_ms,
            "domain": "machine",
            "source": "control-agent",
            "level": level,
            "category": "command",
            "message": message,
            "requestId": request_id,
            "commandId": command_id,
            "latencyMs": latency_ms,
            "details": details or {},
        }
        self._next_id += 1
        self._entries.append(entry)
        if len(self._entries) > self.max_entries:
            del self._entries[0 : len(self._entries) - self.max_entries]
        return entry

    def recent(self, *, limit: int = 100, since_id: str | None = None) -> list[dict[str, Any]]:
        min_id = _int_or_none(since_id)
        entries = [
            entry
            for entry in self._entries
            if min_id is None or (_int_or_none(entry.get("id")) or 0) > min_id
        ]
        return entries[-limit:]


COMMAND_LOG_BUFFER = CommandLogBuffer()


def default_command_client_factory() -> AsyncClientContext:
    return httpx.AsyncClient(timeout=httpx.Timeout(15.0, connect=2.0))


class CommandRouteService:
    def __init__(
        self,
        command_runner_provider: CommandRunnerProvider,
        client_factory: CommandClientFactory = default_command_client_factory,
    ) -> None:
        self._command_runner_provider = command_runner_provider
        self._client_factory = client_factory

    async def execute(self, request: CommandRequestV2) -> dict[str, Any]:
        request_id = uuid4().hex
        started_at = time.monotonic()
        started_ms = int(time.time() * 1000)
        logger.info(
            "Command received: request_id=%s id=%s params=%s",
            request_id,
            request.id,
            _safe_params(request.params),
        )
        async with self._client_factory() as client:
            ok, data = await self._command_runner_provider()(client, request.id, request.params)
        elapsed_ms = int((time.monotonic() - started_at) * 1000)
        if not ok:
            summary = _result_summary(data)
            logger.warning(
                "Command failed: request_id=%s id=%s latency_ms=%s detail=%s",
                request_id,
                request.id,
                elapsed_ms,
                summary,
            )
            COMMAND_LOG_BUFFER.add(
                timestamp_ms=started_ms,
                level="error",
                message=f"Command failed: {request.id}",
                request_id=request_id,
                command_id=request.id,
                latency_ms=elapsed_ms,
                details={
                    "params": _safe_params(request.params),
                    "result": summary,
                },
            )
            return envelope_error(
                "command_failed",
                "Command failed",
                "commands",
                detail=command_error_detail(request.id, data, request_id=request_id),
            )
        summary = _result_summary(data)
        logger.info(
            "Command completed: request_id=%s id=%s latency_ms=%s result=%s",
            request_id,
            request.id,
            elapsed_ms,
            summary,
        )
        COMMAND_LOG_BUFFER.add(
            timestamp_ms=started_ms,
            level="info",
            message=f"Command completed: {request.id}",
            request_id=request_id,
            command_id=request.id,
            latency_ms=elapsed_ms,
            details={
                "params": _safe_params(request.params),
                "result": summary,
            },
        )
        return envelope_ok(
            command_result_payload(
                request.id,
                data,
                message=_result_message(data),
                request_id=request_id,
            ),
            "commands",
        )


def _safe_params(params: dict[str, Any]) -> dict[str, Any]:
    return {
        key: ("***" if "token" in key.lower() or "password" in key.lower() else value)
        for key, value in params.items()
    }


def _result_summary(data: Any) -> dict[str, Any] | str:
    if not isinstance(data, dict):
        return str(data)[:240]
    audio_mixer = data.get("audioMixer") if isinstance(data.get("audioMixer"), dict) else None
    return {
        "ok": data.get("ok"),
        "message": data.get("message") or data.get("error"),
        "error": data.get("error"),
        "audioMixer": _mixer_summary(audio_mixer),
        "daemon": _daemon_summary(data),
        "statusCode": data.get("statusCode"),
    }


def _result_message(data: Any) -> str:
    if isinstance(data, dict):
        message = data.get("message") or data.get("status")
        if isinstance(message, str) and message.strip():
            return message.strip()
    return "ok"


def _daemon_summary(data: dict[str, Any]) -> dict[str, Any] | None:
    daemon_payload = data.get("daemon") or data.get("daemonPayload") or data.get("payload")
    if not isinstance(daemon_payload, dict):
        return None
    return {
        "ok": daemon_payload.get("ok"),
        "state": daemon_payload.get("state"),
        "media_released": daemon_payload.get("media_released"),
        "message": daemon_payload.get("message") or daemon_payload.get("error"),
    }


def _mixer_summary(audio_mixer: dict[str, Any] | None) -> dict[str, Any] | None:
    if audio_mixer is None:
        return None
    return {
        "running": audio_mixer.get("running"),
        "activeSources": audio_mixer.get("activeSources"),
        "latencyMs": audio_mixer.get("latencyMs"),
        "queueLevel": audio_mixer.get("queueLevel"),
        "droppedBuffers": audio_mixer.get("droppedBuffers"),
        "overloaded": audio_mixer.get("overloaded"),
        "ptt": audio_mixer.get("ptt"),
        "sourceIds": audio_mixer.get("sourceIds"),
        "lastError": audio_mixer.get("lastError"),
    }


def recent_command_log_entries(*, limit: int = 100, since_id: str | None = None) -> list[dict[str, Any]]:
    return COMMAND_LOG_BUFFER.recent(limit=limit, since_id=since_id)


def _int_or_none(value: Any) -> int | None:
    try:
        return int(str(value))
    except (TypeError, ValueError):
        return None
