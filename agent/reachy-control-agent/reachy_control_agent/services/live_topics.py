from __future__ import annotations

import asyncio
import time
from collections.abc import Awaitable, Callable, Mapping
from dataclasses import dataclass, field
from typing import Any

from fastapi import WebSocket, WebSocketDisconnect

LiveCollector = Callable[[], Awaitable[Any]]
SnapshotProvider = Callable[[], Awaitable[dict[str, Any]]]
ErrorFormatter = Callable[[Any], str]


@dataclass
class LiveTopicState:
    name: str
    interval_seconds: float
    collector: LiveCollector
    payload: Any | None = None
    timestamp: int = 0
    last_error: str | None = None
    last_collected_at: float = 0.0
    lock: asyncio.Lock = field(default_factory=asyncio.Lock)


def build_live_topic_registry(collectors: Mapping[str, LiveCollector], intervals: Mapping[str, float]) -> dict[str, LiveTopicState]:
    return {
        topic: LiveTopicState(name=topic, interval_seconds=intervals[topic], collector=collector)
        for topic, collector in collectors.items()
        if topic in intervals
    }


def normalize_live_topic(topic: Any, states: Mapping[str, LiveTopicState], aliases: Mapping[str, str]) -> str | None:
    if not isinstance(topic, str):
        return None
    value = topic.strip()
    if not value:
        return None
    canonical = aliases.get(value, value)
    if canonical in states:
        return canonical
    return None


def normalize_live_topics(values: Any, states: Mapping[str, LiveTopicState], aliases: Mapping[str, str]) -> list[str]:
    if isinstance(values, str):
        raw_values: Any = values.split(",")
    elif isinstance(values, (list, tuple, set)):
        raw_values = values
    else:
        return []
    seen: set[str] = set()
    topics: list[str] = []
    for raw_topic in raw_values:
        topic = normalize_live_topic(raw_topic, states, aliases)
        if topic and topic not in seen:
            seen.add(topic)
            topics.append(topic)
    return topics


def live_subscribe_topics(message: Any, states: Mapping[str, LiveTopicState], aliases: Mapping[str, str]) -> list[str] | None:
    if not isinstance(message, dict) or "subscribe" not in message:
        return None
    return normalize_live_topics(message.get("subscribe"), states, aliases)


async def receive_live_subscriptions(
    websocket: WebSocket,
    subscriptions: set[str],
    subscription_changed: asyncio.Event,
    live_state: dict[str, bool],
    states: Mapping[str, LiveTopicState],
    aliases: Mapping[str, str],
) -> None:
    while True:
        try:
            message = await websocket.receive_json()
        except WebSocketDisconnect:
            raise
        except Exception:  # noqa: BLE001
            continue
        topics = live_subscribe_topics(message, states, aliases)
        if topics is None:
            continue
        subscriptions.clear()
        subscriptions.update(topics)
        live_state["legacy_full_snapshot"] = False
        subscription_changed.set()


async def collect_live_topic(
    topic: str,
    states: Mapping[str, LiveTopicState],
    collect_timeout_seconds: float,
    error_formatter: ErrorFormatter,
) -> tuple[Any | None, int, str | None]:
    state = states.get(topic)
    if not state:
        return None, int(time.time() * 1000), None
    now = time.monotonic()
    async with state.lock:
        now = time.monotonic()
        if state.timestamp and now - state.last_collected_at < state.interval_seconds:
            return state.payload, state.timestamp, state.last_error
        timestamp = int(time.time() * 1000)
        try:
            state.payload = await asyncio.wait_for(state.collector(), timeout=collect_timeout_seconds)
            state.last_error = None
        except TimeoutError:
            state.last_error = f"{topic} collector timed out"
        except Exception as exc:  # noqa: BLE001
            state.last_error = error_formatter(exc)
        state.timestamp = timestamp
        state.last_collected_at = now
        return state.payload, state.timestamp, state.last_error


def live_initial_snapshot(version: str, subscriptions: set[str]) -> dict[str, Any]:
    return {
        "timestamp": int(time.time() * 1000),
        "agent": {"ok": True, "version": version, "liveTopics": sorted(subscriptions)},
    }


def live_topics_from_query(query_params: Any, states: Mapping[str, LiveTopicState], aliases: Mapping[str, str]) -> list[str]:
    raw = query_params.get("topics", "")
    return normalize_live_topics(raw, states, aliases)


def live_topic_payload(data: dict[str, Any], topic: str, states: Mapping[str, LiveTopicState], aliases: Mapping[str, str]) -> Any | None:
    canonical = normalize_live_topic(topic, states, aliases) or topic
    if canonical == "vision-metadata":
        return data.get("diagnostics", {}).get("vision")
    return data.get(canonical)


async def run_live_websocket(
    websocket: WebSocket,
    *,
    states: Mapping[str, LiveTopicState],
    aliases: Mapping[str, str],
    version: str,
    snapshot_provider: SnapshotProvider,
    poll_seconds: float,
    idle_seconds: float,
    collect_timeout_seconds: float,
    error_formatter: ErrorFormatter,
) -> None:
    await websocket.accept()
    subscriptions = set(live_topics_from_query(websocket.query_params, states, aliases))
    live_state = {"legacy_full_snapshot": "topics" not in websocket.query_params}
    subscription_changed = asyncio.Event()
    receive_task = asyncio.create_task(
        receive_live_subscriptions(websocket, subscriptions, subscription_changed, live_state, states, aliases)
    )
    last_sent: dict[str, int] = {}
    try:
        initial = await snapshot_provider() if live_state["legacy_full_snapshot"] else live_initial_snapshot(version, subscriptions)
        await websocket.send_json({"type": "snapshot", "timestamp": initial["timestamp"], "payload": initial})
        while True:
            if receive_task.done():
                receive_task.result()
            if live_state["legacy_full_snapshot"]:
                data = await snapshot_provider()
                await websocket.send_json({"type": "snapshot", "timestamp": data["timestamp"], "payload": data})
                await asyncio.sleep(poll_seconds)
                continue
            changed = subscription_changed.is_set()
            for topic in [candidate for candidate in states if candidate in subscriptions]:
                payload, timestamp, error = await collect_live_topic(topic, states, collect_timeout_seconds, error_formatter)
                if not changed and last_sent.get(topic) == timestamp:
                    continue
                if error:
                    await websocket.send_json({"type": "error", "topic": topic, "timestamp": timestamp, "payload": {"error": error}})
                    last_sent[topic] = timestamp
                    continue
                if payload is not None:
                    await websocket.send_json({"type": "update", "topic": topic, "timestamp": timestamp, "payload": payload})
                    last_sent[topic] = timestamp
            subscription_changed.clear()
            await asyncio.sleep(idle_seconds)
    except WebSocketDisconnect:
        return
    finally:
        receive_task.cancel()
