from __future__ import annotations

from typing import Any

from .app_route_runtime_live import build_live_topic_states
from .app_runtime import ControlAgentRuntimeState


class RuntimeStateRouteRuntimeMixin:
    """Route-runtime accessors for shared mutable backend state."""

    @property
    def APP_RUNTIME_STATE(self) -> ControlAgentRuntimeState:
        return object.__getattribute__(self, "_state")

    @property
    def MOVE_CATALOG_CACHE(self) -> dict[str, Any] | None:
        return self.APP_RUNTIME_STATE.move_catalog_cache

    @MOVE_CATALOG_CACHE.setter
    def MOVE_CATALOG_CACHE(self, value: dict[str, Any] | None) -> None:
        self.APP_RUNTIME_STATE.move_catalog_cache = value

    @property
    def APP_CATALOG_CACHE(self) -> dict[str, Any]:
        return self.APP_RUNTIME_STATE.app_catalog_cache

    @APP_CATALOG_CACHE.setter
    def APP_CATALOG_CACHE(self, value: dict[str, Any]) -> None:
        self.APP_RUNTIME_STATE.app_catalog_cache = value

    @property
    def bluetooth_audio(self) -> Any:
        return self.APP_RUNTIME_STATE.bluetooth_audio

    @bluetooth_audio.setter
    def bluetooth_audio(self, value: Any) -> None:
        self.APP_RUNTIME_STATE.bluetooth_audio = value

    @property
    def nas(self) -> Any:
        return self.APP_RUNTIME_STATE.nas

    @nas.setter
    def nas(self, value: Any) -> None:
        self.APP_RUNTIME_STATE.nas = value

    @property
    def operation_manager(self) -> Any:
        return self.APP_RUNTIME_STATE.operation_manager

    @operation_manager.setter
    def operation_manager(self, value: Any) -> None:
        self.APP_RUNTIME_STATE.operation_manager = value

    @property
    def resource_locks(self) -> Any:
        return self.APP_RUNTIME_STATE.resource_locks

    @resource_locks.setter
    def resource_locks(self, value: Any) -> None:
        self.APP_RUNTIME_STATE.resource_locks = value

    @property
    def SYSTEM_METRICS_RUNTIME(self) -> Any:
        return self.APP_RUNTIME_STATE.system_metrics_runtime

    @SYSTEM_METRICS_RUNTIME.setter
    def SYSTEM_METRICS_RUNTIME(self, value: Any) -> None:
        self.APP_RUNTIME_STATE.system_metrics_runtime = value

    @property
    def LOOK_RUNTIME(self) -> Any:
        return self.APP_RUNTIME_STATE.look_runtime

    @LOOK_RUNTIME.setter
    def LOOK_RUNTIME(self, value: Any) -> None:
        self.APP_RUNTIME_STATE.look_runtime = value

    @property
    def LOOK_SETTINGS(self) -> Any:
        return self.APP_RUNTIME_STATE.look_settings

    @LOOK_SETTINGS.setter
    def LOOK_SETTINGS(self, value: Any) -> None:
        self.APP_RUNTIME_STATE.look_settings = value

    @property
    def MOTOR_SELF_TEST_RUNTIME(self) -> Any:
        return self.APP_RUNTIME_STATE.motor_self_test_runtime

    @MOTOR_SELF_TEST_RUNTIME.setter
    def MOTOR_SELF_TEST_RUNTIME(self, value: Any) -> None:
        self.APP_RUNTIME_STATE.motor_self_test_runtime = value

    @property
    def LIVE_TOPIC_STATES(self) -> dict[str, Any]:
        state = self.APP_RUNTIME_STATE
        if state.live_topic_states is None:
            state.live_topic_states = build_live_topic_states(self)
        return state.live_topic_states

    @LIVE_TOPIC_STATES.setter
    def LIVE_TOPIC_STATES(self, value: dict[str, Any] | None) -> None:
        self.APP_RUNTIME_STATE.live_topic_states = value
