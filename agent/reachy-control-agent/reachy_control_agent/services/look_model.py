from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from typing import Any

import httpx

JsonGetter = Callable[[httpx.AsyncClient, str], Awaitable[tuple[bool, Any]]]
JsonPoster = Callable[[httpx.AsyncClient, str, Any | None], Awaitable[tuple[bool, Any]]]
RuntimeModeProvider = Callable[[], Awaitable[str]]
ErrorFormatter = Callable[[Any], str]


DEFAULT_LOOK_TARGET_LIMITS = {
    "yaw": (-0.7, 0.7),
    "pitch": (-0.5, 0.5),
    "roll": (-0.55, 0.55),
    "bodyYaw": (-0.6, 0.6),
    "antenna": (-0.9, 0.9),
}
DEFAULT_LOOK_STATE_QUERY = (
    "/api/state/full?with_control_mode=true&with_head_pose=true&with_target_head_pose=true"
    "&with_body_yaw=true&with_target_body_yaw=true&with_antenna_positions=true&with_target_antenna_positions=true"
)
DEFAULT_LOOK_MODE_IDS = ("sway", "nod", "circle", "breathe", "figure8", "lookAround")


@dataclass(frozen=True)
class LookSettings:
    target_limits: dict[str, tuple[float, float]] = field(default_factory=lambda: dict(DEFAULT_LOOK_TARGET_LIMITS))
    mode_hz: float = 12.0
    state_query: str = DEFAULT_LOOK_STATE_QUERY
    mode_ids: tuple[str, ...] = DEFAULT_LOOK_MODE_IDS
    timeout: Any = field(default_factory=lambda: httpx.Timeout(3.0, connect=1.0))


@dataclass
class LookRuntime:
    target: dict[str, float] = field(default_factory=lambda: {"yaw": 0.0, "pitch": 0.0, "roll": 0.0, "bodyYaw": 0.0, "antenna": 0.0})
    active_mode: str | None = None
    mode_started_at: float | None = None
    mode_token: str | None = None
    mode_speed: float = 1.0
    mode_amplitude: float = 1.0
    task: asyncio.Task[Any] | None = None
    sent_count: int = 0
    last_sent_at: float | None = None
    last_source: str | None = None
    last_error: dict[str, Any] | None = None


DEFAULT_LOOK_SETTINGS = LookSettings()


def look_settings_or_default(settings: LookSettings | None = None) -> LookSettings:
    return settings or DEFAULT_LOOK_SETTINGS
