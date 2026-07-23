from __future__ import annotations

import asyncio
import json
import time
from datetime import UTC, datetime
from typing import Any, Callable

from .config import EdgeBackendConfig
from .media_services import (
    EdgeBridgeRecorder,
    ExternalProcessBridge,
    MediaServiceError,
    media_root_status,
    probe_livekit_room,
)
from .robot_services import (
    BluetoothOrchestrator,
    DaemonMediaCoordinator,
    RobotConnectionManager,
    probe_agent_snapshot,
    probe_robot_audio_status,
    probe_robot_connections,
)
from .runtime_state import MediaRuntimePolicyStore


class StatusAggregator:
    def __init__(
        self,
        *,
        config_provider: Callable[[], EdgeBackendConfig],
        media_bridge: ExternalProcessBridge,
        recorder: EdgeBridgeRecorder,
        bluetooth: BluetoothOrchestrator,
        daemon_media: DaemonMediaCoordinator,
        connection_manager: RobotConnectionManager,
        runtime: MediaRuntimePolicyStore,
        service_started_at: float,
        service_name: str,
        service_version: str,
        network_provider: Callable[[], dict[str, Any]] | None = None,
    ) -> None:
        self._config_provider = config_provider
        self._media_bridge = media_bridge
        self._recorder = recorder
        self._bluetooth = bluetooth
        self._daemon_media = daemon_media
        self._connection_manager = connection_manager
        self._runtime = runtime
        self._service_started_at = service_started_at
        self._service_name = service_name
        self._service_version = service_version
        self._network_provider = network_provider or (lambda: {})
        self._revision = 0
        self._fingerprint = ""
        self._last_snapshot: dict[str, Any] | None = None
        self._last_refresh_monotonic = 0.0
        self._last_audio_refresh_monotonic = 0.0
        self._last_audio_status: dict[str, Any] | None = None
        self._component_cache: dict[str, tuple[float, dict[str, Any]]] = {}
        self._issue_history: dict[str, dict[str, Any]] = {}
        self._lock = asyncio.Lock()

    async def close(self) -> None:
        return

    async def snapshot(self, *, force: bool = False) -> dict[str, Any]:
        if force or self._last_snapshot is None:
            return await self.refresh()
        return self._last_snapshot

    async def refresh(self) -> dict[str, Any]:
        async with self._lock:
            snapshot = await self._build_snapshot()
            semantic = dict(snapshot)
            semantic.pop("revision", None)
            semantic.pop("observedAt", None)
            media = dict(semantic.get("media") or {})
            media.pop("revision", None)
            media.pop("observedAt", None)
            semantic["media"] = media
            fingerprint = json.dumps(semantic, sort_keys=True, default=str)
            if fingerprint != self._fingerprint:
                self._revision += 1
                self._fingerprint = fingerprint
            observed_at = _utc_now()
            snapshot["revision"] = self._revision
            snapshot["observedAt"] = observed_at
            snapshot["media"]["revision"] = self._revision
            snapshot["media"]["observedAt"] = observed_at
            self._last_snapshot = snapshot
            self._last_refresh_monotonic = time.monotonic()
            return snapshot

    async def run(self, *, interval_seconds: float = 1.0) -> None:
        while True:
            try:
                await self.refresh()
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001
                pass
            await asyncio.sleep(interval_seconds)

    async def wait_video_live(self, *, timeout: float) -> dict[str, Any]:
        deadline = time.monotonic() + timeout
        last: dict[str, Any] | None = None
        while time.monotonic() < deadline:
            last = await self.refresh()
            if last["media"]["video"]["state"] == "live":
                return last
            if last["media"]["video"]["state"] == "faulted":
                break
            await asyncio.sleep(0.25)
        detail = (last or {}).get("media", {}).get("video", {})
        bridge = self._media_bridge.status()
        if bridge.get("ready") or int(bridge.get("frames") or 0) > 0:
            code = "edge_livekit_track_missing"
            message = "Validated robot frames did not appear as a native LiveKit video track"
            self._media_bridge.mark_failure(code, message)
            detail = {**detail, "bridge": self._media_bridge.status()}
        else:
            code = str(bridge.get("failureCode") or "edge_media_livekit_track_not_ready")
            message = str(
                bridge.get("lastError")
                or "LiveKit did not expose the validated robot video track in time"
            )
        raise MediaServiceError(
            code,
            message,
            status_code=504,
            detail=detail,
        )

    async def _build_snapshot(self) -> dict[str, Any]:
        config = self._config_provider()
        network = self._network_provider()
        probe_timeout = max(0.25, config.status_probe_timeout_ms / 1000)
        component_timeout = probe_timeout + 0.15
        (
            connections_result,
            agent_snapshot_result,
            livekit_result,
            recording_result,
            bluetooth_result,
            audio_result,
        ) = await asyncio.gather(
            self._cached_component(
                "connections",
                3.0,
                lambda: _safe_probe(
                    probe_robot_connections(
                        config,
                        connection_manager=self._connection_manager,
                    ),
                    "edge_robot_probe_failed",
                    timeout=component_timeout,
                ),
            ),
            self._cached_component(
                "agent_snapshot",
                15.0,
                lambda: _safe_probe(
                    probe_agent_snapshot(
                        config,
                        connection_manager=self._connection_manager,
                    ),
                    "edge_agent_snapshot_probe_failed",
                    timeout=component_timeout,
                ),
            ),
            self._cached_component(
                "livekit",
                1.0,
                lambda: _safe_probe(
                    probe_livekit_room(config),
                    "edge_livekit_probe_failed",
                    timeout=component_timeout,
                ),
            ),
            self._cached_component(
                "recording",
                2.0 if self._recorder.state.running else 5.0,
                lambda: _safe_probe(
                    self._recorder.reconcile(config),
                    "edge_recording_probe_failed",
                    timeout=component_timeout,
                ),
            ),
            self._cached_component(
                "bluetooth",
                1.0,
                lambda: _safe_probe(
                    self._refresh_bluetooth(config),
                    "edge_bluetooth_probe_failed",
                    timeout=component_timeout,
                ),
            ),
            self._cached_component(
                "audio",
                10.0,
                lambda: _safe_probe(
                    self._cached_audio_status(config),
                    "edge_audio_probe_failed",
                    timeout=component_timeout,
                ),
            ),
        )
        connections = connections_result.get("value") or {
            "robotDaemon": {"url": config.robot_daemon_url, "state": "offline"},
            "machineAgent": {"url": config.machine_agent_url, "state": "offline"},
        }
        machine_agent = connections.setdefault(
            "machineAgent",
            {"url": config.machine_agent_url, "state": "offline"},
        )
        agent_snapshot = agent_snapshot_result.get("value")
        if isinstance(agent_snapshot, dict):
            machine_agent.update(agent_snapshot)
        else:
            snapshot_error = agent_snapshot_result.get("error") or {}
            machine_agent.update(
                {
                    "snapshot": None,
                    "snapshotReachable": False,
                    "snapshotLatencyMs": None,
                    "snapshotError": snapshot_error.get("message", ""),
                }
            )
        livekit = livekit_result.get("value") or {
            "state": "offline",
            "room": config.livekit_room,
            "edgeParticipantPresent": False,
            "videoTrackPresent": False,
        }
        recording = recording_result.get("value") or self._recorder.state.status()
        bluetooth = bluetooth_result.get("value") or self._bluetooth.cached_status()
        audio = audio_result.get("value") or self._last_audio_status or {
            "state": "offline",
            "agentAvailable": False,
            "routes": [],
            "mixer": {},
            "errors": [],
        }
        bridge = self._media_bridge.status()
        library = media_root_status(config)
        errors = _collect_errors(
            connections,
            livekit_result,
            recording_result,
            bluetooth_result,
            audio_result,
            bridge,
            library,
        )
        capture_enabled = self._runtime.capture_enabled
        video_state = _video_state(capture_enabled, bridge, livekit)
        screenshot_state = (
            "ready"
            if video_state == "live" and bridge.get("latestFrameAgeMs") is not None
            else "blocked"
        )
        capabilities = _capabilities(
            capture_enabled=capture_enabled,
            video_state=video_state,
            bridge=bridge,
            connections=connections,
            livekit=livekit,
            recording=recording,
            bluetooth=bluetooth,
            library=library,
        )
        media_overall = _media_overall(
            video_state=video_state,
            recording=recording,
            bluetooth=bluetooth,
            audio=audio,
            errors=errors,
        )
        pipeline = _media_pipeline(
            network=network,
            connections=connections,
            bridge=bridge,
            livekit=livekit,
            video_state=video_state,
        )
        issues = self._decorate_issues(
            _status_issues(errors=errors, pipeline=pipeline, bridge=bridge)
        )
        media = {
            "configHash": config.config_hash,
            "overall": media_overall,
            "publisherTransport": "livekit_native",
            "pipeline": pipeline,
            "mediaMode": _media_mode(
                video_state,
                bridge,
                bluetooth,
                recording=recording,
            ),
            "videoMode": video_state,
            "audioMode": _audio_mode(bridge, bluetooth),
            "capture": {
                **self._runtime.policy.public_dict(),
                "active": bool(bridge.get("running")),
                "activeLeaseCount": int(bridge.get("activeLeaseCount") or 0),
            },
            "video": {
                "state": video_state,
                "daemonAvailable": connections["robotDaemon"].get("state") == "online",
                "source": bridge.get("source") or config.bridge_source,
                "room": bridge.get("room") or config.livekit_room,
                "ready": video_state == "live",
                "bridge": bridge,
            },
            "daemonMedia": {
                **(
                    connections["robotDaemon"].get("media")
                    if isinstance(connections["robotDaemon"].get("media"), dict)
                    else {}
                ),
                "edgeOwnership": self._daemon_media.status(),
            },
            "liveKit": {
                "url": config.livekit_ws_url,
                "room": config.livekit_room,
                **livekit,
            },
            "screenshot": {
                "state": screenshot_state,
                "lastFrameAt": bridge.get("latestFrameWriteAt") or bridge.get("lastFrameAt"),
                "ageMs": bridge.get("lastFrameAgeMs"),
            },
            "recording": recording,
            "bluetooth": bluetooth,
            "audio": audio,
            "library": library,
            "capabilities": capabilities,
            "errors": errors,
            "fallbackJpeg": "screenshot_only",
        }
        overall = (
            "offline"
            if connections["robotDaemon"].get("state") != "online"
            and livekit.get("state") != "online"
            else "faulted"
            if media_overall == "faulted"
            else "degraded"
            if errors or media_overall == "degraded"
            else "ready"
        )
        return {
            "configHash": config.config_hash,
            "service": {
                "name": self._service_name,
                "version": self._service_version,
                "status": "running",
                "uptimeSeconds": max(0, int(time.time() - self._service_started_at)),
            },
            "mode": config.backend_mode,
            "overall": overall,
            "issues": issues,
            "connections": connections,
            "media": media,
            "network": network,
        }

    def _decorate_issues(self, issues: list[dict[str, Any]]) -> list[dict[str, Any]]:
        observed_at = _utc_now()
        next_history: dict[str, dict[str, Any]] = {}
        result: list[dict[str, Any]] = []
        for issue in issues:
            code = str(issue.get("code") or "edge_unknown_issue")
            component = str(issue.get("component") or "unknown")
            stage = str(issue.get("stage") or component)
            key = f"{code}:{component}:{stage}"
            previous = self._issue_history.get(key)
            value = {
                **issue,
                "firstSeenAt": (
                    previous.get("firstSeenAt") if previous is not None else observed_at
                ),
                "lastSeenAt": observed_at,
                "consecutiveFailures": (
                    int(previous.get("consecutiveFailures") or 0) + 1
                    if previous is not None
                    else 1
                ),
            }
            next_history[key] = value
            result.append(value)
        self._issue_history = next_history
        return result

    async def _cached_audio_status(self, config: EdgeBackendConfig) -> dict[str, Any]:
        now = time.monotonic()
        if (
            self._last_audio_status is not None
            and now - self._last_audio_refresh_monotonic < 2.0
        ):
            return self._last_audio_status
        self._last_audio_status = await probe_robot_audio_status(
            config,
            connection_manager=self._connection_manager,
        )
        self._last_audio_refresh_monotonic = time.monotonic()
        return self._last_audio_status

    async def _refresh_bluetooth(self, config: EdgeBackendConfig) -> dict[str, Any]:
        client = self._connection_manager.client("agent")
        value = await self._bluetooth.refresh(config, client=client)
        if value.get("agentReachable"):
            await self._connection_manager.mark_success("agent")
        else:
            await self._connection_manager.invalidate(
                "agent",
                "Bluetooth status probe failed",
                client=client,
            )
        return value

    async def _cached_component(
        self,
        name: str,
        ttl_seconds: float,
        collect: Callable[[], Any],
    ) -> dict[str, Any]:
        now = time.monotonic()
        cached = self._component_cache.get(name)
        if cached is not None and now - cached[0] < ttl_seconds:
            return cached[1]
        value = await collect()
        if value.get("error") is None and value.get("value") is not None:
            self._component_cache[name] = (now, value)
            return value

        # A single slow robot probe must not flip every page to offline. Keep the
        # last authoritative value briefly while exposing the probe error as stale.
        if cached is not None and now - cached[0] < 15.0:
            error = dict(value.get("error") or {})
            error["stale"] = True
            error["lastSuccessfulAgeMs"] = int((now - cached[0]) * 1000)
            return {"value": cached[1].get("value"), "error": error}
        return value


