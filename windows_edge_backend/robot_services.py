from __future__ import annotations

import asyncio
import contextlib
import time
from datetime import UTC, datetime
from typing import Any, Callable

import httpx
from fastapi import Request, WebSocket, WebSocketDisconnect
from fastapi.responses import Response
from websockets.asyncio.client import connect as websocket_connect
from websockets.exceptions import ConnectionClosed

from .config import EdgeBackendConfig
from .media_services import MediaServiceError


def robot_target_base(config: EdgeBackendConfig, target: str) -> str:
    if target == "agent":
        return config.machine_agent_url
    if target == "daemon":
        return config.robot_daemon_url
    raise MediaServiceError(
        "edge_robot_proxy_target_invalid",
        "Robot proxy target is invalid",
        status_code=404,
        detail={"target": target},
    )


async def proxy_robot_http(
    config: EdgeBackendConfig,
    request: Request,
    *,
    target: str,
    path: str,
    client: httpx.AsyncClient | None = None,
    connection_manager: RobotConnectionManager | None = None,
) -> Response:
    base = robot_target_base(config, target)
    url = f"{base}/{path.lstrip('/')}"
    if request.url.query:
        url = f"{url}?{request.url.query}"
    body = await request.body()
    headers = {
        key: value
        for key, value in request.headers.items()
        if key.lower() in {"accept", "content-type", "if-none-match", "range"}
    }
    owns_client = connection_manager is None and client is None
    active_client = (
        connection_manager.client(target)
        if connection_manager is not None
        else client or create_robot_http_client(config, timeout=30.0)
    )
    try:
        try:
            upstream = await active_client.request(
                request.method,
                url,
                content=body or None,
                headers=headers,
            )
            if connection_manager is not None:
                await connection_manager.mark_success(target)
        finally:
            if owns_client:
                await active_client.aclose()
    except httpx.HTTPError as exc:
        if connection_manager is not None:
            await connection_manager.invalidate(target, exc, client=active_client)
        raise MediaServiceError(
            "edge_robot_proxy_unavailable",
            f"Robot {target} endpoint is unavailable",
            status_code=502,
            detail={"target": target, "path": path, "error": str(exc)},
        ) from exc
    response_headers = {}
    for name in ("content-type", "content-length", "etag", "last-modified", "content-range"):
        value = upstream.headers.get(name)
        if value:
            response_headers[name] = value
    return Response(
        content=upstream.content,
        status_code=upstream.status_code,
        headers=response_headers,
    )


async def proxy_agent_websocket(
    config: EdgeBackendConfig,
    websocket: WebSocket,
    *,
    path: str,
) -> None:
    base = httpx.URL(config.machine_agent_url)
    scheme = "wss" if base.scheme == "https" else "ws"
    query = websocket.url.query
    upstream_url = f"{scheme}://{base.host}:{base.port or 8044}/{path.lstrip('/')}"
    if query:
        upstream_url = f"{upstream_url}?{query}"
    await websocket.accept()
    try:
        async with websocket_connect(upstream_url, open_timeout=5, close_timeout=2) as upstream:
            async def client_to_upstream() -> None:
                while True:
                    message = await websocket.receive()
                    if message.get("type") == "websocket.disconnect":
                        return
                    if message.get("text") is not None:
                        await upstream.send(message["text"])
                    elif message.get("bytes") is not None:
                        await upstream.send(message["bytes"])

            async def upstream_to_client() -> None:
                async for message in upstream:
                    if isinstance(message, bytes):
                        await websocket.send_bytes(message)
                    else:
                        await websocket.send_text(message)

            tasks = [asyncio.create_task(client_to_upstream()), asyncio.create_task(upstream_to_client())]
            done, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in pending:
                task.cancel()
            for task in done:
                task.result()
    except (WebSocketDisconnect, ConnectionClosed, OSError, asyncio.CancelledError):
        return
    finally:
        with contextlib.suppress(Exception):
            await websocket.close()


