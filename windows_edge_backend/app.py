from __future__ import annotations

import asyncio
import json
import os
import sys
import time
from contextlib import asynccontextmanager, suppress
from pathlib import Path as FilePath
from typing import Any
from urllib.parse import urlsplit, urlunsplit
from uuid import uuid4

import uvicorn
from fastapi import Body, FastAPI, HTTPException, Path, Query, Request, WebSocket
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from . import __version__
from .config import ALLOWED_BRIDGE_SOURCES, ConfigValidationError, EdgeBackendConfig
from .livekit_tokens import create_livekit_room_token
from .log_store import InMemoryLogStore
from .media_services import (
    EDGE_MEDIA_PARTICIPANT_IDENTITY,
    EdgeBridgeRecorder,
    ExternalProcessBridge,
    NativeLiveKitRoomOrchestrator,
    MediaServiceError,
    archive_media_file,
    capture_screenshot,
    delete_media_file,
    media_library_files,
    media_root_status,
)
from .process_containment import (
    RuntimeIdentityFile,
    SingleInstanceLock,
    cleanup_matching_orphans,
    cleanup_stale_edge_runtime,
)
from .robot_services import (
    BluetoothOrchestrator,
    DaemonMediaCoordinator,
    RobotConnectionManager,
    clear_daemon_incoming_audio,
    daemon_media_action,
    get_daemon_audio_parameter,
    play_daemon_test_sound,
    proxy_agent_websocket,
    proxy_robot_http,
)
from .runtime_state import MediaRuntimePolicyStore
from .robot_discovery import RobotDiscoveryEvents, RobotDiscoveryResolver
from .status_aggregator import StatusAggregator

SERVICE_NAME = "windows-edge-backend"
VOICE_GATEWAY_IDENTITY = EDGE_MEDIA_PARTICIPANT_IDENTITY
XMOS_DIAGNOSTIC_PARAMETERS = (
    "PP_ECHOONOFF",
    "AEC_AECCONVERGED",
    "PP_AGCMAXGAIN",
    "PP_MIN_NS",
    "PP_MIN_NN",
    "PP_GAMMA_E",
    "PP_GAMMA_ETAIL",
    "PP_NLATTENONOFF",
    "PP_MGSCALE",
    "AUDIO_MGR_MIC_GAIN",
    "AUDIO_MGR_REF_GAIN",
    "AUDIO_MGR_SYS_DELAY",
)


def _livekit_ws_url_for_client(configured_url: str, client_host: str) -> str:
    if client_host not in {"127.0.0.1", "::1"}:
        return configured_url
    parsed = urlsplit(configured_url)
    if parsed.scheme not in {"ws", "wss"} or parsed.hostname is None:
        return configured_url
    port = f":{parsed.port}" if parsed.port is not None else ""
    return urlunsplit((parsed.scheme, f"127.0.0.1{port}", parsed.path, parsed.query, parsed.fragment))


class EdgeApiError(Exception):
    def __init__(
        self,
        code: str,
        message: str,
        *,
        status_code: int = 400,
        detail: Any | None = None,
    ) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code
        self.detail = detail