async def _safe_probe(
    awaitable: Any,
    code: str,
    *,
    timeout: float,
) -> dict[str, Any]:
    try:
        async with asyncio.timeout(timeout):
            return {"value": await awaitable, "error": None}
    except TimeoutError:
        return {
            "value": None,
            "error": {
                "code": f"{code}_timeout",
                "message": f"Component status probe exceeded {int(timeout * 1000)} ms",
                "component": code.removeprefix("edge_").removesuffix("_probe_failed"),
            },
        }
    except Exception as exc:  # noqa: BLE001
        return {
            "value": None,
            "error": {
                "code": getattr(exc, "code", code),
                "message": str(exc) or exc.__class__.__name__,
                "component": code.removeprefix("edge_").removesuffix("_probe_failed"),
            },
        }


def _video_state(
    capture_enabled: bool,
    bridge: dict[str, Any],
    livekit: dict[str, Any],
) -> str:
    if not capture_enabled:
        return "disabled"
    if bridge.get("lastError") or bridge.get("contentState") == "invalid":
        return "faulted"
    if bridge.get("running"):
        if (
            bridge.get("ready")
            and livekit.get("edgeParticipantPresent")
            and livekit.get("videoTrackPresent")
        ):
            return "live"
        return "starting"
    return "idle"