class BluetoothOrchestrator:
    def __init__(self) -> None:
        self._status: dict[str, Any] = _idle_bluetooth_status()

    def cached_status(self) -> dict[str, Any]:
        return dict(self._status)

    def mark_state(self, state: str, **detail: Any) -> dict[str, Any]:
        self._status = {
            **self._status,
            **detail,
            "state": state,
            "observedAt": time.time(),
        }
        return dict(self._status)

    async def start(self, config: EdgeBackendConfig, *, address: str) -> dict[str, Any]:
        normalized = address.strip().upper()
        if not normalized:
            raise MediaServiceError(
                "edge_bluetooth_address_required",
                "A Bluetooth device address is required",
                status_code=400,
            )
        url = f"{config.machine_agent_url}/api/v2/audio/bluetooth-exclusive/start"
        try:
            async with create_robot_http_client(config, timeout=10) as client:
                response = await client.post(url, json={"address": normalized})
                response.raise_for_status()
                payload = _unwrap_envelope(response.json())
        except (httpx.HTTPError, ValueError) as exc:
            raise MediaServiceError(
                "edge_bluetooth_player_start_failed",
                "Control Agent could not start the exclusive BlueALSA player",
                status_code=502,
                detail={"url": url, "error": str(exc) or exc.__class__.__name__},
            ) from exc
        self._status = {
            **_idle_bluetooth_status(),
            **(payload if isinstance(payload, dict) else {}),
            "address": normalized,
            "requested": True,
            "running": True,
            "state": "bluetooth",
            "observedAt": time.time(),
        }
        return dict(self._status)

    async def stop(self, config: EdgeBackendConfig) -> dict[str, Any]:
        address = str(self._status.get("address") or "")
        if address:
            url = f"{config.machine_agent_url}/api/v2/audio/bluetooth-exclusive/stop"
            try:
                async with create_robot_http_client(config, timeout=10) as client:
                    response = await client.post(url, json={"address": address})
                    response.raise_for_status()
            except httpx.HTTPError as exc:
                raise MediaServiceError(
                    "edge_bluetooth_player_stop_failed",
                    "Control Agent could not stop the exclusive BlueALSA player",
                    status_code=502,
                    detail={"url": url, "error": str(exc)},
                ) from exc
        self._status = {
            **self._status,
            "requested": False,
            "running": False,
            "stopped": True,
            "state": "connected" if self._status.get("connected") else "idle",
            "observedAt": time.time(),
        }
        return dict(self._status)

    async def refresh(
        self,
        config: EdgeBackendConfig,
        *,
        client: httpx.AsyncClient | None = None,
    ) -> dict[str, Any]:
        owns_client = client is None
        active_client = client or create_robot_http_client(config)
        try:
            connection = await _probe_json(
                f"{config.machine_agent_url}/api/v2/bluetooth/status",
                timeout_ms=config.status_probe_timeout_ms,
                client=active_client,
            )
        finally:
            if owns_client:
                await active_client.aclose()
        controller = _unwrap_envelope(connection.get("payload"))
        if not isinstance(controller, dict):
            controller = {}
        connected = _connected_device(connection)
        exclusive = controller.get("exclusivePlayer")
        exclusive_reported = isinstance(exclusive, dict)
        if not exclusive_reported:
            exclusive = {}
        exclusive_running = bool(exclusive.get("running"))
        cached_running = bool(self._status.get("running"))
        running = exclusive_running if exclusive_reported else cached_running
        controller_status = {
            "controller": controller,
            "connected": connected is not None,
            "device": connected,
            "agentReachable": connection.get("reachable", False),
            "supported": bool(controller.get("audioBridgeSupported")),
            "unsupportedReason": controller.get("audioBridgeUnsupportedReason"),
            "transportState": str(controller.get("transportState") or "idle"),
            "outputPcm": str(exclusive.get("outputPcm") or ""),
            "playerPid": exclusive.get("playerPid"),
            "speakerOwner": exclusive.get("speakerOwner"),
            "pcmRunning": bool(controller.get("pcmRunning")),
            "alsaSinkOpen": bool(exclusive.get("alsaSinkOpen")),
            "alsaPcmDevice": str(exclusive.get("alsaPcmDevice") or ""),
            "lastSinkOpenedAt": exclusive.get("lastSinkOpenedAt"),
            "audioOpenError": str(exclusive.get("audioOpenError") or ""),
            "underrunCount": controller.get("underrunCount"),
            "droppedFrames": controller.get("droppedFrames"),
            "cpuPercent": controller.get("cpuPercent"),
            "rssBytes": controller.get("rssBytes"),
        }
        self._status = {
            **_idle_bluetooth_status(),
            **(self._status if running else {}),
            **controller_status,
            "running": running,
            "requested": bool(running and self._status.get("requested")),
            "state": (
                str(exclusive.get("state") or "bluetooth")
                if running
                else "faulted"
                if exclusive.get("state") == "faulted"
                else "connected"
                if connected
                else "disconnected"
            ),
        }
        return dict(self._status)


