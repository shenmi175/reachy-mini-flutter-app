from __future__ import annotations

import time
from collections.abc import Awaitable, Callable, Mapping
from dataclasses import dataclass, field
from typing import Any

import httpx

from ..clients.daemon import daemon_status, full_state, media_status
from .live_topics import LiveCollector, LiveTopicState, build_live_topic_registry

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]
ClientCollector = Callable[[httpx.AsyncClient], Awaitable[Any]]
AsyncCollector = Callable[[], Awaitable[Any]]
RobotNormalizer = Callable[[Any, Any], dict[str, Any]]
SystemMetricsCollector = Callable[[], dict[str, Any]]
ProcessCollector = Callable[[], list[dict[str, Any]]]
ErrorFormatter = Callable[[Any], str]


@dataclass(frozen=True)
class LiveCollectorDependencies:
    daemon_url: str
    timeout: httpx.Timeout
    live_robot_status_seconds: float
    get_json: JsonGetter
    normalize_robot: RobotNormalizer
    look_status_payload: ClientCollector
    system_metrics: SystemMetricsCollector
    camera_catalog: ClientCollector
    move_catalog: ClientCollector
    top_processes: ProcessCollector
    app_catalog: ClientCollector
    bluetooth_status: AsyncCollector
    bluetooth_devices: AsyncCollector
    audio_routes: AsyncCollector
    error_formatter: ErrorFormatter


@dataclass
class LiveCollectors:
    deps: LiveCollectorDependencies
    robot_status_cache: dict[str, Any] = field(default_factory=lambda: {"monotonic": 0.0, "ok": False, "payload": {}})

    def build_registry(self, intervals: Mapping[str, float]) -> dict[str, LiveTopicState]:
        collectors: dict[str, LiveCollector] = {
            "robot": self.collect_robot,
            "look": self.collect_look,
            "system": self.collect_system,
            "media": self.collect_media,
            "camera": self.collect_camera,
            "moves": self.collect_moves,
            "processes": self.collect_processes,
            "apps": self.collect_apps,
            "bluetooth": self.collect_bluetooth,
            "audio": self.collect_audio,
            "events": self.collect_events,
            "vision-metadata": self.collect_vision_metadata,
        }
        return build_live_topic_registry(collectors, intervals)

    async def collect_robot(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=self.deps.timeout) as client:
            state_ok, state = await full_state(client, self.deps.daemon_url, self.deps.get_json)
            now = time.monotonic()
            status_ok = bool(self.robot_status_cache.get("ok"))
            status = self.robot_status_cache.get("payload") or {}
            if now - float(self.robot_status_cache.get("monotonic") or 0.0) >= self.deps.live_robot_status_seconds or not status_ok:
                status_ok, status = await daemon_status(client, self.deps.daemon_url, self.deps.get_json)
                self.robot_status_cache = {"monotonic": now, "ok": status_ok, "payload": status if status_ok else {}}
            if not state_ok and not status_ok:
                raise RuntimeError(self.deps.error_formatter(state))
            return self.deps.normalize_robot(status if status_ok else {}, state if state_ok else {})

    async def collect_look(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=self.deps.timeout) as client:
            return await self.deps.look_status_payload(client)

    async def collect_system(self) -> dict[str, Any]:
        return self.deps.system_metrics()

    async def collect_media(self) -> Any:
        async with httpx.AsyncClient(timeout=self.deps.timeout) as client:
            ok, payload = await media_status(client, self.deps.daemon_url, self.deps.get_json)
        return self.require_payload(ok, payload, "media")

    async def collect_camera(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=self.deps.timeout) as client:
            return await self.deps.camera_catalog(client)

    async def collect_moves(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=self.deps.timeout) as client:
            return await self.deps.move_catalog(client)

    async def collect_processes(self) -> dict[str, Any]:
        return {"processes": self.deps.top_processes()}

    async def collect_apps(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=self.deps.timeout) as client:
            return await self.deps.app_catalog(client)

    async def collect_bluetooth(self) -> dict[str, Any]:
        status = await self.deps.bluetooth_status()
        devices = await self.deps.bluetooth_devices()
        if isinstance(status, dict) and isinstance(devices, dict):
            status["devices"] = devices.get("devices", [])
        return status

    async def collect_audio(self) -> dict[str, Any]:
        return await self.deps.audio_routes()

    async def collect_events(self) -> list[Any]:
        return []

    async def collect_vision_metadata(self) -> dict[str, Any]:
        return {}

    def require_payload(self, ok: bool, payload: Any, label: str) -> Any:
        if ok:
            return payload
        raise RuntimeError(self.deps.error_formatter(payload) or f"{label} unavailable")