def _media_overall(
    *,
    video_state: str,
    recording: dict[str, Any],
    bluetooth: dict[str, Any],
    audio: dict[str, Any],
    errors: list[dict[str, Any]],
) -> str:
    if (
        video_state == "faulted"
        or recording.get("state") == "faulted"
        or bluetooth.get("state") == "faulted"
    ):
        return "faulted"
    if errors or bluetooth.get("state") == "degraded" or audio.get("errors"):
        return "degraded"
    return "ready"


def _media_mode(
    video_state: str,
    bridge: dict[str, Any],
    bluetooth: dict[str, Any],
    *,
    recording: dict[str, Any] | None = None,
) -> str:
    recording = recording or {}
    bluetooth_state = str(bluetooth.get("state") or "")
    if bluetooth.get("running"):
        return "video_bluetooth" if bridge.get("running") else "bluetooth"
    if bluetooth_state in {"bluetooth_switching", "video_restoring"}:
        return bluetooth_state
    if bluetooth.get("requested"):
        return "video_bluetooth" if bridge.get("running") else "bluetooth"
    if recording.get("running"):
        return "recording"
    if bluetooth_state == "faulted" or video_state == "faulted":
        return "faulted"
    if bridge.get("running") or video_state in {"starting", "live"}:
        return "video"
    return "idle"