class DaemonMediaCoordinator:
    """Serialize Edge-owned access to the daemon's official media server."""

    def __init__(self) -> None:
        self._consumers: set[str] = set()
        self._lock = asyncio.Lock()
        self._last_action: dict[str, Any] | None = None

    def status(self) -> dict[str, Any]:
        return {
            "edgeOwned": bool(self._consumers),
            "consumers": sorted(self._consumers),
            "lastAction": self._last_action,
        }

    async def acquire(
        self,
        config: EdgeBackendConfig,
        consumer: str,
    ) -> dict[str, Any]:
        normalized = consumer.strip()
        if not normalized:
            raise MediaServiceError(
                "edge_daemon_media_consumer_required",
                "A daemon media consumer name is required",
                status_code=500,
            )
        async with self._lock:
            if normalized in self._consumers:
                return self.status()
            if not self._consumers:
                self._last_action = await daemon_media_action(config, "acquire")
            self._consumers.add(normalized)
            return self.status()

    async def release(
        self,
        config: EdgeBackendConfig,
        consumer: str,
    ) -> dict[str, Any]:
        async with self._lock:
            self._consumers.discard(consumer.strip())
            if self._consumers:
                return self.status()
            self._last_action = await daemon_media_action(config, "release")
            return self.status()

    async def release_if_idle(self, config: EdgeBackendConfig) -> dict[str, Any]:
        async with self._lock:
            if self._consumers:
                return self.status()
            self._last_action = await daemon_media_action(config, "release")
            return self.status()


async def daemon_media_action(
    config: EdgeBackendConfig,
    action: str,
) -> dict[str, Any]:
    if action not in {"acquire", "release"}:
        raise MediaServiceError(
            "edge_daemon_media_action_invalid",
            "Daemon media action must be acquire or release",
            status_code=400,
        )
    url = f"{config.robot_daemon_url}/api/media/{action}"
    timeout = config.status_probe_timeout_ms / 1000
    try:
        async with create_robot_http_client(config, timeout=timeout) as client:
            response = await client.post(url)
            response.raise_for_status()
            payload = response.json() if response.content else {}
    except (httpx.HTTPError, ValueError) as exc:
        raise MediaServiceError(
            f"edge_daemon_media_{action}_failed",
            f"Official daemon media {action} failed",
            status_code=502,
            detail={"url": url, "error": str(exc) or exc.__class__.__name__},
        ) from exc
    return {
        "action": action,
        "daemonUrl": config.robot_daemon_url,
        "result": payload,
    }


async def clear_daemon_incoming_audio(
    config: EdgeBackendConfig,
    *,
    connection_manager: RobotConnectionManager | None = None,
) -> dict[str, Any]:
    """Discard queued operator audio through the official daemon API."""
    url = f"{config.robot_daemon_url}/api/media/clear_incoming_audio"
    timeout = config.status_probe_timeout_ms / 1000
    client = (
        connection_manager.client("daemon")
        if connection_manager is not None
        else create_robot_http_client(config, timeout=timeout)
    )
    try:
        response = await client.post(url)
        response.raise_for_status()
        payload = response.json() if response.content else {}
        if connection_manager is not None:
            await connection_manager.mark_success("daemon")
    except (httpx.HTTPError, ValueError) as exc:
        if connection_manager is not None:
            await connection_manager.invalidate("daemon", exc, client=client)
        raise MediaServiceError(
            "edge_daemon_audio_clear_failed",
            "Official daemon incoming audio queue cleanup failed",
            status_code=502,
            detail={"url": url, "error": str(exc) or exc.__class__.__name__},
        ) from exc
    finally:
        if connection_manager is None:
            await client.aclose()
    return {"action": "clear_incoming_audio", "result": payload}


