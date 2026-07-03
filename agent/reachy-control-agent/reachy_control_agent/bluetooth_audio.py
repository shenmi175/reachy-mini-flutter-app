from __future__ import annotations

import os
import time
from typing import Any, Callable, Awaitable

import httpx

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


class BluetoothAudioService:
    def __init__(
        self,
        runner: ControlledCommandRunner | None = None,
        now: Callable[[], float] | None = None,
        mixer: Any | None = None,
    ) -> None:
        self.runner = runner or ControlledCommandRunner()
        self.now = now or time.time
        self.mixer = mixer or DaemonAudioMixerStatusProxy(now=self.now)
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
        return await self.audio_runtime.audio_routes(backend)

    async def audio_diagnostics(self) -> dict[str, Any]:
        backend = await self._cached("backend", 5.0, self.detect_audio_backend)
        connected_devices = await self._connected_devices()
        return await self.audio_runtime.audio_diagnostics(backend, connected_devices)

    async def set_default_audio_route(self, route_id: str) -> dict[str, Any]:
        routes = await self.audio_routes()
        result = await self.audio_runtime.set_default_audio_route(route_id, routes)
        if "command" in result:
            self._invalidate("backend")
        return result

    async def bluealsa_playback_status(self) -> dict[str, Any]:
        return await self.audio_runtime.bluealsa_playback_status()

    async def restart_user_audio(self) -> dict[str, Any]:
        result = await self.audio_runtime.restart_user_audio()
        self._cache.clear()
        return result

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
        try:
            async with httpx.AsyncClient(timeout=httpx.Timeout(2.0, connect=0.5)) as client:
                response = await client.get(f"{self.daemon_url}/api/media/audio-mixer/status")
            response.raise_for_status()
            payload = response.json()
            if isinstance(payload, dict):
                return payload
        except Exception as exc:  # noqa: BLE001
            return {
                "backend": "daemon-gst-media-server",
                "available": False,
                "running": False,
                "managedBy": "reachy-mini-daemon",
                "autoStart": False,
                "errors": [
                    {
                        "code": "daemon_audio_mixer_status_unavailable",
                        "message": str(exc),
                        "severity": "warn",
                    }
                ],
                "timestamp": int(self.now() * 1000),
            }
        return {
            "backend": "daemon-gst-media-server",
            "available": True,
            "running": False,
            "managedBy": "reachy-mini-daemon",
            "autoStart": False,
            "errors": [],
            "timestamp": int(self.now() * 1000),
        }