def _audio_mode(bridge: dict[str, Any], bluetooth: dict[str, Any]) -> str:
    bluetooth_state = str(bluetooth.get("state") or "")
    if bluetooth_state == "faulted":
        return "faulted"
    if bluetooth.get("running"):
        return "bluetooth"
    if bluetooth_state == "bluetooth_switching" or bluetooth.get("requested"):
        return "bluetooth_switching"
    voice = bridge.get("voice") if isinstance(bridge.get("voice"), dict) else {}
    if voice.get("state") == "faulted" or voice.get("fault"):
        return "faulted"
    if voice.get("operatorGateOpen"):
        return "ptt"
    if voice.get("robotAudioLive") and not voice.get("robotAudioSuppressed"):
        return "robot_audio"
    return "idle"


def _capabilities(**values: Any) -> dict[str, Any]:
    capture_enabled = bool(values["capture_enabled"])
    video_state = str(values["video_state"])
    bridge = values["bridge"]
    connections = values["connections"]
    livekit = values["livekit"]
    recording = values["recording"]
    bluetooth = values["bluetooth"]
    library = values["library"]
    daemon_online = connections["robotDaemon"].get("state") == "online"
    agent_online = connections["machineAgent"].get("state") == "online"
    livekit_online = livekit.get("state") == "online"
    can_start_live = (
        capture_enabled
        and bool(bridge.get("configured"))
        and daemon_online
        and livekit_online
        and video_state in {"idle", "faulted"}
    )
    can_screenshot = video_state == "live" and bool(library.get("ok"))
    recording_running = bool(recording.get("running"))
    can_start_recording = can_screenshot and not recording_running
    bluetooth_running = bool(bluetooth.get("running") or bluetooth.get("requested"))
    can_start_recording = can_start_recording and not bluetooth_running
    bluetooth_connected = bool(bluetooth.get("connected"))
    bluetooth_supported = bluetooth.get("supported") is True
    can_start_bluetooth = (
        agent_online
        and bluetooth_connected
        and bluetooth_supported
        and not bluetooth_running
    )
    return {
        "canStartLive": _ability(can_start_live, _start_live_reason(
            capture_enabled, bridge, daemon_online, livekit_online, video_state
        )),
        "canStopLive": _ability(bool(bridge.get("running")), "video_not_running"),
        "canScreenshot": _ability(can_screenshot, "validated_video_required"),
        "canStartRecording": _ability(
            can_start_recording,
            "bluetooth_audio_active" if bluetooth_running else "validated_video_required",
        ),
        "canStopRecording": _ability(recording_running, "recording_not_running"),
        "canStartBluetooth": _ability(
            can_start_bluetooth,
            _start_bluetooth_reason(
                agent_online,
                bluetooth_connected,
                bluetooth_supported,
                bluetooth_running,
            ),
        ),
        "canStopBluetooth": _ability(bluetooth_running, "bluetooth_not_running"),
    }


