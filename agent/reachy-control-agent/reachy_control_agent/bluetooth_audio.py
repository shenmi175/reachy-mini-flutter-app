from __future__ import annotations

import os
import time
from typing import Any, Callable, Awaitable

from .services.audio import (
    command_errors,
    detect_reachy_speaker_files,
    parse_bluealsa_pcm_list,
    status_error,
)
from .services.audio_runtime import BluetoothAudioRuntimeService
from .services.bluetooth import (
    bluetooth_action_spec,
    latest_passkey,
    normalize_mac_address,
    pairing_prompt_marker,
    parse_bluetoothctl_devices,
    parse_bluetoothctl_info,
    parse_bluetoothctl_show,
)
from .services.controlled_commands import (
    ControlledCommandRunner,
)
from .services.bluetooth_pairing import BluetoothPairingService
from .services.official_capabilities import official_daemon_audio_mixer_gap
from .services.official_webrtc_worker_client import (
    OfficialWebRtcMediaWorkerClient,
    OfficialWebRtcWorkerError,
    default_official_media_worker,
)


class BluetoothAudioService:
    def __init__(
        self,
        runner: ControlledCommandRunner | None = None,
        now: Callable[[], float] | None = None,
        mixer: Any | None = None,
        media_worker: OfficialWebRtcMediaWorkerClient | None = None,
        daemon_url: str | None = None,
    ) -> None:
        self.runner = runner or ControlledCommandRunner()
        self.now = now or time.time
        self.mixer = mixer or DaemonAudioMixerStatusProxy(now=self.now)
        self.media_worker = media_worker or default_official_media_worker()
        self.daemon_url = (daemon_url or os.getenv("REACHY_DAEMON_URL") or "http://127.0.0.1:8000").rstrip("/")
        self.audio_runtime = BluetoothAudioRuntimeService(runner=self.runner, mixer=self.mixer, now=self.now)
        self._cache: dict[str, tuple[float, Any]] = {}
        self.pairing = BluetoothPairingService(self.runner, self.now, self._invalidate)

    async def bluetooth_status(self) -> dict[str, Any]:
        await self.pairing.expire_if_needed()
        controller = await self._cached("controller", 2.0, self._controller_status)
        backend = await self._cached("backend", 5.0, self.detect_audio_backend)
        connected = await self._cached("connected_devices", 3.0, self._connected_devices)
        errors = [*controller.get("errors", []), *backend.get("errors", [])]
        return {
            "available": bool(controller.get("available") and self.runner.exists("bluetoothctl")),
            "controller": controller,
            "backend": backend,
            "pairing": self.pairing_state(),
            "connectedDevices": connected,
            "errors": errors,
            "repairActions": backend.get("repairActions", []),
            "timestamp": int(self.now() * 1000),
        }

    async def bluetooth_devices(self) -> dict[str, Any]:
        await self.pairing.expire_if_needed()
        if not self.runner.exists("bluetoothctl"):
            return {
                "devices": [],
                "errors": [status_error("bluetoothctl_missing", "bluetoothctl is not installed or not on PATH")],
                "timestamp": int(self.now() * 1000),
            }
        connected_out = await self.runner.run(["bluetoothctl", "devices", "Connected"], timeout=5)
        paired_out = await self.runner.run(["bluetoothctl", "devices", "Paired"], timeout=5)
        discovered_out = await self.runner.run(["bluetoothctl", "devices"], timeout=5)
        by_address: dict[str, dict[str, Any]] = {}
        for raw, connected, paired in (
            (discovered_out.stdout, False, False),
            (paired_out.stdout, False, True),
            (connected_out.stdout, True, True),
        ):
            for device in parse_bluetoothctl_devices(raw):
                address = str(device["address"]).upper()
                current = by_address.get(address, {"address": address, "name": device["name"]})
                current["name"] = device["name"] or current.get("name") or address
                current["paired"] = bool(current.get("paired") or paired)
                current["connected"] = bool(current.get("connected") or connected)
                by_address[address] = current

        devices: list[dict[str, Any]] = []
        for address, device in sorted(by_address.items(), key=lambda item: (not bool(item[1].get("connected")), item[1].get("name", ""))):
            details = await self._device_info(address)
            devices.append({**device, **details})

        errors = command_errors([connected_out, paired_out, discovered_out])
        return {"devices": devices, "errors": errors, "timestamp": int(self.now() * 1000)}

    async def start_pairing(self, duration_seconds: int = 120) -> dict[str, Any]:
        return await self.pairing.start_pairing(duration_seconds)

    async def stop_pairing(self) -> dict[str, Any]:
        return await self.pairing.stop_pairing()

    async def device_action(self, action: str, address: str) -> dict[str, Any]:
        normalized = normalize_mac_address(address)
        command, success_patterns = bluetooth_action_spec(action)
        result = await self.runner.run(["bluetoothctl", command, normalized], timeout=30 if action == "pair" else 15)
        stdout = result.stdout.lower()
        success = result.ok and (not success_patterns or any(pattern in stdout for pattern in success_patterns))
        self._invalidate("connected_devices", "controller")
        return {
            "ok": success,
            "action": action,
            "address": normalized,
            "command": result.as_dict(),
            "message": "ok" if success else result.stderr or result.stdout or "bluetooth action failed",
            "timestamp": int(self.now() * 1000),
        }

    async def audio_routes(self) -> dict[str, Any]:
        backend = await self._cached("backend", 5.0, self.detect_audio_backend)
        routes = await self.audio_runtime.audio_routes(backend)
        bridge = await self.audio_bridge_status(playback=routes.get("playback"))
        return _with_webrtc_bridge_route(routes, backend, bridge)

    async def audio_diagnostics(self) -> dict[str, Any]:
        backend = await self._cached("backend", 5.0, self.detect_audio_backend)
        connected_devices = await self._connected_devices()
        diagnostics = await self.audio_runtime.audio_diagnostics(backend, connected_devices)
        diagnostics["bluetoothBridge"] = await self.audio_bridge_status(
            devices=connected_devices,
            playback=diagnostics.get("playback"),
        )
        diagnostics["audiblePathReady"] = bool(diagnostics["bluetoothBridge"].get("audiblePathReady"))
        return diagnostics

    async def set_default_audio_route(self, route_id: str) -> dict[str, Any]:
        routes = await self.audio_routes()
        result = await self.audio_runtime.set_default_audio_route(route_id, routes)
        if "command" in result:
            self._invalidate("backend")
        return result

    async def bluealsa_playback_status(self) -> dict[str, Any]:
        return await self.audio_runtime.bluealsa_playback_status()

    async def start_audio_bridge(self, address: str | None, daemon_url: str) -> dict[str, Any]:
        try:
            normalized = normalize_mac_address(address or "")
        except ValueError:
            return {
                "ok": False,
                "code": "bluetooth_audio_address_missing",
                "message": "Bluetooth device address is required",
                "timestamp": int(self.now() * 1000),
            }
        readiness = await self._bluetooth_bridge_readiness(normalized)
        if not readiness.get("ok"):
            return {
                "ok": False,
                "kind": "webrtc-audio-bridge",
                "running": False,
                "address": normalized,
                "code": readiness.get("code"),
                "message": readiness.get("message"),
                "lastError": readiness.get("message"),
                "detail": readiness,
                "audiblePathReady": False,
                "timestamp": int(self.now() * 1000),
            }
        try:
            payload = await self.media_worker.start_bluetooth_audio(
                daemon_url=(daemon_url or self.daemon_url).rstrip("/"),
                address=normalized,
            )
        except OfficialWebRtcWorkerError as exc:
            return _worker_error_payload(exc, self.now)
        diagnostics = await self._worker_diagnostics_payload()
        if diagnostics is not None:
            payload = {
                **payload,
                "workerDiagnostics": diagnostics,
                "dependenciesReady": bool(diagnostics.get("bluetoothReady")),
            }
        payload = await self._apply_bluetooth_liveness(payload)
        self._invalidate("backend")
        return payload

    async def stop_audio_bridge(self) -> dict[str, Any]:
        try:
            payload = await self.media_worker.stop_bluetooth_audio()
        except OfficialWebRtcWorkerError as exc:
            return _worker_error_payload(exc, self.now)
        self._invalidate("backend")
        return payload

    async def audio_bridge_status(
        self,
        *,
        devices: list[dict[str, Any]] | None = None,
        playback: dict[str, Any] | None = None,
        include_diagnostics: bool = False,
    ) -> dict[str, Any]:
        try:
            payload = await self.media_worker.bluetooth_audio_status()
        except OfficialWebRtcWorkerError as exc:
            return _worker_error_payload(exc, self.now)
        diagnostics = payload.get("workerDiagnostics")
        if not isinstance(diagnostics, dict) and (include_diagnostics or payload.get("running")):
            diagnostics = await self._worker_diagnostics_payload()
        if diagnostics is not None:
            payload = {
                **payload,
                "workerDiagnostics": diagnostics,
                "dependenciesReady": bool(diagnostics.get("bluetoothReady")),
            }
        payload = await self._apply_bluetooth_liveness(payload, devices=devices, playback=playback)
        return payload

    async def _apply_bluetooth_liveness(
        self,
        payload: dict[str, Any],
        *,
        devices: list[dict[str, Any]] | None = None,
        playback: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        devices = devices if devices is not None else await self._connected_devices()
        playback = playback if playback is not None else await self.audio_runtime.bluealsa_playback_status()
        address = str(payload.get("address") or "").upper()
        candidate_address = _candidate_bluetooth_audio_address(address, devices, playback)
        effective_address = address or candidate_address
        connected = bool(
            effective_address
            and any(str(device.get("address") or "").upper() == effective_address for device in devices)
        )
        active_pcms = [
            pcm
            for pcm in playback.get("activePcms", []) or []
            if effective_address and str(pcm.get("address") or "").upper() == effective_address
        ]
        pcm_active = bool(active_pcms)
        machine_input_ready = bool(connected and pcm_active)
        machine_ready = bool(
            payload.get("machinePathReady", payload.get("audiblePathReady"))
            and connected
            and pcm_active
        )
        stale_reason = payload.get("staleReason")
        if payload.get("running") and not connected:
            stale_reason = "bluetooth_device_disconnected"
        elif payload.get("running") and not pcm_active:
            stale_reason = "bluealsa_pcm_inactive"
        return {
            **payload,
            "connected": connected,
            "connectedDevices": devices,
            "candidateAddress": candidate_address or None,
            "bluealsaPcmActive": pcm_active,
            "activePcms": active_pcms,
            "machineInputReady": machine_input_ready,
            "machinePathReady": machine_ready,
            "audiblePathReady": machine_ready,
            "humanAudibleConfirmed": False,
            "staleReason": stale_reason,
            "detail": stale_reason
            or (
                "bluetooth_pcm_ready"
                if machine_input_ready and not payload.get("running")
                else payload.get("detail")
            ),
            "playback": playback,
        }

    async def disconnect_connected_devices(self) -> dict[str, Any]:
        devices = await self._connected_devices()
        results = []
        for device in devices:
            address = str(device.get("address") or "")
            if not address:
                continue
            results.append(await self.runner.run(["bluetoothctl", "disconnect", normalize_mac_address(address)], timeout=15))
        self._invalidate("connected_devices", "controller")
        return {
            "ok": all(result.ok for result in results),
            "devices": devices,
            "commands": [result.as_dict() for result in results],
            "errors": command_errors(results),
            "timestamp": int(self.now() * 1000),
        }

    async def detect_audio_backend(self) -> dict[str, Any]:
        return await self.audio_runtime.detect_audio_backend(
            detect_reachy_speaker_files_fn=detect_reachy_speaker_files,
        )

    async def _worker_diagnostics_payload(self) -> dict[str, Any] | None:
        try:
            return await self.media_worker.diagnostics()
        except OfficialWebRtcWorkerError as exc:
            return {
                "ok": False,
                "code": exc.code,
                "message": exc.message,
                "detail": exc.detail,
                "bluetoothReady": False,
            }

    async def _bluetooth_bridge_readiness(self, address: str) -> dict[str, Any]:
        devices = await self._connected_devices()
        device = next(
            (
                candidate
                for candidate in devices
                if str(candidate.get("address") or "").upper() == address.upper()
            ),
            None,
        )
        if device is None:
            return {
                "ok": False,
                "code": "bluetooth_audio_device_not_connected",
                "message": "Bluetooth device is not connected",
                "address": address,
                "connectedDevices": devices,
            }
        if device.get("supportsA2dp") is False:
            return {
                "ok": False,
                "code": "bluetooth_audio_device_not_a2dp",
                "message": "Bluetooth device does not advertise an A2DP audio profile",
                "address": address,
                "device": device,
            }
        playback = await self.audio_runtime.bluealsa_playback_status()
        active_pcms = [
            pcm
            for pcm in playback.get("activePcms", []) or []
            if str(pcm.get("address") or "").upper() == address.upper()
        ]
        if not active_pcms:
            return {
                "ok": False,
                "code": "bluetooth_audio_pcm_missing",
                "message": "Bluetooth A2DP PCM is not active; start music playback on the phone first",
                "address": address,
                "device": device,
                "playback": playback,
            }
        diagnostics = await self._worker_diagnostics_payload()
        if diagnostics is not None and not diagnostics.get("bluetoothReady"):
            return {
                "ok": False,
                "code": "media_webrtc_dependency_missing",
                "message": "Official WebRTC media worker dependencies are missing",
                "address": address,
                "device": device,
                "playback": playback,
                "workerDiagnostics": diagnostics,
            }
        return {
            "ok": True,
            "address": address,
            "device": device,
            "playback": playback,
            "activePcms": active_pcms,
            "workerDiagnostics": diagnostics,
        }

    def pairing_state(self) -> dict[str, Any]:
        return self.pairing.pairing_state()

    async def _controller_status(self) -> dict[str, Any]:
        if not self.runner.exists("bluetoothctl"):
            return {
                "available": False,
                "powered": False,
                "discoverable": False,
                "pairable": False,
                "errors": [status_error("bluetoothctl_missing", "bluetoothctl is not installed or not on PATH")],
            }
        result = await self.runner.run(["bluetoothctl", "show"], timeout=5)
        parsed = parse_bluetoothctl_show(result.stdout)
        parsed["available"] = result.ok and bool(parsed.get("address") or parsed.get("name") or parsed.get("alias"))
        parsed["errors"] = command_errors([result])
        return parsed

    async def _connected_devices(self) -> list[dict[str, Any]]:
        if not self.runner.exists("bluetoothctl"):
            return []
        output = await self.runner.run(["bluetoothctl", "devices", "Connected"], timeout=5)
        by_address: dict[str, dict[str, Any]] = {}
        for device in parse_bluetoothctl_devices(output.stdout):
            address = str(device["address"]).upper()
            by_address[address] = {**device, "address": address, "connected": True}

        devices: list[dict[str, Any]] = []
        for address, device in sorted(by_address.items(), key=lambda item: item[1].get("name", "")):
            details = await self._device_info(address)
            devices.append({**device, **details})
        return devices

    async def _device_info(self, address: str) -> dict[str, Any]:
        result = await self.runner.run(["bluetoothctl", "info", normalize_mac_address(address)], timeout=5)
        if not result.ok:
            return {"raw": result.as_dict()}
        return parse_bluetoothctl_info(result.stdout)

    async def _cached(self, key: str, ttl: float, loader: Callable[[], Awaitable[Any]]) -> Any:
        cached = self._cache.get(key)
        if cached and self.now() - cached[0] < ttl:
            return cached[1]
        value = await loader()
        self._cache[key] = (self.now(), value)
        return value

    def _invalidate(self, *keys: str) -> None:
        for key in keys:
            self._cache.pop(key, None)


class DaemonAudioMixerStatusProxy:
    def __init__(self, *, now: Callable[[], float], daemon_url: str | None = None) -> None:
        self.now = now
        self.daemon_url = (daemon_url or os.getenv("REACHY_DAEMON_URL") or "http://127.0.0.1:8000").rstrip("/")

    async def status(self) -> dict[str, Any]:
        payload = official_daemon_audio_mixer_gap()
        payload.update(
            {
                "backend": "official-reachy-mini-daemon",
                "running": False,
                "managedBy": "control-agent",
                "autoStart": False,
                "errors": [
                    {
                        "code": payload["code"],
                        "message": payload["message"],
                        "severity": "warn",
                    }
                ],
                "timestamp": int(self.now() * 1000),
            }
        )
        return payload


def _with_webrtc_bridge_route(
    routes: dict[str, Any],
    backend: dict[str, Any],
    bridge: dict[str, Any],
) -> dict[str, Any]:
    payload = dict(routes)
    route_available = bool(backend.get("tools", {}).get("bluealsa"))
    bridge_dependencies_ready = bridge.get("dependenciesReady")
    if bridge_dependencies_ready is None:
        diagnostics = bridge.get("workerDiagnostics")
        bridge_dependencies_ready = not isinstance(diagnostics, dict) or bool(diagnostics.get("bluetoothReady", True))
    next_routes: list[dict[str, Any]] = []
    for route in payload.get("routes", []):
        if not isinstance(route, dict):
            continue
        next_route = dict(route)
        if next_route.get("id") == "bluealsa-reachy-speaker":
            next_route.update(
                {
                    "name": "Bluetooth A2DP via Agent WebRTC",
                    "kind": "webrtc-audio-bridge",
                    "available": bool(route_available and bridge_dependencies_ready),
                    "default": bool(bridge.get("running")),
                    "status": bridge,
                }
            )
        next_routes.append(next_route)
    payload["routes"] = next_routes
    payload["bluetoothBridge"] = bridge
    payload["audiblePathReady"] = bool(bridge.get("audiblePathReady"))
    if route_available:
        payload["defaultRouteId"] = "bluealsa-reachy-speaker"
        payload["reachySpeakerRouteId"] = "bluealsa-reachy-speaker"
        payload["ok"] = not bool(payload.get("outputBusy")) and bool(bridge_dependencies_ready)
        filtered_errors: list[dict[str, Any]] = []
        for error in payload.get("errors", []):
            code = error.get("code")
            if code == "unsupported_official_daemon_capability":
                continue
            if code == "audio_stream_not_audible" and not bool(payload.get("outputBusy")):
                continue
            filtered_errors.append(error)
        payload["errors"] = filtered_errors
        if not bridge_dependencies_ready:
            payload["errors"].append(
                {
                    "code": "media_webrtc_dependency_missing",
                    "message": str(
                        bridge.get("blockedReason")
                        or bridge.get("lastError")
                        or "Official WebRTC media worker dependencies are missing"
                    ),
                    "severity": "error",
                }
            )
    return payload


def _candidate_bluetooth_audio_address(
    requested_address: str,
    devices: list[dict[str, Any]],
    playback: dict[str, Any],
) -> str:
    connected = {
        str(device.get("address") or "").upper()
        for device in devices
        if device.get("connected") and device.get("supportsA2dp") is not False
    }
    if requested_address and requested_address in connected:
        return requested_address
    for pcm in playback.get("activePcms", []) or []:
        address = str(pcm.get("address") or "").upper()
        if address and address in connected:
            return address
    return ""


def _worker_error_payload(exc: OfficialWebRtcWorkerError, now: Callable[[], float]) -> dict[str, Any]:
    return {
        "ok": False,
        "kind": "webrtc-audio-bridge",
        "running": False,
        "code": exc.code,
        "message": exc.message,
        "lastError": exc.message,
        "detail": exc.detail,
        "audiblePathReady": False,
        "timestamp": int(now() * 1000),
    }
