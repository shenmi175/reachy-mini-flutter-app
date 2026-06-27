from __future__ import annotations

import json
from typing import Any

from fastapi import WebSocket

from .app_runtime_config import runtime_config
from .services.live_collectors import LiveCollectorDependencies, LiveCollectors
from .services.live_topics import (
    LiveTopicState,
    collect_live_topic as collect_live_topic_from_service,
    live_initial_snapshot as live_initial_snapshot_from_service,
    live_subscribe_topics as live_subscribe_topics_from_service,
    live_topic_payload as live_topic_payload_from_service,
    live_topics_from_query,
    normalize_live_topic as normalize_live_topic_from_service,
    normalize_live_topics as normalize_live_topics_from_service,
    run_live_websocket,
)
from .services.webrtc_proxy import daemon_webrtc_url as daemon_webrtc_url_from_service
from .services.webrtc_proxy import run_daemon_webrtc_proxy


def live_error_message(value: Any) -> str:
    if isinstance(value, Exception):
        return str(value) or value.__class__.__name__
    if isinstance(value, dict):
        for key in ("error", "message", "detail"):
            detail = value.get(key)
            if isinstance(detail, str) and detail:
                return detail
        return json.dumps(value, ensure_ascii=False)[:240]
    return str(value)[:240]


def build_live_topic_states(runtime: Any) -> dict[str, LiveTopicState]:
    collectors = LiveCollectors(
        LiveCollectorDependencies(
            daemon_url=runtime_config(runtime, "DAEMON_URL"),
            timeout=runtime_config(runtime, "TIMEOUT"),
            live_robot_status_seconds=runtime_config(runtime, "LIVE_ROBOT_STATUS_SECONDS"),
            get_json=runtime.get_json,
            normalize_robot=lambda status, state: runtime.normalize_robot(status, state),
            look_status_payload=lambda client: runtime.look_status_payload(client),
            system_metrics=lambda: runtime.system_metrics(),
            camera_catalog=lambda client: runtime.camera_catalog(client),
            move_catalog=lambda client: runtime.move_catalog(client),
            top_processes=lambda: runtime.top_processes(),
            app_catalog=lambda client: runtime.app_catalog(client),
            bluetooth_status=runtime.bluetooth_audio.bluetooth_status,
            bluetooth_devices=runtime.bluetooth_audio.bluetooth_devices,
            audio_routes=runtime.bluetooth_audio.audio_routes,
            error_formatter=runtime.live_error_message,
        )
    )
    return collectors.build_registry(runtime_config(runtime, "LIVE_TOPIC_INTERVALS"))


class LiveRouteRuntimeMixin:
    async def ws_live(self, websocket: WebSocket) -> None:
        await run_live_websocket(
            websocket,
            states=self.LIVE_TOPIC_STATES,
            aliases=runtime_config(self, "LIVE_TOPIC_ALIASES"),
            version=self.__version__,
            snapshot_provider=self.snapshot,
            poll_seconds=runtime_config(self, "POLL_SECONDS"),
            idle_seconds=runtime_config(self, "LIVE_TOPIC_IDLE_SECONDS"),
            collect_timeout_seconds=runtime_config(self, "LIVE_TOPIC_COLLECT_TIMEOUT_SECONDS"),
            error_formatter=self.live_error_message,
        )

    async def ws_daemon_webrtc(self, websocket: WebSocket) -> None:
        await run_daemon_webrtc_proxy(websocket, self.daemon_webrtc_url())

    @staticmethod
    def live_error_message(value: Any) -> str:
        return live_error_message(value)

    def normalize_live_topic(self, topic: Any) -> str | None:
        return normalize_live_topic_from_service(topic, self.LIVE_TOPIC_STATES, runtime_config(self, "LIVE_TOPIC_ALIASES"))

    def normalize_live_topics(self, values: Any) -> list[str]:
        return normalize_live_topics_from_service(values, self.LIVE_TOPIC_STATES, runtime_config(self, "LIVE_TOPIC_ALIASES"))

    def live_subscribe_topics(self, message: Any) -> list[str] | None:
        return live_subscribe_topics_from_service(message, self.LIVE_TOPIC_STATES, runtime_config(self, "LIVE_TOPIC_ALIASES"))

    async def collect_live_topic(self, topic: str) -> tuple[Any | None, int, str | None]:
        return await collect_live_topic_from_service(
            topic,
            self.LIVE_TOPIC_STATES,
            runtime_config(self, "LIVE_TOPIC_COLLECT_TIMEOUT_SECONDS"),
            self.live_error_message,
        )

    def live_initial_snapshot(self, subscriptions: set[str]) -> dict[str, Any]:
        return live_initial_snapshot_from_service(self.__version__, subscriptions)

    def daemon_webrtc_url(self) -> str:
        return daemon_webrtc_url_from_service(runtime_config(self, "DAEMON_URL"), runtime_config(self, "DAEMON_WEBRTC_URL"))

    def live_topics(self, websocket: WebSocket) -> list[str]:
        return live_topics_from_query(websocket.query_params, self.LIVE_TOPIC_STATES, runtime_config(self, "LIVE_TOPIC_ALIASES"))

    def live_topic_payload(self, data: dict[str, Any], topic: str) -> Any | None:
        return live_topic_payload_from_service(data, topic, self.LIVE_TOPIC_STATES, runtime_config(self, "LIVE_TOPIC_ALIASES"))
