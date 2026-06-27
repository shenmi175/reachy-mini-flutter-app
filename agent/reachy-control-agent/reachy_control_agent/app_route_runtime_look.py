from __future__ import annotations

from typing import Any

import httpx

from .app_runtime import build_look_settings as build_default_look_settings
from .app_runtime_config import runtime_config
from .services.look_model import LookRuntime, LookSettings
from .services.look_runtime import (
    look_mode_loop as look_mode_loop_from_service,
    look_status_payload as look_status_payload_from_service,
    record_look_success as record_look_success_from_service,
    require_look_ready as require_look_ready_from_service,
    send_look_target as send_look_target_from_service,
    start_look_mode as start_look_mode_from_service,
    stop_look_mode as stop_look_mode_from_service,
)
from .services.look_static import (
    clamp_look_target as clamp_look_target_from_service,
    look_daemon_payload as look_daemon_payload_from_service,
    look_error as look_error_from_service,
    look_mode_target as look_mode_target_from_service,
    look_modes_catalog as look_modes_catalog_from_service,
    look_pose_from_state as look_pose_from_state_from_service,
    look_target_from_mapping as look_target_from_mapping_from_service,
    neutral_look_target as neutral_look_target_from_service,
    normalize_look_state as normalize_look_state_from_service,
    now_ms as now_ms_from_service,
    read_antenna_scalar as read_antenna_scalar_from_service,
    read_body_yaw as read_body_yaw_from_service,
)


def look_settings(runtime: Any) -> LookSettings:
    existing = getattr(runtime, "LOOK_SETTINGS", None)
    if existing is not None:
        return existing
    return LookSettings(
        target_limits=runtime_config(runtime, "LOOK_TARGET_LIMITS"),
        mode_hz=runtime_config(runtime, "LOOK_MODE_HZ"),
        state_query=runtime_config(runtime, "LOOK_STATE_QUERY"),
        mode_ids=tuple(runtime_config(runtime, "LOOK_MODE_IDS")),
        timeout=runtime_config(runtime, "TIMEOUT"),
    )


def look_target_from_request_payload(request: Any, settings: LookSettings | None = None) -> dict[str, float]:
    if hasattr(request, "model_dump"):
        data = request.model_dump()
    elif hasattr(request, "dict"):
        data = request.dict()
    else:
        data = dict(request)
    return look_target_from_mapping_from_service(data, settings)