async def get_daemon_audio_parameter(
    config: EdgeBackendConfig,
    name: str,
) -> dict[str, Any]:
    """Read one volatile XMOS parameter through the official daemon API."""
    # Running a dozen independent AsyncHTTPTransport connections concurrently
    # can starve the Windows Proactor loop long enough for the Flutter bridge
    # lease to expire.  Keep robot I/O off the Edge event loop so health and
    # lease endpoints remain responsive while a diagnostic snapshot is taken.
    return await asyncio.to_thread(_get_daemon_audio_parameter_sync, config, name)


def _get_daemon_audio_parameter_sync(
    config: EdgeBackendConfig,
    name: str,
) -> dict[str, Any]:
    url = f"{config.robot_daemon_url}/api/audio/config/parameter/{name}"
    try:
        with httpx.Client(
            timeout=5.0,
            trust_env=False,
        ) as client:
            response = client.get(url)
            response.raise_for_status()
            payload = _unwrap_envelope(response.json())
    except (httpx.HTTPError, ValueError) as exc:
        raise MediaServiceError(
            "edge_daemon_audio_parameter_read_failed",
            f"Official daemon audio parameter {name} could not be read",
            status_code=502,
            detail={"url": url, "parameter": name, "error": str(exc)},
        ) from exc
    if not isinstance(payload, dict):
        raise MediaServiceError(
            "edge_daemon_audio_parameter_invalid",
            f"Official daemon returned an invalid value for {name}",
            status_code=502,
            detail={"parameter": name, "payload": payload},
        )
    return payload


async def apply_daemon_audio_parameters(
    config: EdgeBackendConfig,
    parameters: list[dict[str, Any]],
) -> dict[str, Any]:
    """Apply volatile XMOS parameters without invoking persistent save."""
    url = f"{config.robot_daemon_url}/api/audio/config/apply"
    body = {"config": parameters, "verify": True}
    try:
        async with create_robot_http_client(config, timeout=10.0) as client:
            response = await client.post(url, json=body)
            response.raise_for_status()
            payload = _unwrap_envelope(response.json())
    except (httpx.HTTPError, ValueError) as exc:
        raise MediaServiceError(
            "edge_daemon_audio_config_apply_failed",
            "Official daemon audio configuration could not be applied",
            status_code=502,
            detail={"url": url, "error": str(exc)},
        ) from exc
    return payload if isinstance(payload, dict) else {"result": payload}


async def play_daemon_test_sound(config: EdgeBackendConfig) -> dict[str, Any]:
    """Play the official daemon test sound after Edge has acquired media."""
    url = f"{config.robot_daemon_url}/api/volume/test-sound"
    timeout = max(2.0, config.status_probe_timeout_ms / 1000)
    try:
        async with create_robot_http_client(config, timeout=timeout) as client:
            response = await client.post(url)
            response.raise_for_status()
            payload = response.json() if response.content else {}
    except (httpx.HTTPError, ValueError) as exc:
        raise MediaServiceError(
            "edge_audio_test_failed",
            "Official daemon test sound failed",
            status_code=502,
            detail={"url": url, "error": str(exc) or exc.__class__.__name__},
        ) from exc

    status = str(payload.get("status") or "").strip().lower() if isinstance(payload, dict) else ""
    if status == "busy":
        raise MediaServiceError(
            "edge_audio_test_busy",
            "Robot audio device is currently busy",
            status_code=409,
            detail={"url": url, "daemon": payload},
        )
    if status != "ok":
        raise MediaServiceError(
            "edge_audio_test_failed",
            "Official daemon did not confirm the test sound",
            status_code=502,
            detail={"url": url, "daemon": payload},
        )
    return {"status": "ok", "message": payload.get("message", "Test sound played"), "daemon": payload}