def create_app(
    *,
    config: EdgeBackendConfig | None = None,
    log_store: InMemoryLogStore | None = None,
    robot_resolver: RobotDiscoveryResolver | None = None,
) -> FastAPI:
    @asynccontextmanager
    async def lifespan(lifespan_app: FastAPI):
        if lifespan_app.state.robot_discovery_enabled:
            network = await robot_discovery(lifespan_app).refresh()
            await robot_connections(lifespan_app).reconcile(network)
            await lifespan_app.state.robot_discovery_events.start()
        else:
            await robot_connections(lifespan_app).configure_explicit(
                edge_config(lifespan_app)
            )
        current = edge_config(lifespan_app)
        cleaned = {
            kind: pids
            for kind, command in (("mediaBridge", current.media_bridge_command),)
            if (
                pids := cleanup_matching_orphans(
                    command,
                    working_directory=current.bridge_working_directory,
                )
            )
        }
        if cleaned:
            logs(lifespan_app).append(
                level="WARNING",
                module="media",
                event="orphan_edge_bridges_cleaned",
                message="Stale Edge bridge processes were terminated at Edge startup",
                detail=cleaned,
            )
        preflight = media_bridge(lifespan_app).preflight(current)
        if not preflight.get("preflightReady"):
            logs(lifespan_app).append(
                level="ERROR",
                module="media",
                event="media_bridge_preflight_failed",
                message="GStreamer bridge preflight failed under the Edge service account",
                detail={
                    "failureCode": preflight.get("failureCode"),
                    "error": preflight.get("preflightError"),
                    "stderrTail": preflight.get("stderrTail"),
                },
            )
        lifespan_app.state.media_bridge_reaper_task = asyncio.create_task(
            _media_bridge_lease_reaper(lifespan_app),
            name="media-bridge-lease-reaper",
        )
        await status_aggregator(lifespan_app).refresh()
        try:
            await daemon_media(lifespan_app).release_if_idle(current)
        except Exception as exc:  # noqa: BLE001
            logs(lifespan_app).append(
                level="WARNING",
                module="media",
                event="daemon_media_idle_release_failed",
                message="Could not release idle official daemon media at Edge startup",
                detail={"error": str(exc) or exc.__class__.__name__},
            )
        lifespan_app.state.status_reconciler_task = asyncio.create_task(
            status_aggregator(lifespan_app).run(),
            name="edge-status-reconciler",
        )
        lifespan_app.state.bluetooth_switch_task = asyncio.create_task(
            _bluetooth_transport_watcher(lifespan_app),
            name="bluetooth-transport-watcher",
        )
        lifespan_app.state.robot_discovery_task = (
            asyncio.create_task(
                _robot_discovery_watcher(lifespan_app),
                name="robot-discovery-watcher",
            )
            if lifespan_app.state.robot_discovery_enabled
            else None
        )
        try:
            yield
        finally:
            echo_task = lifespan_app.state.echo_probe_task
            if echo_task is not None and not echo_task.done():
                echo_task.cancel()
                with suppress(asyncio.CancelledError):
                    await echo_task
            task = lifespan_app.state.media_bridge_reaper_task
            task.cancel()
            with suppress(asyncio.CancelledError):
                await task
            status_task = lifespan_app.state.status_reconciler_task
            status_task.cancel()
            with suppress(asyncio.CancelledError):
                await status_task
            bluetooth_task = lifespan_app.state.bluetooth_switch_task
            bluetooth_task.cancel()
            with suppress(asyncio.CancelledError):
                await bluetooth_task
            discovery_task = lifespan_app.state.robot_discovery_task
            if discovery_task is not None:
                discovery_task.cancel()
                with suppress(asyncio.CancelledError):
                    await discovery_task
            await lifespan_app.state.robot_discovery_events.close()
            if recorder(lifespan_app).state.running:
                with suppress(Exception):
                    await recorder(lifespan_app).stop(edge_config(lifespan_app))
            if media_bridge(lifespan_app).status().get("running"):
                with suppress(Exception):
                    await _stop_ptt_for_media_transition(lifespan_app)
                with suppress(Exception):
                    await media_bridge(lifespan_app).send_control(
                        "audio.listen.stop",
                        expected_states={"idle"},
                        timeout=2.0,
                    )
                with suppress(Exception):
                    await media_bridge(lifespan_app).send_control(
                        "voice.diagnostics.stop",
                        expected_states={"idle"},
                        timeout=2.0,
                    )
            with suppress(Exception):
                await _restore_xmos_diagnostic_snapshot(lifespan_app)
            with suppress(Exception):
                await daemon_media(lifespan_app).release_if_idle(
                    edge_config(lifespan_app),
                )
            await status_aggregator(lifespan_app).close()
            await robot_connections(lifespan_app).close()
            await media_bridge(lifespan_app).close()

    app = FastAPI(
        title="Reachy Mini Windows Edge Backend",
        version=__version__,
        docs_url="/docs",
        redoc_url=None,
        lifespan=lifespan,
    )
    app.state.started_at = time.time()
    app.state.base_edge_config = config or EdgeBackendConfig.load()
    app.state.robot_discovery_enabled = config is None or robot_resolver is not None
    app.state.robot_discovery = robot_resolver or RobotDiscoveryResolver(
        app.state.base_edge_config,
    )
    app.state.robot_discovery_events = RobotDiscoveryEvents()
    app.state.robot_connections = RobotConnectionManager()
    app.state.edge_config = app.state.base_edge_config
    app.state.log_store = log_store or InMemoryLogStore(
        max_size=app.state.edge_config.log_retention_limit,
    )
    app.state.media_bridge = ExternalProcessBridge(kind="media_bridge")
    app.state.media_bridge.configure(app.state.edge_config.media_bridge_command)
    app.state.livekit_room = NativeLiveKitRoomOrchestrator()
    app.state.recorder = EdgeBridgeRecorder(app.state.media_bridge)
    app.state.bluetooth = BluetoothOrchestrator()
    app.state.daemon_media = DaemonMediaCoordinator()
    app.state.ptt_lock = asyncio.Lock()
    app.state.ptt = {
        "state": "idle",
        "phase": "idle",
        "operationId": "",
        "generation": 0,
        "owner": "",
        "leaseId": "",
        "lastPacketAt": "",
        "daemonQueueCleared": False,
        "robotAudioSuppressed": False,
        "fault": "",
    }
    app.state.ptt_generation = 0
    app.state.ptt_last_completed_operation_id = ""
    app.state.voice_diagnostics_lock = asyncio.Lock()
    app.state.voice_diagnostics = {
        "active": False,
        "profile": "",
        "sessionId": "",
        "leaseId": "",
        "identity": "",
        "snapshot": {},
        "xmosStatus": {},
        "evidencePath": "",
        "captureAudioEvidence": False,
        "startedAt": "",
    }
    app.state.echo_probe_lock = asyncio.Lock()
    app.state.echo_probe_task = None
    app.state.echo_probe = {
        "state": "idle",
        "operationId": "",
        "sessionId": "",
        "result": {},
        "error": "",
    }
    app.state.media_runtime = MediaRuntimePolicyStore(
        app.state.edge_config.runtime_state_path,
    )
    app.state.media_bridge.set_capture_enabled(
        app.state.media_runtime.capture_enabled,
    )
    app.state.status_aggregator = StatusAggregator(
        config_provider=lambda: edge_config(app),
        media_bridge=app.state.media_bridge,
        recorder=app.state.recorder,
        bluetooth=app.state.bluetooth,
        daemon_media=app.state.daemon_media,
        connection_manager=app.state.robot_connections,
        runtime=app.state.media_runtime,
        service_started_at=app.state.started_at,
        service_name=SERVICE_NAME,
        service_version=__version__,
        network_provider=lambda: {
            **robot_discovery(app).public_dict(),
            **robot_connections(app).public_dict(),
        },
    )
    app.state.media_bridge_reaper_task = None
    app.state.status_reconciler_task = None
    app.state.bluetooth_switch_task = None
    app.state.bluetooth_transition_lock = asyncio.Lock()
    app.state.bluetooth_restore_video = False
    app.state.bluetooth_idle_since = 0.0
    app.state.bluetooth_waiting_recording = False
    logs(app).append(
        level="INFO",
        module="edge",
        event="service_started",
        message="Windows Edge Backend foundation started",
        detail={"version": __version__},
    )

    @app.middleware("http")
    async def request_context(request: Request, call_next: Any) -> JSONResponse:
        request_id = _request_id_from_header(request)
        request.state.request_id = request_id
        started = time.perf_counter()
        response = await call_next(request)
        duration_ms = round((time.perf_counter() - started) * 1000)
        response.headers["X-Request-ID"] = request_id
        routine_status = request.method == "GET" and request.url.path in {
            "/api/v1/status",
            "/api/v1/media/status",
        }
        if not routine_status or response.status_code >= 400:
            logs(app).append(
                level="INFO" if response.status_code < 400 else "WARNING",
                module="http",
                event="request_completed",
                message=f"{request.method} {request.url.path} completed",
                request_id=request_id,
                detail={
                    "method": request.method,
                    "path": request.url.path,
                    "statusCode": response.status_code,
                    "durationMs": duration_ms,
                },
            )
        return response

    @app.exception_handler(EdgeApiError)
    async def edge_api_error_handler(request: Request, exc: EdgeApiError) -> JSONResponse:
        return error_response(
            request,
            code=exc.code,
            message=exc.message,
            status_code=exc.status_code,
            detail=exc.detail,
        )

    @app.exception_handler(ConfigValidationError)
    async def config_error_handler(request: Request, exc: ConfigValidationError) -> JSONResponse:
        return error_response(
            request,
            code=exc.code,
            message=exc.message,
            status_code=400,
            detail=exc.detail,
        )

    @app.exception_handler(MediaServiceError)
    async def media_service_error_handler(request: Request, exc: MediaServiceError) -> JSONResponse:
        return error_response(
            request,
            code=exc.code,
            message=exc.message,
            status_code=exc.status_code,
            detail=exc.detail,
        )

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(request: Request, exc: RequestValidationError) -> JSONResponse:
        return error_response(
            request,
            code="edge_request_invalid",
            message="Request validation failed",
            status_code=422,
            detail={"errors": exc.errors()},
        )

    @app.exception_handler(HTTPException)
    async def http_error_handler(request: Request, exc: HTTPException) -> JSONResponse:
        return error_response(
            request,
            code="edge_http_error",
            message=str(exc.detail),
            status_code=exc.status_code,
        )

    @app.exception_handler(Exception)
    async def internal_error_handler(request: Request, exc: Exception) -> JSONResponse:
        return error_response(
            request,
            code="edge_internal_error",
            message="Internal server error",
            status_code=500,
            detail={"errorType": exc.__class__.__name__},
        )

    @app.get("/")
    async def root(request: Request) -> JSONResponse:
        return ok_response(
            request,
            {
                "service": SERVICE_NAME,
                "version": __version__,
                "api": "/api/v1",
            },
        )

    @app.get("/api/v1/health")
    async def health(request: Request) -> JSONResponse:
        return ok_response(
            request,
            {
                "service": SERVICE_NAME,
                "version": __version__,
                "status": "ok",
                "uptimeSeconds": uptime_seconds(app),
                "checks": {
                    "config": "ok",
                    "logs": "ok",
                    "liveKit": "configured" if edge_config(app).livekit_ws_url else "blocked",
                    "mediaPipeline": media_bridge(app).status()["state"],
                    "recorder": "configured",
                },
            },
        )

    @app.get("/api/v1/status")
    async def status(request: Request) -> JSONResponse:
        return ok_response(request, await status_aggregator(app).snapshot())

    @app.get("/api/v1/config")
    async def get_config(request: Request) -> JSONResponse:
        value = edge_config(app).public_dict()
        value["addressMode"] = "automatic" if app.state.robot_discovery_enabled else "test-explicit"
        value["network"] = robot_discovery(app).public_dict()
        return ok_response(request, value)

    @app.get("/api/v1/robots")
    async def get_robots(request: Request) -> JSONResponse:
        return ok_response(request, robot_discovery(app).public_dict())

    @app.post("/api/v1/robots/discover")
    async def discover_robots(request: Request) -> JSONResponse:
        if not app.state.robot_discovery_enabled:
            return ok_response(request, robot_discovery(app).public_dict())
        network = await robot_discovery(app).refresh()
        await robot_connections(app).reconcile(network)
        return ok_response(request, network)

    @app.put("/api/v1/robots/selection")
    async def select_robot(request: Request, payload: Any = Body(default=None)) -> JSONResponse:
        body = payload if isinstance(payload, dict) else {}
        hardware_id = str(body.get("hardwareId") or "").strip()
        if not hardware_id:
            raise EdgeApiError(
                "edge_robot_selection_invalid",
                "hardwareId is required",
                status_code=422,
            )
        try:
            network = await robot_discovery(app).select(hardware_id)
            await robot_connections(app).reconcile(network)
            return ok_response(request, network)
        except LookupError as exc:
            raise EdgeApiError(
                "edge_robot_selection_unavailable",
                str(exc),
                status_code=409,
                detail={"hardwareId": hardware_id},
            ) from exc

    @app.api_route(
        "/api/v1/robot/{target}/{path:path}",
        methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
    )
    async def robot_proxy(request: Request, target: str, path: str):
        return await proxy_robot_http(
            edge_config(app),
            request,
            target=target,
            path=path,
            connection_manager=robot_connections(app),
        )

    @app.websocket("/api/v1/robot/agent/{path:path}")
    async def robot_agent_websocket(websocket: WebSocket, path: str) -> None:
        await proxy_agent_websocket(edge_config(app), websocket, path=path)

    @app.post("/api/v1/livekit/token")
    async def livekit_token(request: Request, payload: Any = Body(default=None)) -> JSONResponse:
        current = edge_config(app)
        client_host = request.client.host if request.client is not None else ""
        client_ws_url = _livekit_ws_url_for_client(current.livekit_ws_url, client_host)
        body = payload if isinstance(payload, dict) else {}
        room = _clean_payload_string(body.get("room"), current.livekit_room)
        identity = _clean_payload_string(body.get("identity"), f"flutter-{uuid4().hex[:8]}")
        name = _clean_payload_string(body.get("name"), identity)
        token = create_livekit_room_token(
            api_key=current.livekit_api_key,
            api_secret=current.livekit_api_secret,
            room=room,
            identity=identity,
            name=name,
            ttl_seconds=current.token_ttl_seconds,
            can_publish=True,
            can_subscribe=True,
            can_publish_data=False,
            can_publish_sources=["microphone"],
        )
        logs(app).append(
            level="INFO",
            module="livekit",
            event="token_issued",
            message="LiveKit room token issued",
            request_id=request_id(request),
            detail={
                "room": room,
                "identity": identity,
                "endpointScope": "loopback" if client_ws_url != current.livekit_ws_url else "lan",
            },
        )
        return ok_response(
            request,
            {
                "url": client_ws_url,
                "room": room,
                "identity": identity,
                "token": token,
                "ttlSeconds": current.token_ttl_seconds,
            },
        )

    @app.post("/api/v1/livekit/rooms")
    async def livekit_room(request: Request, payload: Any = Body(default=None)) -> JSONResponse:
        current = edge_config(app)
        body = payload if isinstance(payload, dict) else {}
        room = _clean_payload_string(body.get("room"), current.livekit_room)
        result = await livekit_room(app).ensure_room(current, room=room)
        logs(app).append(
            level="INFO",
            module="livekit",
            event="room_prepared",
            message="LiveKit room prepared",
            request_id=request_id(request),
            detail={"room": room, "created": result.get("created", False)},
        )
        return ok_response(request, result)

    @app.get("/api/v1/media/status")
    async def media_status(request: Request) -> JSONResponse:
        snapshot = await status_aggregator(app).snapshot()
        return ok_response(request, snapshot["media"])

    @app.put("/api/v1/media/runtime")
    async def update_media_runtime(
        request: Request,
        payload: Any = Body(default=None),
    ) -> JSONResponse:
        body = payload if isinstance(payload, dict) else {}
        if not isinstance(body.get("captureEnabled"), bool):
            raise EdgeApiError(
                "edge_media_capture_enabled_required",
                "captureEnabled must be a boolean",
                status_code=400,
            )
        enabled = bool(body["captureEnabled"])
        current = edge_config(app)
        media_runtime(app).set_capture_enabled(enabled)
        media_bridge(app).set_capture_enabled(enabled)
        if not enabled:
            await media_bridge(app).force_stop()
            await daemon_media(app).release(current, "video")
        logs(app).append(
            level="INFO",
            module="media",
            event="media_capture_policy_updated",
            message="Edge live capture policy updated",
            request_id=request_id(request),
            detail={"captureEnabled": enabled},
        )
        snapshot = await status_aggregator(app).snapshot(force=True)
        return ok_response(request, snapshot["media"])

    @app.post("/api/v1/media/bridge/start")
    async def start_media_bridge(request: Request, payload: Any = Body(default=None)) -> JSONResponse:
        _require_network_binding_ready(app)
        current = edge_config(app)
        if not media_runtime(app).capture_enabled:
            raise EdgeApiError(
                "edge_media_capture_disabled",
                "Live capture is disabled by the Edge media master switch",
                status_code=409,
            )
        body = payload if isinstance(payload, dict) else {}
        source = _clean_bridge_source(body.get("source"), current.bridge_source)
        room = _clean_payload_string(body.get("room"), current.livekit_room)
        owner_id = _clean_payload_string(body.get("ownerId"), "")
        effective_owner_id = owner_id or f"edge-admin-{request_id(request)}"
        if not current.media_bridge_command:
            status = await media_bridge(app).start(current, source=source)
            return ok_response(request, status)
        await daemon_media(app).acquire(current, "video")
        bridge_env = {
            "REACHY_EDGE_BRIDGE_SOURCE": source,
            "REACHY_EDGE_LIVEKIT_ROOM": room,
            "REACHY_EDGE_LIVEKIT_WS_URL": current.livekit_ws_url,
            "REACHY_EDGE_OPERATOR_IDENTITY": effective_owner_id,
            "REACHY_EDGE_PUBLISHER_TRANSPORT": "livekit_native",
        }
        bridge_env["REACHY_EDGE_LIVEKIT_AUTH_TOKEN"] = create_livekit_room_token(
            api_key=current.livekit_api_key,
            api_secret=current.livekit_api_secret,
            room=room,
            identity=VOICE_GATEWAY_IDENTITY,
            name="Reachy Edge Media Gateway",
            ttl_seconds=current.token_ttl_seconds,
            can_publish=True,
            can_subscribe=True,
            can_publish_data=False,
            can_publish_sources=["camera", "microphone"],
        )
        try:
            status = await media_bridge(app).start_leased(
                current,
                source=source,
                room=room,
                owner_id=effective_owner_id,
                extra_env=bridge_env,
            )
        except Exception:
            await daemon_media(app).release(current, "video")
            raise
        try:
            snapshot = await status_aggregator(app).wait_video_live(timeout=10)
        except Exception:
            lease = status.get("lease") if isinstance(status, dict) else None
            if isinstance(lease, dict) and lease.get("id"):
                await media_bridge(app).release_lease(str(lease["id"]))
            else:
                await media_bridge(app).force_stop()
            await daemon_media(app).release(current, "video")
            raise
        # wait_video_live only returns after the LiveKit room API observes the
        # Edge participant and a non-muted video track.  Keep the bridge's
        # publication timestamp tied to that authoritative observation rather
        # than inferring success from local RTP counters.
        media_bridge(app).mark_livekit_track_published()
        status = {
            **media_bridge(app).status(),
            "ready": True,
            "serverState": snapshot["media"]["video"]["state"],
            **({"lease": status["lease"]} if status.get("lease") else {}),
        }
        if bluetooth(app).cached_status().get("running"):
            await media_bridge(app).send_control(
                "audio.suspend",
                payload={"reason": "bluetooth"},
                expected_states={"suspended"},
                timeout=1.0,
            )
            status = {**media_bridge(app).status(), **({"lease": status["lease"]} if status.get("lease") else {})}
        logs(app).append(
            level="INFO",
            module="media",
            event="media_bridge_start",
            message="Media bridge start requested",
            request_id=request_id(request),
            detail={
                **status,
                "publisherTransport": "livekit_native",
            },
        )
        return ok_response(request, status)

    @app.get("/api/v1/media/bridge/status")
    async def get_media_bridge_status(request: Request) -> JSONResponse:
        status = media_bridge(app).status()
        bridge_voice = status.get("voice") or {}
        ptt_state = dict(app.state.ptt)
        xmos_status = app.state.voice_diagnostics.get("xmosStatus") or {}
        echo_values = xmos_status.get("PP_ECHOONOFF") or []
        converged_values = xmos_status.get("AEC_AECCONVERGED") or []
        return ok_response(
            request,
            {
                **status,
                "mediaMode": _current_media_mode(app, bridge_status=status),
                "voice": {
                    **ptt_state,
                    **bridge_voice,
                    "state": str(ptt_state.get("state") or bridge_voice.get("state") or "idle"),
                    "owner": str(ptt_state.get("owner") or bridge_voice.get("owner") or ""),
                    "operationId": str(ptt_state.get("operationId") or ""),
                    "generation": int(ptt_state.get("generation") or 0),
                    "daemonQueueCleared": bool(ptt_state.get("daemonQueueCleared")),
                    "robotAudioSuppressed": bool(
                        ptt_state.get("robotAudioSuppressed")
                        or bridge_voice.get("robotAudioSuppressed")
                    ),
                    "xmosEchoEnabled": (
                        bool(echo_values[0]) if echo_values else None
                    ),
                    "xmosConverged": (
                        bool(converged_values[0]) if converged_values else None
                    ),
                    "xmosStatusSource": (
                        "official_daemon_parameter_api" if xmos_status else "unavailable"
                    ),
                    "xmosStatus": xmos_status,
                    "diagnosticSessionId": str(
                        app.state.voice_diagnostics.get("sessionId") or ""
                    ),
                },
            },
        )

    @app.put("/api/v1/media/audio/desktop-listen")
    async def set_media_desktop_listen(
        request: Request,
        payload: Any = Body(default=None),
    ) -> JSONResponse:
        body = payload if isinstance(payload, dict) else {}
        enabled = bool(body.get("enabled"))
        lease_id = _clean_payload_string(body.get("leaseId"), "")
        identity = _clean_payload_string(body.get("identity"), "")
        if not lease_id or not identity:
            raise EdgeApiError(
                "edge_media_audio_lease_identity_required",
                "leaseId and identity are required",
                status_code=400,
            )
        await media_bridge(app).validate_lease(lease_id, owner_id=identity)
        result = await media_bridge(app).send_control(
            "audio.listen.start" if enabled else "audio.listen.stop",
            expected_states={"starting", "listening", "idle"},
            timeout=3.0,
        )
        voice = media_bridge(app).status().get("voice") or {}
        return ok_response(
            request,
            {
                **voice,
                **result,
                "desiredEnabled": enabled,
                "playbackEnabled": bool(voice.get("desktopPlaybackEnabled")),
                "processingActive": bool(voice.get("robotAudioProcessingActive")),
                "robotTrackSid": str(voice.get("robotTrackSid") or ""),
                "revision": int(time.time_ns()),
            },
        )

    @app.post("/api/v1/media/voice/diagnostics/session/start")
    async def start_media_voice_diagnostics(
        request: Request,
        payload: Any = Body(default=None),
    ) -> JSONResponse:
        _require_local_diagnostics_request(request)
        body = payload if isinstance(payload, dict) else {}
        profile = _clean_payload_string(body.get("profile"), "baseline")
        capture_audio_evidence = bool(body.get("captureAudioEvidence", False))
        if profile != "baseline":
            raise EdgeApiError(
                "edge_media_voice_diagnostic_profile_invalid",
                "profile must be baseline; volatile XMOS tuning profiles are not supported",
                status_code=400,
            )
        lease_id = _clean_payload_string(body.get("leaseId"), "")
        identity = _clean_payload_string(body.get("identity"), "")
        if not lease_id or not identity:
            raise EdgeApiError(
                "edge_media_voice_lease_identity_required",
                "leaseId and identity are required",
                status_code=400,
            )
        await media_bridge(app).validate_lease(lease_id, owner_id=identity)
        async with app.state.voice_diagnostics_lock:
            if app.state.voice_diagnostics.get("active"):
                session = dict(app.state.voice_diagnostics)
                bridge_voice = media_bridge(app).status().get("voice") or {}
                same_session = (
                    session.get("profile") == profile
                    and session.get("leaseId") == lease_id
                    and session.get("identity") == identity
                )
                if same_session and bridge_voice.get("diagnosticsActive"):
                    return ok_response(
                        request,
                        {
                            **bridge_voice,
                            "profile": profile,
                            "reused": True,
                            "xmosStatus": session.get("xmosStatus") or {},
                            "sessionId": session.get("sessionId") or "",
                            "evidencePath": session.get("evidencePath") or "",
                            "captureAudioEvidence": bool(
                                session.get("captureAudioEvidence")
                            ),
                            "xmosSnapshotDurationMs": 0,
                        },
                    )
                if not bridge_voice.get("diagnosticsActive"):
                    # A timed-out client may leave only the HTTP-side marker
                    # behind. Clear that stale marker instead of permanently
                    # rejecting all later diagnostic attempts.
                    await _restore_xmos_diagnostic_snapshot(app)
                else:
                    raise EdgeApiError(
                        "edge_media_voice_diagnostics_active",
                        "A different voice diagnostic session is already active",
                        status_code=409,
                        detail={
                            "activeProfile": session.get("profile") or "",
                            "requestedProfile": profile,
                        },
                    )
            # Baseline diagnostics are read-only.  Independent official daemon
            # parameter reads run concurrently so the evidence describes the
            # real XMOS state without applying an experimental tuning profile.
            snapshot_started = time.monotonic()
            snapshot = await _snapshot_xmos_parameters(app)
            snapshot_duration_ms = round(
                (time.monotonic() - snapshot_started) * 1000
            )
            session_id = (
                f"echo-{time.strftime('%Y%m%d-%H%M%S')}-{uuid4().hex[:8]}"
            )
            evidence_dir = (
                FilePath(edge_config(app).media_root)
                / "diagnostics"
                / "echo"
                / session_id
            ).resolve()
            evidence_dir.mkdir(parents=True, exist_ok=True)
            session_event = {
                "event": "diagnostic_session_start",
                "timestamp": time.time(),
                "sessionId": session_id,
                "profile": "baseline",
                "captureAudioEvidence": capture_audio_evidence,
                "xmosStatus": snapshot,
                "service": SERVICE_NAME,
                "serviceVersion": __version__,
            }
            with (evidence_dir / "events.jsonl").open("a", encoding="utf-8") as stream:
                stream.write(json.dumps(session_event, separators=(",", ":")) + "\n")
            app.state.voice_diagnostics = {
                "active": True,
                "profile": profile,
                "sessionId": session_id,
                "leaseId": lease_id,
                "identity": identity,
                "snapshot": {},
                "xmosStatus": snapshot,
                "evidencePath": str(evidence_dir),
                "captureAudioEvidence": capture_audio_evidence,
                "startedAt": time.time(),
            }
            try:
                bridge_voice = await media_bridge(app).send_control(
                    "voice.diagnostics.start",
                    payload={
                        "sessionId": session_id,
                        "evidencePath": str(evidence_dir),
                        "captureAudioEvidence": capture_audio_evidence,
                    },
                    expected_states={"diagnostic_starting", "diagnostic_ready"},
                    timeout=3.0,
                )
            except Exception:
                await _restore_xmos_diagnostic_snapshot(app)
                raise
        return ok_response(
            request,
            {
                **bridge_voice,
                "profile": profile,
                "sessionId": session_id,
                "evidencePath": str(evidence_dir),
                "captureAudioEvidence": capture_audio_evidence,
                "xmosStatus": snapshot,
                "xmosSnapshotDurationMs": snapshot_duration_ms,
            },
        )

    @app.post("/api/v1/media/voice/diagnostics/echo-probe")
    async def start_media_voice_echo_probe(request: Request) -> JSONResponse:
        _require_local_diagnostics_request(request)
        session = dict(app.state.voice_diagnostics)
        if not session.get("active"):
            raise EdgeApiError(
                "edge_media_voice_diagnostics_not_active",
                "Start a baseline voice diagnostic session before the echo probe",
                status_code=409,
            )
        async with app.state.echo_probe_lock:
            current_task = app.state.echo_probe_task
            if current_task is not None and not current_task.done():
                return ok_response(
                    request,
                    {**app.state.echo_probe, "reused": True},
                    status_code=202,
                )
            operation_id = f"echo-probe-{uuid4().hex}"
            app.state.echo_probe = {
                "state": "running",
                "operationId": operation_id,
                "sessionId": str(session.get("sessionId") or ""),
                "result": {},
                "error": "",
            }
            app.state.echo_probe_task = asyncio.create_task(
                _run_echo_probe(app, operation_id),
                name=f"echo-probe-{operation_id}",
            )
        return ok_response(request, dict(app.state.echo_probe), status_code=202)

    @app.get("/api/v1/media/voice/diagnostics/echo-probe/{operation_id}")
    async def get_media_voice_echo_probe(
        request: Request,
        operation_id: str,
    ) -> JSONResponse:
        _require_local_diagnostics_request(request)
        status = dict(app.state.echo_probe)
        if operation_id != str(status.get("operationId") or ""):
            raise EdgeApiError(
                "edge_media_voice_echo_probe_not_found",
                "Echo probe operation was not found",
                status_code=404,
            )
        return ok_response(request, status)

    @app.post("/api/v1/media/voice/diagnostics/session/stop")
    async def stop_media_voice_diagnostics(request: Request) -> JSONResponse:
        _require_local_diagnostics_request(request)
        probe_task = app.state.echo_probe_task
        if probe_task is not None and not probe_task.done():
            probe_task.cancel()
            with suppress(asyncio.CancelledError):
                await probe_task
            app.state.echo_probe = {
                **app.state.echo_probe,
                "state": "fault",
                "error": "cancelled_by_diagnostic_stop",
            }
        cleanup = await _stop_ptt_for_media_transition(app)
        if cleanup.get("error"):
            raise EdgeApiError(
                "edge_media_voice_diagnostics_cleanup_failed",
                "Voice diagnostics remain suppressed because daemon cleanup failed",
                status_code=502,
                detail=cleanup,
            )
        bridge_voice: dict[str, Any] = {}
        if media_bridge(app).status().get("running"):
            bridge_voice = await media_bridge(app).send_control(
                "voice.diagnostics.stop",
                expected_states={"idle"},
                timeout=3.0,
            )
        restored = await _restore_xmos_diagnostic_snapshot(app)
        return ok_response(
            request,
            {
                **bridge_voice,
                # _stop_ptt_for_media_transition already performs the one
                # authoritative daemon queue clear.  Repeating it here made a
                # stop request take 5-8 seconds on the robot.
                "cleanup": cleanup,
                "xmosRestored": restored,
            },
        )

    @app.post("/api/v1/media/voice/ptt/start")
    async def start_media_voice_ptt(
        request: Request,
        payload: Any = Body(default=None),
    ) -> JSONResponse:
        if bluetooth(app).cached_status().get("running"):
            raise EdgeApiError(
                "edge_media_voice_bluetooth_exclusive_active",
                "PTT is unavailable while exclusive Bluetooth playback is active",
                status_code=409,
            )
        body = payload if isinstance(payload, dict) else {}
        lease_id = _clean_payload_string(body.get("leaseId"), "")
        identity = _clean_payload_string(body.get("identity"), "")
        if not lease_id or not identity:
            raise EdgeApiError(
                "edge_media_voice_lease_identity_required",
                "leaseId and identity are required",
                status_code=400,
            )
        await media_bridge(app).validate_lease(lease_id, owner_id=identity)
        bridge_status = media_bridge(app).status()
        voice = bridge_status.get("voice") or {}
        if not (
            voice.get("diagnosticsActive")
            and voice.get("operatorAudioLive")
            and voice.get("returnAudioReady")
            and voice.get("rtcConnected")
            and voice.get("operatorParticipantReady")
            and str(voice.get("trackSid") or "")
            and str(voice.get("gatewayParticipantSid") or "")
            and voice.get("transport") == "livekit_native_audio"
            and voice.get("receivePath") == "livekit_rtc_audio_stream"
            and not str(voice.get("fault") or "")
        ):
            raise EdgeApiError(
                "edge_media_voice_not_ready",
                "The diagnostic LiveKit RTC operator return path is not ready",
                status_code=409,
                detail=voice,
            )
        async with app.state.ptt_lock:
            requested_operation_id = _clean_payload_string(body.get("operationId"), "")
            owner = str(app.state.ptt.get("owner") or "")
            current_state = str(app.state.ptt.get("state") or "idle")
            current_operation_id = str(app.state.ptt.get("operationId") or "")
            if current_state == "active" and owner == identity and (
                not requested_operation_id
                or requested_operation_id == current_operation_id
            ):
                return ok_response(
                    request,
                    {
                        **app.state.ptt,
                        **(media_bridge(app).status().get("voice") or {}),
                        "reused": True,
                    },
                )
            if current_state != "idle":
                raise EdgeApiError(
                    "edge_media_voice_ptt_busy",
                    "PTT is not idle; resolve the active, draining, or fault state first",
                    status_code=409,
                    detail=dict(app.state.ptt),
                )
            if current_state == "active" and owner != identity:
                raise EdgeApiError(
                    "edge_media_voice_ptt_owned",
                    "PTT is already owned by another operator",
                    status_code=409,
                    detail={"owner": owner},
                )
            app.state.ptt_generation += 1
            generation = int(app.state.ptt_generation)
            ptt_operation_id = requested_operation_id or f"ptt-{uuid4().hex}"
            app.state.ptt = {
                "state": "preparing",
                "phase": "preparing",
                "operationId": ptt_operation_id,
                "generation": generation,
                "owner": identity,
                "leaseId": lease_id,
                "lastPacketAt": "",
                "daemonQueueCleared": False,
                "robotAudioSuppressed": True,
                "fault": "",
            }
            try:
                bridge_voice = await media_bridge(app).send_control(
                    "ptt.start",
                    payload={
                        "owner": identity,
                        "pttOperationId": ptt_operation_id,
                        "generation": generation,
                    },
                    expected_states={"active"},
                    timeout=2.5,
                )
            except Exception as exc:
                app.state.ptt = {
                    **app.state.ptt,
                    "state": "fault",
                    "phase": "fault",
                    "robotAudioSuppressed": True,
                    "fault": str(exc) or exc.__class__.__name__,
                    "lastPacketAt": "",
                }
                raise
            app.state.ptt = {
                "state": "active",
                "phase": "active",
                "operationId": ptt_operation_id,
                "generation": generation,
                "owner": identity,
                "leaseId": lease_id,
                "lastPacketAt": str(bridge_voice.get("lastPacketAt") or ""),
                "daemonQueueCleared": False,
                "robotAudioSuppressed": True,
                "fault": "",
            }
        return ok_response(
            request,
            {
                **app.state.ptt,
                **bridge_voice,
                "operationId": ptt_operation_id,
                "generation": generation,
                "daemonQueueCleared": False,
                "robotAudioSuppressed": True,
            },
        )

    @app.post("/api/v1/media/voice/ptt/stop")
    async def stop_media_voice_ptt(
        request: Request,
        payload: Any = Body(default=None),
    ) -> JSONResponse:
        body = payload if isinstance(payload, dict) else {}
        identity = _clean_payload_string(body.get("identity"), "")
        lease_id = _clean_payload_string(body.get("leaseId"), "")
        operation_id = _clean_payload_string(body.get("operationId"), "")
        generation = int(body.get("generation") or 0)
        if not identity or not lease_id or not operation_id or generation <= 0:
            raise EdgeApiError(
                "edge_media_voice_ptt_identity_required",
                "identity, leaseId, operationId and generation are required",
                status_code=400,
            )
        await media_bridge(app).validate_lease(lease_id, owner_id=identity)
        async with app.state.ptt_lock:
            if (
                app.state.ptt.get("state") == "idle"
                and app.state.ptt_last_completed_operation_id == operation_id
            ):
                return ok_response(
                    request,
                    {
                        **app.state.ptt,
                        "reused": True,
                        "performed": False,
                        "reason": "already_idle",
                    },
                )
            owner = str(app.state.ptt.get("owner") or "")
            if owner and owner != identity:
                raise EdgeApiError(
                    "edge_media_voice_identity_mismatch",
                    "Only the active PTT owner can stop this session",
                    status_code=403,
                )
            if (
                operation_id != str(app.state.ptt.get("operationId") or "")
                or generation != int(app.state.ptt.get("generation") or 0)
            ):
                raise EdgeApiError(
                    "edge_media_voice_ptt_stale_operation",
                    "The PTT stop belongs to an older operation",
                    status_code=409,
                    detail=dict(app.state.ptt),
                )
            app.state.ptt = {
                **app.state.ptt,
                "state": "draining",
                "phase": "draining",
                "daemonQueueCleared": False,
                "robotAudioSuppressed": True,
            }
            try:
                bridge_voice = await media_bridge(app).send_control(
                    "ptt.stop",
                    payload={
                        "pttOperationId": operation_id,
                        "generation": generation,
                    },
                    expected_states={"draining"},
                    timeout=2.5,
                )
                cleanup = await clear_daemon_incoming_audio(
                    edge_config(app),
                    connection_manager=robot_connections(app),
                )
                released_voice = await media_bridge(app).send_control(
                    "ptt.release",
                    payload={
                        "pttOperationId": operation_id,
                        "generation": generation,
                    },
                    expected_states={"idle"},
                    timeout=2.5,
                )
            except Exception as exc:
                app.state.ptt = {
                    **app.state.ptt,
                    "state": "fault",
                    "phase": "fault",
                    "daemonQueueCleared": False,
                    "robotAudioSuppressed": True,
                    "fault": str(exc) or exc.__class__.__name__,
                }
                raise
            app.state.ptt_last_completed_operation_id = operation_id
            app.state.ptt = {
                "state": "idle",
                "phase": "idle",
                "operationId": operation_id,
                "generation": generation,
                "owner": "",
                "leaseId": "",
                "lastPacketAt": "",
                "daemonQueueCleared": True,
                "robotAudioSuppressed": False,
                "fault": "",
            }
            return ok_response(
                request,
                {
                    **app.state.ptt,
                    **bridge_voice,
                    **released_voice,
                    "operationId": operation_id,
                    "generation": generation,
                    "daemonQueueCleared": True,
                    "performed": True,
                    "reason": "stopped",
                    "cleanup": cleanup,
                },
            )

    @app.post("/api/v1/media/bridge/lease/renew")
    async def renew_media_bridge_lease(
        request: Request,
        payload: Any = Body(default=None),
    ) -> JSONResponse:
        body = payload if isinstance(payload, dict) else {}
        lease_id = _clean_payload_string(body.get("leaseId"), "")
        if not lease_id:
            raise EdgeApiError(
                "edge_media_bridge_lease_id_required",
                "leaseId is required",
                status_code=400,
            )
        return ok_response(request, await media_bridge(app).renew_lease(lease_id))

    @app.post("/api/v1/media/bridge/stop")
    async def stop_media_bridge(
        request: Request,
        payload: Any = Body(default=None),
    ) -> JSONResponse:
        body = payload if isinstance(payload, dict) else {}
        lease_id = _clean_payload_string(body.get("leaseId"), "")
        bridge_voice = media_bridge(app).status().get("voice") or {}
        if bridge_voice.get("diagnosticsActive"):
            await _stop_ptt_for_media_transition(app)
            with suppress(Exception):
                await media_bridge(app).send_control(
                    "voice.diagnostics.stop",
                    expected_states={"idle"},
                    timeout=2.0,
                )
            await _restore_xmos_diagnostic_snapshot(app)
        if bridge_voice.get("desktopListenDesired"):
            with suppress(Exception):
                await media_bridge(app).send_control(
                    "audio.listen.stop",
                    expected_states={"idle"},
                    timeout=2.0,
                )
        status = (
            await media_bridge(app).release_lease(lease_id)
            if lease_id
            else await media_bridge(app).force_stop()
        )
        if not status.get("running") and not status.get("activeLeaseCount"):
            await daemon_media(app).release(edge_config(app), "video")
        logs(app).append(
            level="INFO",
            module="media",
            event="media_bridge_stop",
            message="Media bridge stop requested",
            request_id=request_id(request),
            detail=status,
        )
        return ok_response(request, status)

    @app.post("/api/v1/media/bluetooth/start")
    async def start_bluetooth_playback(
        request: Request,
        payload: Any = Body(default=None),
    ) -> JSONResponse:
        body = payload if isinstance(payload, dict) else {}
        address = _clean_payload_string(body.get("address"), "")
        current = edge_config(app)
        if recorder(app).state.running:
            raise EdgeApiError(
                "edge_bluetooth_waiting_for_recording",
                "Bluetooth exclusive mode waits until recording has stopped",
                status_code=409,
            )
        result = await _enter_bluetooth_mode(app, address=address)
        snapshot = await status_aggregator(app).snapshot(force=True)
        logs(app).append(
            level="INFO",
            module="bluetooth",
            event="bluetooth_playback_started",
            message="Bluetooth playback executor started through the Control Agent",
            request_id=request_id(request),
            detail={"address": address, "state": result.get("state")},
        )
        return ok_response(
            request,
            {
                "operationId": request_id(request),
                "bluetooth": result,
                "revision": snapshot["revision"],
            },
        )

    @app.post("/api/v1/media/bluetooth/stop")
    async def stop_bluetooth_playback(request: Request) -> JSONResponse:
        current = edge_config(app)
        result = await _exit_bluetooth_mode(app)
        snapshot = await status_aggregator(app).snapshot(force=True)
        logs(app).append(
            level="INFO",
            module="bluetooth",
            event="bluetooth_playback_stopped",
            message="Bluetooth playback executor stopped",
            request_id=request_id(request),
            detail={"state": result.get("state")},
        )
        return ok_response(
            request,
            {
                "operationId": request_id(request),
                "bluetooth": result,
                "revision": snapshot["revision"],
            },
        )

    @app.post("/api/v1/media/daemon/acquire")
    async def acquire_daemon_media(request: Request) -> JSONResponse:
        result = await daemon_media_action(edge_config(app), "acquire")
        logs(app).append(
            level="WARNING",
            module="media",
            event="daemon_media_acquired",
            message="Official daemon media was explicitly acquired",
            request_id=request_id(request),
            detail=result,
        )
        return ok_response(request, result)

    @app.post("/api/v1/media/daemon/release")
    async def release_daemon_media(request: Request) -> JSONResponse:
        active = {
            "video": bool(media_bridge(app).status().get("running")),
            "recording": bool(recorder(app).state.running),
        }
        if any(active.values()):
            raise EdgeApiError(
                "edge_daemon_media_release_conflict",
                "Daemon media cannot be released while media consumers are active",
                status_code=409,
                detail={"activeConsumers": active},
            )
        result = await daemon_media_action(edge_config(app), "release")
        logs(app).append(
            level="WARNING",
            module="media",
            event="daemon_media_released",
            message="Official daemon media was explicitly released",
            request_id=request_id(request),
            detail=result,
        )
        return ok_response(request, result)

    @app.post("/api/v1/audio/test-sound")
    async def test_robot_sound(request: Request) -> JSONResponse:
        current = edge_config(app)
        await daemon_media(app).acquire(current, "audio_test")
        try:
            result = await play_daemon_test_sound(current)
        finally:
            await daemon_media(app).release(current, "audio_test")
        logs(app).append(
            level="INFO",
            module="audio",
            event="official_test_sound_played",
            message="Official daemon test sound completed",
            request_id=request_id(request),
            detail={"status": result.get("status")},
        )
        return ok_response(request, result)

    @app.get("/api/v1/media/library/status")
    async def media_library_status(request: Request) -> JSONResponse:
        return ok_response(request, media_root_status(edge_config(app)))

    @app.get("/api/v1/media/library/files")
    async def get_media_library_files(
        request: Request,
        limit: int = Query(default=100),
    ) -> JSONResponse:
        if limit < 1 or limit > 1000:
            raise EdgeApiError(
                "edge_media_files_limit_out_of_range",
                "limit must be between 1 and 1000",
                status_code=400,
                detail={"limit": limit, "minimum": 1, "maximum": 1000},
            )
        return ok_response(request, media_library_files(edge_config(app), limit=limit))

    @app.post("/api/v1/media/library/files/{file_id}/archive")
    async def archive_media_library_file(
        request: Request,
        file_id: str = Path(...),
    ) -> JSONResponse:
        result = archive_media_file(edge_config(app), file_id)
        logs(app).append(
            level="INFO",
            module="media",
            event="media_file_archived",
            message="Media file archived",
            request_id=request_id(request),
            detail=result,
        )
        return ok_response(request, result)

    @app.delete("/api/v1/media/library/files/{file_id}")
    async def delete_media_library_file(
        request: Request,
        file_id: str = Path(...),
    ) -> JSONResponse:
        result = delete_media_file(edge_config(app), file_id)
        logs(app).append(
            level="INFO",
            module="media",
            event="media_file_deleted",
            message="Media file deleted",
            request_id=request_id(request),
            detail=result,
        )
        return ok_response(request, result)

    @app.post("/api/v1/media/screenshots")
    async def take_screenshot(request: Request) -> JSONResponse:
        snapshot = await status_aggregator(app).snapshot()
        bridge = media_bridge(app).status()
        livekit = snapshot.get("media", {}).get("liveKit", {})
        if not (
            bridge.get("ready")
            and livekit.get("edgeParticipantPresent")
            and livekit.get("videoTrackPresent")
        ):
            raise EdgeApiError(
                "edge_media_video_not_live_for_screenshot",
                "A validated LiveKit robot video track is required before taking a screenshot",
                status_code=409,
                detail={"bridge": bridge, "liveKit": livekit},
            )
        result = capture_screenshot(
            edge_config(app),
            bridge_status=bridge,
        )
        logs(app).append(
            level="INFO",
            module="media",
            event="screenshot_captured",
            message="Screenshot captured from latest decoded frame",
            request_id=request_id(request),
            detail=result,
        )
        return ok_response(request, result)

    @app.get("/api/v1/media/recordings/status")
    async def recording_status(request: Request) -> JSONResponse:
        try:
            result = await recorder(app).reconcile(edge_config(app))
        except MediaServiceError as exc:
            result = {
                **recorder(app).state.status(),
                "reconciliationError": {
                    "code": exc.code,
                    "message": exc.message,
                },
            }
        return ok_response(request, result)

    @app.post("/api/v1/media/recordings/start")
    async def start_recording(request: Request, payload: Any = Body(default=None)) -> JSONResponse:
        _require_network_binding_ready(app)
        if bluetooth(app).cached_status().get("running"):
            raise EdgeApiError(
                "bluetooth_audio_active",
                "Recording cannot start while Bluetooth audio is active",
                status_code=409,
            )
        body = payload if isinstance(payload, dict) else {}
        room = _clean_payload_string(body.get("room"), edge_config(app).livekit_room)
        bridge = media_bridge(app).status()
        if not bridge.get("ready") or bridge.get("room") != room:
            raise EdgeApiError(
                "edge_media_bridge_not_ready_for_recording",
                "A validated live video track in the target room is required before recording",
                status_code=409,
                detail={
                    "room": room,
                    "bridgeRoom": bridge.get("room"),
                    "running": bool(bridge.get("running")),
                    "ready": bool(bridge.get("ready")),
                    "contentState": bridge.get("contentState"),
                },
            )
        result = await recorder(app).start(edge_config(app), room=room)
        logs(app).append(
            level="INFO",
            module="media",
            event="recording_started",
            message="Edge GStreamer recording received its first encoded sample",
            request_id=request_id(request),
            detail=result,
        )
        return ok_response(request, result)

    @app.post("/api/v1/media/recordings/stop")
    async def stop_recording(request: Request) -> JSONResponse:
        result = await recorder(app).stop(edge_config(app))
        logs(app).append(
            level="INFO",
            module="media",
            event="recording_stopped",
            message="Edge GStreamer recording is finalizing",
            request_id=request_id(request),
            detail=result,
        )
        return ok_response(request, result)

    @app.get("/api/v1/logs")
    async def get_logs(
        request: Request,
        limit: int = Query(default=50),
        level: str | None = Query(default=None),
    ) -> JSONResponse:
        if limit < 1 or limit > 1000:
            raise EdgeApiError(
                "edge_logs_limit_out_of_range",
                "limit must be between 1 and 1000",
                status_code=400,
                detail={"limit": limit, "minimum": 1, "maximum": 1000},
            )
        return ok_response(
            request,
            {
                "events": logs(app).recent(limit=limit, level=level),
                "retentionLimit": edge_config(app).log_retention_limit,
            },
        )

    return app