class LookRouteRuntimeMixin:
    async def look_status_payload(self, client: httpx.AsyncClient | None = None) -> dict[str, Any]:
        if client is None:
            async with httpx.AsyncClient(timeout=getattr(self, "TIMEOUT")) as owned_client:
                return await look_status_payload_from_service(
                    self.LOOK_RUNTIME,
                    runtime_config(self, "DAEMON_URL"),
                    self.get_json,
                    self.live_error_message,
                    owned_client,
                    look_settings(self),
                )
        return await look_status_payload_from_service(
            self.LOOK_RUNTIME,
            runtime_config(self, "DAEMON_URL"),
            self.get_json,
            self.live_error_message,
            client,
            look_settings(self),
        )

    def look_target_from_request(self, request: Any) -> Any:
        return look_target_from_request_payload(request, look_settings(self))

    async def require_look_ready(self, client: httpx.AsyncClient) -> dict[str, Any]:
        return await require_look_ready_from_service(
            client,
            runtime_config(self, "DAEMON_URL"),
            self.runtime_mode,
            self.get_json,
            self.live_error_message,
            look_settings(self),
        )

    def record_look_success(self, target: Any, source: str) -> None:
        record_look_success_from_service(self.LOOK_RUNTIME, target, source)

    async def send_look_target(self, client: httpx.AsyncClient, target: Any, source: str) -> dict[str, Any]:
        return await send_look_target_from_service(
            client,
            self.LOOK_RUNTIME,
            runtime_config(self, "DAEMON_URL"),
            target,
            source,
            self.get_json,
            self.post_json,
            self.runtime_mode,
            self.live_error_message,
            True,
            look_settings(self),
        )

    async def stop_look_mode(self, reason: str = "manual") -> dict[str, Any]:
        return await stop_look_mode_from_service(self.LOOK_RUNTIME, reason)

    async def start_look_mode(self, mode_id: str, amplitude: float, speed: float) -> dict[str, Any]:
        return await start_look_mode_from_service(
            self.LOOK_RUNTIME,
            runtime_config(self, "DAEMON_URL"),
            mode_id,
            amplitude,
            speed,
            self.get_json,
            self.post_json,
            self.runtime_mode,
            self.live_error_message,
            look_settings(self),
        )

    async def look_mode_loop(self, mode_id: str, token: str, amplitude: float, speed: float) -> None:
        await look_mode_loop_from_service(
            self.LOOK_RUNTIME,
            runtime_config(self, "DAEMON_URL"),
            mode_id,
            token,
            amplitude,
            speed,
            self.get_json,
            self.post_json,
            self.runtime_mode,
            self.live_error_message,
            look_settings(self),
        )

    async def look_target_command(self, params: dict[str, Any]) -> dict[str, Any]:
        await self.stop_look_mode("manual_target")
        settings = look_settings(self)
        target = look_target_from_mapping_from_service(params, settings)
        async with httpx.AsyncClient(timeout=settings.timeout) as client:
            return await send_look_target_from_service(
                client,
                self.LOOK_RUNTIME,
                runtime_config(self, "DAEMON_URL"),
                target,
                "manual",
                self.get_json,
                self.post_json,
                self.runtime_mode,
                self.live_error_message,
                True,
                settings,
            )

    async def look_neutral_command(self) -> dict[str, Any]:
        await self.stop_look_mode("neutral")
        settings = look_settings(self)
        async with httpx.AsyncClient(timeout=settings.timeout) as client:
            return await send_look_target_from_service(
                client,
                self.LOOK_RUNTIME,
                runtime_config(self, "DAEMON_URL"),
                neutral_look_target_from_service(),
                "neutral",
                self.get_json,
                self.post_json,
                self.runtime_mode,
                self.live_error_message,
                True,
                settings,
            )

    def look_modes_payload(self) -> dict[str, Any]:
        return {
            "modes": look_modes_catalog_from_service(),
            "activeMode": self.LOOK_RUNTIME.active_mode,
            "limits": look_settings(self).target_limits,
            "timestamp": now_ms_from_service(),
        }

    @staticmethod
    def look_modes_catalog() -> list[dict[str, Any]]:
        return look_modes_catalog_from_service()

    @staticmethod
    def build_look_settings() -> Any:
        return build_default_look_settings()

    @staticmethod
    def build_look_runtime() -> Any:
        return LookRuntime()

    @staticmethod
    def LookRuntime(*args: Any, **kwargs: Any) -> Any:  # noqa: N802
        return LookRuntime(*args, **kwargs)

    @staticmethod
    def LookSettings(*args: Any, **kwargs: Any) -> Any:  # noqa: N802
        return LookSettings(*args, **kwargs)

    @staticmethod
    def clamp_float(value: Any, fallback: float, minimum: float, maximum: float) -> float:
        try:
            numeric = float(value)
        except (TypeError, ValueError):
            numeric = fallback
        if numeric != numeric:  # NaN
            numeric = fallback
        return max(minimum, min(maximum, numeric))

    def clamp_look_target(self, target: dict[str, Any]) -> dict[str, float]:
        return clamp_look_target_from_service(target, look_settings(self))

    def neutral_look_target(self) -> dict[str, float]:
        return neutral_look_target_from_service()

    def look_mode_target(self, mode_id: str, elapsed: float, amplitude: float, speed: float) -> dict[str, float]:
        return look_mode_target_from_service(mode_id, elapsed, amplitude, speed, look_settings(self))

    @staticmethod
    def now_ms() -> int:
        return now_ms_from_service()

    @staticmethod
    def normalize_look_state(state: Any) -> dict[str, Any]:
        return normalize_look_state_from_service(state)

    @staticmethod
    def look_pose_from_state(state: Any) -> dict[str, float]:
        return look_pose_from_state_from_service(state)

    @staticmethod
    def read_body_yaw(state: Any) -> float | None:
        return read_body_yaw_from_service(state)

    @staticmethod
    def read_antenna_scalar(state: Any) -> float | None:
        return read_antenna_scalar_from_service(state)

    @staticmethod
    def look_target_from_mapping(data: Any) -> dict[str, float]:
        return look_target_from_mapping_from_service(data)

    @staticmethod
    def look_daemon_payload(target: Any) -> dict[str, Any]:
        return look_daemon_payload_from_service(target)

    @staticmethod
    def look_error(payload: Any) -> dict[str, Any]:
        return look_error_from_service("look_error", str(payload), payload)
