from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

import httpx

from . import config
from .bluetooth_audio import BluetoothAudioService
from .services.app_catalog import initial_app_catalog_cache
from .services.concurrency import OperationManager, ResourceLockRegistry
from .services.look_model import LookRuntime, LookSettings
from .services.motor_self_test import MotorSelfTestRuntime
from .services.nas import NasService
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
    nas: NasService = field(default_factory=NasService)
    operation_manager: OperationManager = field(default_factory=OperationManager)
    resource_locks: ResourceLockRegistry = field(default_factory=ResourceLockRegistry)
    system_metrics_runtime: SystemMetricsRuntime = field(default_factory=SystemMetricsRuntime)
    look_runtime: LookRuntime = field(default_factory=LookRuntime)
    look_settings: LookSettings = field(default_factory=build_look_settings)
    motor_self_test_runtime: MotorSelfTestRuntime = field(default_factory=MotorSelfTestRuntime)
    live_topic_states: dict[str, Any] | None = None
    netdata_http_client: httpx.AsyncClient | None = None


def create_runtime_state() -> ControlAgentRuntimeState:
    return ControlAgentRuntimeState()