async def probe_robot_connections(
    config: EdgeBackendConfig,
    *,
    client: httpx.AsyncClient | None = None,
    connection_manager: RobotConnectionManager | None = None,
) -> dict[str, Any]:
    owns_client = connection_manager is None and client is None
    daemon_client = (
        connection_manager.client("daemon")
        if connection_manager is not None
        else client or create_robot_http_client(config)
    )
    agent_client = (
        connection_manager.client("agent")
        if connection_manager is not None
        else daemon_client
    )
    try:
        daemon, agent = await asyncio.gather(
            _probe_json(
                f"{config.robot_daemon_url}/api/media/status",
                timeout_ms=config.status_probe_timeout_ms,
                client=daemon_client,
            ),
            _probe_json(
                f"{config.machine_agent_url}/api/v2/health",
                timeout_ms=config.status_probe_timeout_ms,
                client=agent_client,
            ),
        )
    finally:
        if owns_client:
            await daemon_client.aclose()
    if connection_manager is not None:
        await _record_managed_probe(
            connection_manager, "daemon", daemon, daemon_client
        )
        await _record_managed_probe(connection_manager, "agent", agent, agent_client)
    return {
        "robotDaemon": {
            "url": config.robot_daemon_url,
            "state": "online" if daemon.get("reachable") else "offline",
            "latencyMs": daemon.get("latencyMs"),
            "media": _unwrap_envelope(daemon.get("payload")),
            "error": daemon.get("error", ""),
        },
        "machineAgent": {
            "url": config.machine_agent_url,
            "state": "online" if agent.get("reachable") else "offline",
            "latencyMs": agent.get("latencyMs"),
            "health": _unwrap_envelope(agent.get("payload")),
            "error": agent.get("error", ""),
        },
    }


async def probe_agent_snapshot(
    config: EdgeBackendConfig,
    *,
    client: httpx.AsyncClient | None = None,
    connection_manager: RobotConnectionManager | None = None,
) -> dict[str, Any]:
    """Collect the expensive full Agent snapshot independently of liveness."""
    owns_client = connection_manager is None and client is None
    active_client = (
        connection_manager.client("agent")
        if connection_manager is not None
        else client or create_robot_http_client(config)
    )
    try:
        result = await _probe_json(
            f"{config.machine_agent_url}/api/v2/snapshot",
            timeout_ms=config.status_probe_timeout_ms,
            client=active_client,
        )
    finally:
        if owns_client:
            await active_client.aclose()
    if connection_manager is not None:
        await _record_managed_probe(
            connection_manager, "agent", result, active_client
        )
    return {
        "snapshot": _unwrap_envelope(result.get("payload")),
        "snapshotReachable": bool(result.get("reachable")),
        "snapshotLatencyMs": result.get("latencyMs"),
        "snapshotError": result.get("error", ""),
    }


async def probe_robot_audio_status(
    config: EdgeBackendConfig,
    *,
    client: httpx.AsyncClient | None = None,
    connection_manager: RobotConnectionManager | None = None,
) -> dict[str, Any]:
    owns_client = connection_manager is None and client is None
    agent_client = (
        connection_manager.client("agent")
        if connection_manager is not None
        else client or create_robot_http_client(config)
    )
    daemon_client = (
        connection_manager.client("daemon")
        if connection_manager is not None
        else agent_client
    )
    try:
        routes, output_volume, microphone_volume = await asyncio.gather(
            _probe_json(
                f"{config.machine_agent_url}/api/v2/audio/routes",
                timeout_ms=config.status_probe_timeout_ms,
                client=agent_client,
            ),
            _probe_json(
                f"{config.robot_daemon_url}/api/volume/current",
                timeout_ms=config.status_probe_timeout_ms,
                client=daemon_client,
            ),
            _probe_json(
                f"{config.robot_daemon_url}/api/volume/microphone/current",
                timeout_ms=config.status_probe_timeout_ms,
                client=daemon_client,
            ),
        )
    finally:
        if owns_client:
            await agent_client.aclose()
    if connection_manager is not None:
        await _record_managed_probe(
            connection_manager, "agent", routes, agent_client
        )
        daemon_result = (
            output_volume
            if not output_volume.get("reachable")
            else microphone_volume
        )
        await _record_managed_probe(
            connection_manager, "daemon", daemon_result, daemon_client
        )

    routes_payload = _unwrap_envelope(routes.get("payload"))
    if not isinstance(routes_payload, dict):
        routes_payload = {}
    errors = []
    for code_name, component, probe in (
        ("audio_routes", "audioRoutes", routes),
        ("output_volume", "outputVolume", output_volume),
        ("microphone_volume", "microphoneVolume", microphone_volume),
    ):
        if not probe.get("reachable"):
            errors.append(
                {
                    "code": f"edge_{code_name}_unavailable",
                    "component": component,
                    "message": probe.get("error") or f"{component} is unavailable",
                }
            )
    route_errors = routes_payload.get("errors")
    if isinstance(route_errors, list):
        errors.extend(error for error in route_errors if isinstance(error, dict))

    return {
        **routes_payload,
        "state": "online" if routes.get("reachable") else "offline",
        "agentAvailable": bool(routes.get("reachable")),
        "outputVolume": _unwrap_envelope(output_volume.get("payload")),
        "microphoneVolume": _unwrap_envelope(microphone_volume.get("payload")),
        "errors": errors,
        "observedAt": time.time(),
    }