async def _media_bridge_lease_reaper(app: FastAPI) -> None:
    while True:
        await asyncio.sleep(edge_config(app).bridge_lease_reap_interval_seconds)
        result = await media_bridge(app).reap_expired_leases()
        if result.get("expiredLeaseCount"):
            logs(app).append(
                level="INFO",
                module="media",
                event="media_bridge_lease_expired",
                message="Expired media bridge leases were reaped",
                detail={
                    "expiredLeaseCount": result.get("expiredLeaseCount"),
                    "activeLeaseCount": result.get("activeLeaseCount"),
                    "stopped": result.get("stopped"),
                },
            )
        if result.get("stopped") and not result.get("activeLeaseCount"):
            with suppress(Exception):
                await daemon_media(app).release(edge_config(app), "video")


async def _bluetooth_transport_watcher(app: FastAPI) -> None:
    while True:
        await asyncio.sleep(0.25)
        status = bluetooth(app).cached_status()
        transport_state = str(status.get("transportState") or "idle")
        running = bool(status.get("running") or status.get("requested"))
        if transport_state in {"pending", "active"} and not running:
            if recorder(app).state.running:
                app.state.bluetooth_waiting_recording = True
                continue
            app.state.bluetooth_waiting_recording = False
            device = status.get("device") if isinstance(status.get("device"), dict) else {}
            address = str(device.get("address") or status.get("address") or "")
            if address:
                try:
                    await _enter_bluetooth_mode(app, address=address)
                except Exception as exc:  # noqa: BLE001 - surfaced through status/logs
                    logs(app).append(
                        level="ERROR",
                        module="bluetooth",
                        event="bluetooth_auto_start_failed",
                        message="Bluetooth streaming transport could not enter exclusive playback",
                        detail={"address": address, "error": str(exc)},
                    )
            continue
        if not running:
            app.state.bluetooth_idle_since = 0.0
            continue
        if transport_state == "active":
            app.state.bluetooth_idle_since = 0.0
            continue
        if transport_state != "idle":
            continue
        if not app.state.bluetooth_idle_since:
            app.state.bluetooth_idle_since = time.monotonic()
            continue
        if time.monotonic() - app.state.bluetooth_idle_since >= 5.0:
            try:
                await _exit_bluetooth_mode(app)
            except Exception as exc:  # noqa: BLE001 - surfaced through status/logs
                logs(app).append(
                    level="ERROR",
                    module="bluetooth",
                    event="bluetooth_auto_stop_failed",
                    message="Bluetooth idle transport could not leave exclusive playback",
                    detail={"error": str(exc)},
                )