def _ability(allowed: bool, blocked_reason: str) -> dict[str, Any]:
    return {"allowed": allowed, "reasonCode": "" if allowed else blocked_reason}


def _start_live_reason(
    capture_enabled: bool,
    bridge: dict[str, Any],
    daemon_online: bool,
    livekit_online: bool,
    video_state: str,
) -> str:
    if not capture_enabled:
        return "capture_disabled"
    if not bridge.get("configured"):
        return "bridge_not_configured"
    if not daemon_online:
        return "daemon_offline"
    if not livekit_online:
        return "livekit_offline"
    if video_state not in {"idle", "faulted"}:
        return "video_already_running"
    return "video_start_blocked"


def _start_bluetooth_reason(
    agent_online: bool,
    connected: bool,
    supported: bool,
    running: bool,
) -> str:
    if not agent_online:
        return "agent_unavailable"
    if not connected:
        return "bluetooth_device_not_connected"
    if not supported:
        return "bluetooth_audio_official_path_unsupported"
    if running:
        return "bluetooth_already_running"
    return "bluetooth_start_blocked"


def _collect_errors(
    connections: dict[str, Any],
    *values: dict[str, Any],
) -> list[dict[str, Any]]:
    errors = [value["error"] for value in values if value.get("error")]
    for component in ("robotDaemon", "machineAgent"):
        item = connections.get(component) or {}
        if item.get("state") != "online":
            errors.append(
                {
                    "code": f"edge_{component}_offline",
                    "component": component,
                    "message": item.get("error") or f"{component} is offline",
                }
            )
    bridge = values[-2] if len(values) >= 2 else {}
    library = values[-1] if values else {}
    if isinstance(bridge, dict) and bridge.get("lastError"):
        errors.append(
            {
                "code": bridge.get("failureCode") or "edge_media_bridge_faulted",
                "component": "mediaBridge",
                "message": bridge.get("lastError"),
            }
        )
    for error in (library.get("errors") if isinstance(library, dict) else []) or []:
        errors.append({**error, "component": "mediaRoot"})
    return errors