async def _probe_json(
    url: str,
    *,
    timeout_ms: int,
    client: httpx.AsyncClient | None = None,
) -> dict[str, Any]:
    started = time.perf_counter()
    owns_client = client is None
    active_client = client or httpx.AsyncClient(timeout=None, trust_env=False)
    try:
        async with asyncio.timeout(max(0.25, timeout_ms / 1000)):
            response = await active_client.get(url)
            response.raise_for_status()
            payload = response.json()
        return {
            "reachable": True,
            "latencyMs": round((time.perf_counter() - started) * 1000),
            "payload": payload,
            "error": "",
        }
    except (httpx.HTTPError, ValueError) as exc:
        return {
            "reachable": False,
            "latencyMs": round((time.perf_counter() - started) * 1000),
            "payload": None,
            "error": str(exc) or exc.__class__.__name__,
        }
    except TimeoutError:
        return {
            "reachable": False,
            "latencyMs": round((time.perf_counter() - started) * 1000),
            "payload": None,
            "error": "TimeoutError",
        }
    finally:
        if owns_client:
            await active_client.aclose()


def _unwrap_envelope(value: Any) -> Any:
    if isinstance(value, dict) and "data" in value and "ok" in value:
        return value.get("data")
    return value


def _connected_device(probe: dict[str, Any]) -> dict[str, Any] | None:
    payload = _unwrap_envelope(probe.get("payload"))
    if not isinstance(payload, dict):
        return None
    for collection in ("connectedDevices", "devices"):
        for device in payload.get(collection, []) or []:
            if isinstance(device, dict) and device.get("connected") is True:
                return device
    connected = payload.get("connectedDevice")
    return connected if isinstance(connected, dict) else None


def _idle_bluetooth_status() -> dict[str, Any]:
    return {
        "ok": True,
        "state": "disconnected",
        "requested": False,
        "running": False,
        "connected": False,
        "supported": False,
        "unsupportedReason": "bluetooth_audio_capability_unconfirmed",
        "machinePathReady": False,
        "humanAudibleConfirmed": False,
        "lastError": "",
        "observedAt": time.time(),
    }


def create_robot_http_client(
    config: EdgeBackendConfig,
    *,
    timeout: float | None = None,
) -> httpx.AsyncClient:
    return httpx.AsyncClient(
        timeout=timeout,
        trust_env=False,
    )