async def _run_echo_probe(app: FastAPI, operation_id: str) -> None:
    try:
        result = await media_bridge(app).send_control(
            "echo.probe.start",
            expected_states={"complete"},
            # The nominal signal is 13 seconds, but the GLib timer is allowed
            # to slip under concurrent 720p decode/encode load.  Keep the
            # asynchronous API truthful instead of faulting just before the
            # bridge publishes its completed evidence report.
            timeout=35.0,
            operation_id=operation_id,
        )
        app.state.echo_probe = {
            "state": "complete",
            "operationId": operation_id,
            "sessionId": str(
                app.state.voice_diagnostics.get("sessionId") or ""
            ),
            "result": result,
            "error": "",
        }
        app.state.voice_diagnostics["captureAudioEvidence"] = False
    except asyncio.CancelledError:
        raise
    except Exception as exc:  # noqa: BLE001 - retained as explicit diagnosis
        app.state.echo_probe = {
            **app.state.echo_probe,
            "state": "fault",
            "error": str(exc) or exc.__class__.__name__,
        }


async def _stop_ptt_for_media_transition(app: FastAPI) -> dict[str, Any]:
    async with app.state.ptt_lock:
        current = dict(app.state.ptt)
        state = str(current.get("state") or "idle")
        operation_id = str(current.get("operationId") or "")
        generation = int(current.get("generation") or 0)
        bridge_running = bool(media_bridge(app).status().get("running"))
        has_operation = bool(operation_id and generation > 0)
        has_active_operation = has_operation and state in {"preparing", "active"}
        if not has_active_operation:
            return {
                "action": "clear_incoming_audio",
                "performed": False,
                "reason": "already_idle",
            }
        if bridge_running and has_active_operation and state in {"preparing", "active"}:
            with suppress(Exception):
                await media_bridge(app).send_control(
                    "ptt.stop",
                    payload={
                        "pttOperationId": operation_id,
                        "generation": generation,
                    },
                    expected_states={"draining"},
                    timeout=1.0,
                )
        app.state.ptt = {
            **current,
            "state": "draining" if has_active_operation else "idle",
            "phase": "draining" if has_active_operation else "idle",
            "robotAudioSuppressed": has_active_operation,
            "daemonQueueCleared": False,
        }
        try:
            cleanup = await clear_daemon_incoming_audio(
                edge_config(app),
                connection_manager=robot_connections(app),
            )
            if bridge_running and has_active_operation:
                await media_bridge(app).send_control(
                    "ptt.release",
                    payload={
                        "pttOperationId": operation_id,
                        "generation": generation,
                    },
                    expected_states={"idle"},
                    timeout=1.0,
                )
        except Exception as exc:  # noqa: BLE001 - safe failure stays suppressed
            app.state.ptt = {
                **app.state.ptt,
                "state": "fault",
                "phase": "fault",
                "robotAudioSuppressed": has_active_operation,
                "fault": str(exc) or exc.__class__.__name__,
            }
            return {
                "action": "clear_incoming_audio",
                "performed": False,
                "error": str(exc) or exc.__class__.__name__,
            }
        if has_active_operation:
            app.state.ptt_last_completed_operation_id = operation_id
        app.state.ptt = {
            "state": "idle",
            "phase": "idle",
            "operationId": operation_id,
            "generation": generation,
            "owner": "",
            "leaseId": "",
            "lastPacketAt": "",
            "daemonQueueCleared": True,
            "robotAudioSuppressed": False,
            "fault": "",
        }
        return {**cleanup, "performed": True, "reason": "stopped"}


