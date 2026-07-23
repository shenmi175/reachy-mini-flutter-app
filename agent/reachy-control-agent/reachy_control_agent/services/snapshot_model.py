from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Any

import httpx

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]
ClientCollector = Callable[[httpx.AsyncClient], Awaitable[Any]]
AsyncCollector = Callable[[], Awaitable[Any]]
DiagnosticBuilder = Callable[[bool, Any], dict[str, Any]]
RobotNormalizer = Callable[[Any, Any], dict[str, Any]]


@dataclass(frozen=True)
class CollectorResult:
    name: str
    ok: bool
    payload: Any = None
    error: str | None = None
    latency_ms: int = 0
    optional: bool = True

    def diagnostic(self) -> dict[str, Any]:
        payload: dict[str, Any] = {
            "ok": self.ok,
            "source": self.name,
            "latencyMs": self.latency_ms,
            "optional": self.optional,
        }
        if self.error:
            payload["error"] = self.error
        if not self.ok and self.payload is not None:
            payload["payload"] = self.payload
        return payload


@dataclass(frozen=True)
class SnapshotDependencies:
    daemon_url: str
    health: AsyncCollector
    get_json: JsonGetter
    move_catalog: ClientCollector
    look_status_payload: ClientCollector
    app_catalog: ClientCollector
    bluetooth_status: AsyncCollector
    bluetooth_devices: AsyncCollector
    audio_routes: AsyncCollector
    normalize_robot: RobotNormalizer
    diagnostic_payload: DiagnosticBuilder


@dataclass(frozen=True)
class SnapshotTasks:
    health: asyncio.Task[Any]
    daemon_status: asyncio.Task[tuple[bool, Any]]
    daemon_state: asyncio.Task[tuple[bool, Any]]
    media: asyncio.Task[tuple[bool, Any]]
    moves: asyncio.Task[Any]
    look: asyncio.Task[Any]
    apps: asyncio.Task[Any]
    bluetooth: asyncio.Task[Any]
    bluetooth_devices: asyncio.Task[Any]
    audio_routes: asyncio.Task[Any]
    audio_mixer: asyncio.Task[tuple[bool, Any]]
    daemon_motors: asyncio.Task[tuple[bool, Any]]
    daemon_app_lock: asyncio.Task[tuple[bool, Any]]
    daemon_output_volume: asyncio.Task[tuple[bool, Any]]
    daemon_microphone_volume: asyncio.Task[tuple[bool, Any]]


@dataclass(frozen=True)
class SnapshotCollectedData:
    agent: Any
    daemon_ok: bool
    daemon_status_payload: Any
    daemon_state: Any
    media: Any
    moves: Any
    look: Any
    apps: Any
    bluetooth: Any
    bluetooth_devices_payload: Any
    audio: Any
    audio_mixer: Any
    daemon_motors_ok: bool
    daemon_motors: Any
    daemon_app_lock_ok: bool
    daemon_app_lock: Any
    daemon_output_volume_ok: bool
    daemon_output_volume: Any
    daemon_microphone_volume_ok: bool
    daemon_microphone_volume: Any
    collector_diagnostics: dict[str, dict[str, Any]]