def _media_pipeline(
    *,
    network: dict[str, Any],
    connections: dict[str, Any],
    bridge: dict[str, Any],
    livekit: dict[str, Any],
    video_state: str,
) -> list[dict[str, Any]]:
    metrics = bridge.get("metrics") if isinstance(bridge.get("metrics"), dict) else {}
    ice = bridge.get("ice") if isinstance(bridge.get("ice"), dict) else {}
    running = bool(bridge.get("running"))
    decoded = int(bridge.get("decodedFrames") or 0)
    published = int(
        bridge.get("publisherPublishedFrames")
        or metrics.get("publisherPublishedFrames")
        or metrics.get("publisherEncodedFrames")
        or 0
    )
    failure_code = str(bridge.get("failureCode") or "")
    last_error = str(bridge.get("lastError") or "")

    def stage(
        identifier: str,
        state: str,
        *,
        required: bool = True,
        evidence: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        return {
            "id": identifier,
            "state": state,
            "required": required,
            "updatedAt": _utc_now(),
            "evidence": evidence or {},
        }

    selected_hardware_id = network.get("selectedHardwareId") or network.get("hardwareId")
    robot_ip = network.get("robotIpv4") or network.get("robotIp")
    discovery_state = (
        "ready"
        if selected_hardware_id and robot_ip
        else "faulted"
        if network.get("state") in {"selected_robot_unavailable", "faulted"}
        else "pending"
    )
    daemon_online = (connections.get("robotDaemon") or {}).get("state") == "online"
    ice_state = str(ice.get("connectionState") or "")
    daemon_ice_state = (
        "ready"
        if ice_state in {"connected", "completed"}
        else "faulted"
        if failure_code.startswith("edge_daemon_ice")
        else "pending"
        if running
        else "idle"
    )
    decoded_state = (
        "ready"
        if decoded > 0
        else "faulted"
        if running and last_error
        else "pending"
        if running
        else "idle"
    )
    content = str(bridge.get("contentState") or "")
    content_state = (
        "ready"
        if content == "healthy"
        else "faulted"
        if content == "invalid"
        else "pending"
        if running
        else "idle"
    )
    livekit_state = "ready" if livekit.get("state") == "online" else "faulted"
    publisher_state = (
        "ready"
        if published > 0 and (bridge.get("videoTrackSid") or metrics.get("videoTrackSid"))
        else "faulted"
        if failure_code in {"edge_native_video_publish_failed", "edge_livekit_track_missing"}
        or (video_state == "faulted" and decoded > 0)
        else "pending"
        if running
        else "idle"
    )
    room_track_state = (
        "ready"
        if livekit.get("videoTrackPresent")
        else "faulted"
        if publisher_state == "ready" and video_state == "faulted"
        else "pending"
        if running
        else "idle"
    )
    return [
        stage(
            "robotDiscovery",
            discovery_state,
            evidence={"hardwareId": selected_hardware_id, "robotIpv4": robot_ip},
        ),
        stage(
            "daemonSignaling",
            "ready" if daemon_online else "faulted",
            evidence={"state": (connections.get("robotDaemon") or {}).get("state")},
        ),
        stage("daemonIce", daemon_ice_state, evidence=ice),
        stage(
            "decodedVideo",
            decoded_state,
            evidence={
                "decodedFrames": decoded,
                "decodedFps": bridge.get("decodedFps"),
                "firstDecodedFrameAt": bridge.get("firstDecodedFrameAt"),
            },
        ),
        stage(
            "contentValidation",
            content_state,
            evidence={"contentState": content, "lumaRange": bridge.get("lumaRange")},
        ),
        stage(
            "livekitConnection",
            livekit_state,
            evidence={"state": livekit.get("state"), "room": livekit.get("room")},
        ),
        stage(
            "nativePublisher",
            publisher_state,
            evidence={
                "transport": "livekit_native",
                "inputFrames": bridge.get("publisherInputFrames", 0),
                "publishedFrames": published,
                "droppedFrames": bridge.get("publisherDroppedFrames", 0),
                "queueDepth": bridge.get("publisherQueueDepth", 0),
                "participantSid": bridge.get("participantSid", ""),
                "videoTrackSid": bridge.get("videoTrackSid", ""),
                "failureCode": failure_code,
            },
        ),
        stage(
            "livekitRoomTrack",
            room_track_state,
            evidence={
                "edgeParticipantPresent": livekit.get("edgeParticipantPresent"),
                "videoTrackPresent": livekit.get("videoTrackPresent"),
                "participantCount": livekit.get("participantCount"),
            },
        ),
        stage(
            "flutterSubscription",
            "unobserved",
            required=False,
            evidence={"authority": "flutter_client"},
        ),
    ]


def _status_issues(
    *,
    errors: list[dict[str, Any]],
    pipeline: list[dict[str, Any]],
    bridge: dict[str, Any],
) -> list[dict[str, Any]]:
    issues: list[dict[str, Any]] = []
    seen: set[tuple[str, str]] = set()
    stage_by_component = {
        "mediaBridge": "nativePublisher",
        "robotDaemon": "daemonSignaling",
        "machineAgent": "agentProxy",
        "livekit": "livekitConnection",
    }
    for error in errors:
        code = str(error.get("code") or "edge_unknown_issue")
        component = str(error.get("component") or "unknown")
        key = (code, component)
        if key in seen:
            continue
        seen.add(key)
        issues.append(
            {
                "severity": "error" if component == "mediaBridge" else "warning",
                "code": code,
                "component": component,
                "stage": stage_by_component.get(component, component),
                "summary": str(error.get("message") or code),
                "detail": error.get("detail") or bridge.get("lastError") or "",
                "blockingCapabilities": (
                    ["liveVideo", "screenshot", "recording"]
                    if component == "mediaBridge"
                    else ["robotControl"]
                    if component in {"robotDaemon", "machineAgent"}
                    else []
                ),
                "remediation": (
                    "Open Diagnostics > Interfaces and inspect the failed media stage."
                    if component == "mediaBridge"
                    else "Verify the selected robot and its network route."
                ),
            }
        )
    for item in pipeline:
        if item.get("required") is not True or item.get("state") != "faulted":
            continue
        stage_id = str(item.get("id") or "unknown")
        code = {
            "nativePublisher": "edge_native_video_publish_failed",
            "livekitRoomTrack": "edge_livekit_track_missing",
            "livekitConnection": "backend_livekit_service_unavailable",
            "daemonSignaling": "edge_robotDaemon_offline",
        }.get(stage_id, f"edge_{stage_id}_faulted")
        key = (code, stage_id)
        if key in seen:
            continue
        seen.add(key)
        issues.append(
            {
                "severity": "error",
                "code": code,
                "component": stage_id,
                "stage": stage_id,
                "summary": f"Media pipeline stage {stage_id} is not ready",
                "detail": item.get("evidence") or {},
                "blockingCapabilities": ["liveVideo"],
                "remediation": "Inspect this stage and the adjacent upstream stage in Diagnostics.",
            }
        )
    return issues


def _utc_now() -> str:
    return datetime.now(UTC).isoformat(timespec="milliseconds")