def _require_local_diagnostics_request(request: Request) -> None:
    host = request.client.host if request.client is not None else ""
    if host not in {"127.0.0.1", "::1", "localhost", "testclient"}:
        raise EdgeApiError(
            "edge_media_voice_diagnostics_local_only",
            "Voice diagnostics are restricted to the local Windows application",
            status_code=403,
            detail={"clientHost": host},
        )


def _xmos_parameter_values(payload: dict[str, Any], name: str) -> list[Any]:
    values = payload.get("values")
    if not isinstance(values, list):
        value = payload.get("value")
        values = value if isinstance(value, list) else [value] if value is not None else []
    if not values:
        raise EdgeApiError(
            "edge_media_voice_xmos_snapshot_invalid",
            f"XMOS parameter {name} did not expose restorable values",
            status_code=502,
            detail={"parameter": name, "payload": payload},
        )
    return list(values)


async def _snapshot_xmos_parameters(app: FastAPI) -> dict[str, list[Any]]:
    names = tuple(XMOS_DIAGNOSTIC_PARAMETERS)
    # Parameter reads are independent.  Fetch them concurrently so the
    # official Conversation A/B profile pays one robot round trip rather than
    # eleven.  asyncio.gather preserves the input order for deterministic
    # snapshots and restore payloads.
    payloads = await asyncio.gather(
        *(
            get_daemon_audio_parameter(edge_config(app), name)
            for name in names
        )
    )
    return {
        name: _xmos_parameter_values(payload, name)
        for name, payload in zip(names, payloads, strict=True)
    }


