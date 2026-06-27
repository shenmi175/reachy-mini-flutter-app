from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from . import config
from .bluetooth_audio import BluetoothAudioService
from .services.app_catalog import initial_app_catalog_cache
from .services.look_model import LookRuntime, LookSettings
from .services.media_library import MediaLibraryService
from .services.system_metrics_model import SystemMetricsRuntime


def build_look_settings() -> LookSettings:
    return LookSettings(
        target_limits=dict(config.LOOK_TARGET_LIMITS),
        mode_hz=config.LOOK_MODE_HZ,
        state_query=config.LOOK_STATE_QUERY,
        mode_ids=tuple(config.LOOK_MODE_IDS),
        timeout=config.TIMEOUT,
    )


@dataclass
class ControlAgentRuntimeState:
    move_catalog_cache: dict[str, Any] | None = None
    app_catalog_cache: dict[str, Any] = field(default_factory=initial_app_catalog_cache)
    bluetooth_audio: BluetoothAudioService = field(default_factory=BluetoothAudioService)
    media_library: MediaLibraryService = field(default_factory=MediaLibraryService)
    system_metrics_runtime: SystemMetricsRuntime = field(default_factory=SystemMetricsRuntime)
    look_runtime: LookRuntime = field(default_factory=LookRuntime)
    look_settings: LookSettings = field(default_factory=build_look_settings)
    live_topic_states: dict[str, Any] | None = None


def create_runtime_state() -> ControlAgentRuntimeState:
    return ControlAgentRuntimeState()