class RobotConnectionManager:
    """Own target-isolated robot clients for the current discovered route."""

    def __init__(
        self,
        *,
        close_grace_seconds: float = 5.0,
        client_factory: Callable[[str, str], httpx.AsyncClient] | None = None,
    ) -> None:
        self._close_grace_seconds = close_grace_seconds
        self._client_factory = client_factory or (
            lambda _target, local_ipv4: _managed_robot_http_client(local_ipv4)
        )
        self._fingerprint = ""
        self._hardware_id = ""
        self._robot_ipv4 = ""
        self._local_ipv4 = ""
        self._generation = 0
        self._clients: dict[str, httpx.AsyncClient] = {}
        self._close_tasks: set[asyncio.Task[None]] = set()
        self._lock = asyncio.Lock()
        self._proxy_state = "initializing"
        self._last_success_at = ""
        self._last_error: dict[str, Any] | None = None

    async def reconcile(self, network: dict[str, Any]) -> bool:
        fingerprint = str(network.get("fingerprint") or "")
        local_ipv4 = str(network.get("localIpv4") or "")
        robot_ipv4 = str(network.get("robotIpv4") or "")
        hardware_id = str(network.get("selectedHardwareId") or "")
        async with self._lock:
            if not fingerprint or not local_ipv4 or not robot_ipv4:
                self._proxy_state = "selected_robot_unavailable"
                return False
            if fingerprint == self._fingerprint:
                return False
            replacement = {
                target: self._client_factory(target, local_ipv4)
                for target in ("agent", "daemon")
            }
            previous = self._clients
            self._clients = replacement
            self._fingerprint = fingerprint
            self._hardware_id = hardware_id
            self._robot_ipv4 = robot_ipv4
            self._local_ipv4 = local_ipv4
            self._generation += 1
            self._proxy_state = "ready"
            self._last_error = None
            for client in previous.values():
                self._schedule_close(client)
            return True

    async def configure_explicit(self, config: EdgeBackendConfig) -> None:
        """Keep explicit-config tests working without granting legacy production authority."""
        async with self._lock:
            previous = self._clients
            self._clients = {
                target: create_robot_http_client(config, timeout=30.0)
                for target in ("agent", "daemon")
            }
            self._fingerprint = config.config_hash
            self._generation += 1
            self._proxy_state = "ready"
            for client in previous.values():
                self._schedule_close(client)

    def client(self, target: str) -> httpx.AsyncClient:
        if target not in {"agent", "daemon"}:
            raise MediaServiceError(
                "edge_robot_proxy_target_invalid",
                "Robot proxy target is invalid",
                status_code=404,
                detail={"target": target},
            )
        client = self._clients.get(target)
        if client is None:
            if not self._local_ipv4:
                raise MediaServiceError(
                    "edge_robot_proxy_unavailable",
                    "The selected robot connection is unavailable",
                    status_code=503,
                    detail={"target": target, "proxyState": self._proxy_state},
                )
            client = self._client_factory(target, self._local_ipv4)
            self._clients[target] = client
        return client

    async def mark_success(self, target: str) -> None:
        self._proxy_state = "ready"
        self._last_success_at = _utc_now()
        if self._last_error and self._last_error.get("target") == target:
            self._last_error = None

    async def invalidate(
        self,
        target: str,
        error: BaseException | str,
        *,
        client: httpx.AsyncClient | None = None,
    ) -> None:
        async with self._lock:
            current = self._clients.get(target)
            if current is not None and (client is None or current is client):
                self._clients.pop(target, None)
                self._schedule_close(current)
            self._proxy_state = "degraded"
            self._last_error = {
                "target": target,
                "message": str(error) or error.__class__.__name__,
                "observedAt": _utc_now(),
            }

    def public_dict(self) -> dict[str, Any]:
        return {
            "connectionGeneration": self._generation,
            "clientLocalIpv4": self._local_ipv4 or None,
            "proxyState": self._proxy_state,
            "lastProxySuccessAt": self._last_success_at or None,
            "lastProxyError": self._last_error,
        }

    async def close(self) -> None:
        async with self._lock:
            clients = list(self._clients.values())
            self._clients = {}
        await asyncio.gather(
            *(client.aclose() for client in clients),
            return_exceptions=True,
        )
        tasks = list(self._close_tasks)
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)

    def _schedule_close(self, client: httpx.AsyncClient, *, delay: float | None = None) -> None:
        async def close_later() -> None:
            wait = self._close_grace_seconds if delay is None else delay
            if wait > 0:
                await asyncio.sleep(wait)
            await client.aclose()

        task = asyncio.create_task(close_later())
        self._close_tasks.add(task)
        task.add_done_callback(self._close_tasks.discard)


def _managed_robot_http_client(local_ipv4: str) -> httpx.AsyncClient:
    return httpx.AsyncClient(
        timeout=30.0,
        trust_env=False,
        transport=httpx.AsyncHTTPTransport(
            local_address=local_ipv4,
            limits=httpx.Limits(
                max_connections=20,
                max_keepalive_connections=10,
                keepalive_expiry=5.0,
            ),
        ),
    )


async def _record_managed_probe(
    manager: RobotConnectionManager,
    target: str,
    result: dict[str, Any],
    client: httpx.AsyncClient,
) -> None:
    if result.get("reachable"):
        await manager.mark_success(target)
        return
    await manager.invalidate(
        target,
        str(result.get("error") or "Robot endpoint probe failed"),
        client=client,
    )


def _utc_now() -> str:
    return datetime.now(UTC).isoformat()