async def _restore_xmos_diagnostic_snapshot(app: FastAPI) -> bool:
    session = dict(app.state.voice_diagnostics)
    if not session.get("active"):
        return False
    app.state.voice_diagnostics = {
        "active": False,
        "profile": "",
        "sessionId": "",
        "leaseId": "",
        "identity": "",
        "snapshot": {},
        "xmosStatus": {},
        "evidencePath": "",
        "captureAudioEvidence": False,
        "startedAt": "",
    }
    return False


async def _enter_bluetooth_mode(app: FastAPI, *, address: str) -> dict[str, Any]:
    async with app.state.bluetooth_transition_lock:
        if recorder(app).state.running:
            raise EdgeApiError(
                "edge_bluetooth_waiting_for_recording",
                "Bluetooth exclusive mode waits until recording has stopped",
                status_code=409,
            )
        current_status = bluetooth(app).cached_status()
        if current_status.get("running") or current_status.get("requested"):
            return current_status
        bluetooth(app).mark_state("bluetooth_switching", address=address, requested=True)
        await _stop_ptt_for_media_transition(app)
        bridge_running = bool(media_bridge(app).status().get("running"))
        if bridge_running:
            await media_bridge(app).send_control(
                "audio.suspend",
                payload={"reason": "bluetooth"},
                expected_states={"suspended"},
                timeout=1.0,
            )
        try:
            result = await bluetooth(app).start(edge_config(app), address=address)
        except Exception:
            if bridge_running:
                with suppress(Exception):
                    await media_bridge(app).send_control(
                        "audio.resume",
                        expected_states={"idle"},
                        timeout=1.0,
                    )
            bluetooth(app).mark_state("faulted", running=False, requested=False)
            raise
        app.state.bluetooth_idle_since = 0.0
        return result


async def _exit_bluetooth_mode(app: FastAPI) -> dict[str, Any]:
    async with app.state.bluetooth_transition_lock:
        result = await bluetooth(app).stop(edge_config(app))
        app.state.bluetooth_idle_since = 0.0
        resumed = False
        if media_bridge(app).status().get("running"):
            await media_bridge(app).send_control(
                "audio.resume",
                expected_states={"idle"},
                timeout=1.0,
            )
            resumed = True
        bluetooth(app).mark_state("connected", running=False, requested=False)
        return {**result, "audioResumed": resumed}


def ok_response(request: Request, data: Any, *, status_code: int = 200) -> JSONResponse:
    return JSONResponse(
        status_code=status_code,
        content={
            "ok": True,
            "request_id": request_id(request),
            "data": data,
            "error": None,
        },
    )


def error_response(
    request: Request,
    *,
    code: str,
    message: str,
    status_code: int,
    detail: Any | None = None,
) -> JSONResponse:
    logs(request.app).append(
        level="ERROR" if status_code >= 500 else "WARNING",
        module="edge",
        event="request_failed",
        message=message,
        request_id=request_id(request),
        error_code=code,
        detail=detail,
    )
    return JSONResponse(
        status_code=status_code,
        content={
            "ok": False,
            "request_id": request_id(request),
            "data": None,
            "error": {
                "code": code,
                "message": message,
                "detail": detail,
            },
        },
    )


def edge_config(app: FastAPI) -> EdgeBackendConfig:
    if app.state.robot_discovery_enabled:
        return robot_discovery(app).effective_config
    return app.state.edge_config


def robot_discovery(app: FastAPI) -> RobotDiscoveryResolver:
    return app.state.robot_discovery


def robot_connections(app: FastAPI) -> RobotConnectionManager:
    return app.state.robot_connections


def logs(app: FastAPI) -> InMemoryLogStore:
    return app.state.log_store


def media_bridge(app: FastAPI) -> ExternalProcessBridge:
    return app.state.media_bridge


def recorder(app: FastAPI) -> EdgeBridgeRecorder:
    return app.state.recorder


def livekit_room(app: FastAPI) -> NativeLiveKitRoomOrchestrator:
    return app.state.livekit_room


def bluetooth(app: FastAPI) -> BluetoothOrchestrator:
    return app.state.bluetooth


def _require_network_binding_ready(app: FastAPI) -> None:
    if not app.state.robot_discovery_enabled:
        return
    network = robot_discovery(app).public_dict()
    state = str(network.get("rebindState") or "")
    if state == "ready":
        return
    raise EdgeApiError(
        "edge_network_rebind_required",
        "The current LAN address has not been applied to the media backend",
        status_code=409,
        detail={
            "rebindState": state,
            "error": network.get("rebindError"),
            "localIpv4": network.get("localIpv4"),
        },
    )


async def _robot_discovery_watcher(app: FastAPI) -> None:
    last_full_validation = time.monotonic()
    while True:
        before = robot_discovery(app).public_dict()
        service_event = await app.state.robot_discovery_events.wait(5.0)
        after = await robot_discovery(app).refresh_route()
        if service_event or time.monotonic() - last_full_validation >= 30.0:
            after = await robot_discovery(app).refresh(timeout=1.5)
            last_full_validation = time.monotonic()
        await robot_connections(app).reconcile(after)
        if after.get("fingerprint") != before.get("fingerprint"):
            logs(app).append(
                level="INFO" if after.get("fingerprint") else "WARNING",
                module="network",
                event="robot_route_changed",
                message="Reachy Mini discovery or route selection changed",
                detail={"before": before, "after": after},
            )
        await _reconcile_network_binding(app, after)


async def _reconcile_network_binding(app: FastAPI, network: dict[str, Any]) -> None:
    fingerprint = str(network.get("fingerprint") or "")
    local_ipv4 = str(network.get("localIpv4") or "")
    if not fingerprint or not local_ipv4:
        robot_discovery(app).set_rebind_state("blocked")
        return
    state_path = FilePath(app.state.base_edge_config.runtime_state_path).with_name(
        "network-binding.json"
    )
    applied = ""
    try:
        import json

        applied = str(json.loads(state_path.read_text(encoding="utf-8")).get("fingerprint") or "")
    except (FileNotFoundError, OSError, ValueError, TypeError):
        pass
    if applied == fingerprint:
        robot_discovery(app).set_rebind_state("ready")
        return
    bridge_active = bool(media_bridge(app).status().get("running"))
    recording_active = bool(recorder(app).state.running)
    if bridge_active or recording_active:
        robot_discovery(app).set_rebind_state(
            "network_rebind_pending",
            "Live media or recording must stop before the network binding can be rebuilt.",
        )
        return
    robot_discovery(app).set_rebind_state("reconciling")
    try:
        # Native LiveKit is loopback-only and has no LAN address to rebuild.
        # Once active media is idle, record the new robot route fingerprint;
        # the next bridge acquisition creates RTC/Daemon connections from it.
        state_path.parent.mkdir(parents=True, exist_ok=True)
        state_path.write_text(
            json.dumps(
                {
                    "fingerprint": fingerprint,
                    "localIpv4": local_ipv4,
                    "hardwareId": network.get("selectedHardwareId"),
                    "robotIpv4": network.get("robotIpv4"),
                    "updatedAt": time.time(),
                },
                indent=2,
            ),
            encoding="utf-8",
        )
        robot_discovery(app).set_rebind_state("ready")
    except Exception as exc:  # hard, observable failure; no alternate media path
        robot_discovery(app).set_rebind_state("failed", str(exc))
        logs(app).append(
            level="ERROR",
            module="network",
            event="network_rebind_failed",
            message="Native media network fingerprint could not be persisted",
            detail={"localIpv4": local_ipv4, "error": str(exc)},
        )


def _current_media_mode(
    app: FastAPI,
    *,
    bridge_status: dict[str, Any] | None = None,
) -> str:
    current_bridge = bridge_status or media_bridge(app).status()
    current_bluetooth = bluetooth(app).cached_status()
    bluetooth_state = str(current_bluetooth.get("state") or "")
    if current_bluetooth.get("running"):
        return "video_bluetooth" if current_bridge.get("running") else "bluetooth"
    if bluetooth_state in {"bluetooth_switching", "video_restoring"}:
        return bluetooth_state
    if current_bluetooth.get("requested"):
        return "video_bluetooth" if current_bridge.get("running") else "bluetooth"
    if recorder(app).state.running:
        return "recording"
    if bluetooth_state == "faulted" or current_bridge.get("lastError"):
        return "faulted"
    if current_bridge.get("running"):
        return "video"
    return "idle"


def daemon_media(app: FastAPI) -> DaemonMediaCoordinator:
    return app.state.daemon_media


def media_runtime(app: FastAPI) -> MediaRuntimePolicyStore:
    return app.state.media_runtime


def status_aggregator(app: FastAPI) -> StatusAggregator:
    return app.state.status_aggregator


def livekit_status(config: EdgeBackendConfig) -> dict[str, Any]:
    return {
        "url": config.livekit_ws_url,
        "apiUrl": config.livekit_api_url,
        "room": config.livekit_room,
        "apiKey": config.livekit_api_key,
        "apiSecretConfigured": bool(config.livekit_api_secret),
        "tokenTtlSeconds": config.token_ttl_seconds,
    }


def uptime_seconds(app: FastAPI) -> int:
    return max(0, int(time.time() - float(app.state.started_at)))


def request_id(request: Request) -> str:
    value = getattr(request.state, "request_id", "")
    if isinstance(value, str) and value:
        return value
    return uuid4().hex


def _clean_payload_string(value: Any, default: str) -> str:
    if value is None:
        return default
    cleaned = str(value).strip()
    return cleaned or default


def _clean_payload_bool(value: Any, default: bool) -> bool:
    if isinstance(value, bool):
        return value
    if isinstance(value, str):
        normalized = value.strip().lower()
        if normalized in {"true", "1", "yes", "on"}:
            return True
        if normalized in {"false", "0", "no", "off"}:
            return False
    return default


def _clean_bridge_source(value: Any, default: str) -> str:
    source = _clean_payload_string(value, default).lower()
    if source not in ALLOWED_BRIDGE_SOURCES:
        raise EdgeApiError(
            "edge_media_bridge_source_invalid",
            "Bridge source must be daemon",
            status_code=400,
            detail={"source": source, "allowed": sorted(ALLOWED_BRIDGE_SOURCES)},
        )
    return source


def _request_id_from_header(request: Request) -> str:
    value = request.headers.get("X-Request-ID", "").strip()
    if 1 <= len(value) <= 128:
        return value
    return uuid4().hex


def main() -> None:
    config = EdgeBackendConfig.load()
    identity_path = os.environ.get(
        "REACHY_EDGE_RUNTIME_IDENTITY_PATH",
        str(FilePath(config.runtime_state_path).with_name("edge-runtime.json")),
    )
    cleaned = cleanup_stale_edge_runtime(
        identity_path,
        working_directory=FilePath.cwd(),
        bind_port=config.bind_port,
    )
    if cleaned:
        print(
            f"Cleaned verified stale Windows Edge runtime processes: {cleaned}",
            file=sys.stderr,
            flush=True,
        )
    with SingleInstanceLock("ReachyMiniEdgeBackend"), RuntimeIdentityFile(
        identity_path,
        bind_host=config.bind_host,
        bind_port=config.bind_port,
    ):
        uvicorn.run(
            "windows_edge_backend.app:create_app",
            factory=True,
            host=config.bind_host,
            port=config.bind_port,
            log_level=config.log_level.lower(),
            access_log=False,
        )
