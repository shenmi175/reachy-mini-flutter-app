from __future__ import annotations

import os
import time
from pathlib import Path
from typing import Any, Callable, Awaitable

from .services.audio import (
    BLUEALSA_OUTPUT_PCM,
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
BLUETOOTH_AUDIO_UNSUPPORTED_CODE = "bluetooth_audio_official_path_unsupported"
BLUETOOTH_AUDIO_UNSUPPORTED_MESSAGE = (
    "The official Reachy daemon does not provide an audio-only WebRTC producer; "
    "the combined media producer activates video and is not allowed for Bluetooth playback."
)
BLUETOOTH_HELPER = "/opt/reachy-control-agent/deploy/bluetooth-player-helper.sh"


def _parse_systemd_properties(output: str) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in output.splitlines():
        key, separator, value = line.partition("=")
        if separator and key:
            values[key] = value
    return values


def _safe_int(value: Any) -> int:
    try:
        return int(value or 0)
    except (TypeError, ValueError):
        return 0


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
        self._exclusive: dict[str, Any] = {
            "state": "idle",
            "running": False,
            "address": "",
            "playerPid": None,
            "speakerOwner": "",
            "cpuPercent": None,
            "rssBytes": None,
            "underrunCount": None,
            "droppedFrames": None,
            "lastError": "",
            "outputPcm": BLUEALSA_OUTPUT_PCM,
            "alsaSinkOpen": False,
            "alsaPcmDevice": "",
            "audioOpenError": "",
        }
        self._player_cpu_sample: tuple[int, float, float] | None = None
        self._last_sink_opened_at: int | None = None

    async def bluetooth_status(self) -> dict[str, Any]:
        await self.pairing.expire_if_needed()
        controller = await self._cached("controller", 2.0, self._controller_status)
        backend = await self._cached("backend", 5.0, self.detect_audio_backend)
        connected = await self._cached("connected_devices", 3.0, self._connected_devices)
        playback = await self._cached(
            "bluealsa_playback",
            2.0,
            self.audio_runtime.bluealsa_playback_status,
        )
        exclusive = await self.audio_bridge_status(
            devices=connected,
            playback=playback,
        )
        errors = [*controller.get("errors", []), *backend.get("errors", [])]
        return {
            "available": bool(controller.get("available") and self.runner.exists("bluetoothctl")),
            "audioBridgeSupported": bool(
                backend.get("mode") == "bluealsa" and self.runner.exists("bluealsa-aplay")
            ),
            "audioBridgeUnsupportedReason": None,
            "controller": controller,
            "backend": backend,
            "pairing": self.pairing_state(),
            "connectedDevices": connected,
            "transportState": str(playback.get("transportState") or "idle"),
            "playback": playback,
            "exclusivePlayer": exclusive,
            "playerPid": exclusive.get("playerPid"),
            "speakerOwner": exclusive.get("speakerOwner"),
            "pcmRunning": bool(exclusive.get("pcmRunning")),
            "outputPcm": exclusive.get("outputPcm"),
            "alsaSinkOpen": bool(exclusive.get("alsaSinkOpen")),
            "alsaPcmDevice": exclusive.get("alsaPcmDevice"),
            "lastSinkOpenedAt": exclusive.get("lastSinkOpenedAt"),
            "audioOpenError": exclusive.get("audioOpenError"),
            "underrunCount": exclusive.get("underrunCount"),
            "droppedFrames": exclusive.get("droppedFrames"),
            "cpuPercent": exclusive.get("cpuPercent"),
            "rssBytes": exclusive.get("rssBytes"),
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
        diagnostics["errors"] = [
            error
            for error in diagnostics.get("errors", [])
            if error.get("code") != "unsupported_official_daemon_capability"
        ]
        return diagnostics

    async def set_default_audio_route(self, route_id: str) -> dict[str, Any]:
        routes = await self.audio_routes()
        result = await self.audio_runtime.set_default_audio_route(route_id, routes)
        if "command" in result:
            self._invalidate("backend")
        return result

    async def bluealsa_playback_status(self) -> dict[str, Any]:
        return await self.audio_runtime.bluealsa_playback_status()

    async def start_exclusive_playback(self, address: str) -> dict[str, Any]:
        normalized = normalize_mac_address(address)
        if not self.runner.exists("bluealsa-aplay"):
            raise RuntimeError("bluealsa_player_version_unsupported")
        version = await self.runner.run(["bluealsa-aplay", "--version"], timeout=3)
        if not version.ok or "v4." not in (version.stdout + version.stderr):
            raise RuntimeError("bluealsa_player_version_unsupported")
        help_result = await self.runner.run(["bluealsa-aplay", "--help"], timeout=3)
        help_text = help_result.stdout + help_result.stderr
        required_options = {
            "--single-audio",
            "--pcm-buffer-time",
            "--pcm-period-time",
            "--volume",
            "--pcm",
        }
        if not help_result.ok or not all(option in help_text for option in required_options):
            raise RuntimeError("bluealsa_player_version_unsupported")
        command = await self.runner.run(
            ["sudo", "-n", BLUETOOTH_HELPER, "start", normalized],
            timeout=10,
        )
        if not command.ok:
            self._exclusive = {
                **self._exclusive,
                "state": "faulted",
                "running": False,
                "address": normalized,
                "lastError": command.stderr or command.stdout,
            }
            raise RuntimeError(self._exclusive["lastError"] or "bluealsa_player_start_failed")
        self._exclusive = {
            "state": "bluetooth",
            "running": True,
            "address": normalized,
            "playerPid": None,
            "speakerOwner": "bluealsa-aplay",
            "cpuPercent": None,
            "rssBytes": None,
            "underrunCount": None,
            "droppedFrames": None,
            "lastError": "",
            "startedAt": int(self.now() * 1000),
            "outputPcm": BLUEALSA_OUTPUT_PCM,
            "alsaSinkOpen": False,
            "alsaPcmDevice": "",
            "audioOpenError": "",
        }
        player = await self._exclusive_player_status(normalized)
        if player.get("activeState") and player.get("activeState") != "active":
            self._exclusive.update(
                state="faulted",
                running=False,
                lastError="bluealsa_player_start_failed",
                **player,
            )
            raise RuntimeError("bluealsa_player_start_failed")
        self._exclusive.update(player)
        return {**self._exclusive, "command": command.as_dict()}

    async def stop_exclusive_playback(self, address: str = "") -> dict[str, Any]:
        normalized = normalize_mac_address(address or str(self._exclusive.get("address") or ""))
        command = await self.runner.run(
            ["sudo", "-n", BLUETOOTH_HELPER, "stop", normalized],
            timeout=10,
        )
        self._exclusive = {
            "state": "idle",
            "running": False,
            "address": normalized,
            "playerPid": None,
            "speakerOwner": "",
            "cpuPercent": None,
            "rssBytes": None,
            "underrunCount": None,
            "droppedFrames": None,
            "lastError": "" if command.ok else command.stderr or command.stdout,
            "stoppedAt": int(self.now() * 1000),
            "outputPcm": BLUEALSA_OUTPUT_PCM,
            "alsaSinkOpen": False,
            "alsaPcmDevice": "",
            "audioOpenError": "",
        }
        self._player_cpu_sample = None
        return {**self._exclusive, "command": command.as_dict()}

    async def audio_bridge_status(
        self,
        *,
        devices: list[dict[str, Any]] | None = None,
        playback: dict[str, Any] | None = None,
        include_diagnostics: bool = False,
    ) -> dict[str, Any]:
        return await self._apply_bluetooth_liveness(
            {
                **_unsupported_bluetooth_audio_payload(self.now),
                **self._exclusive,
                "ok": bool(self._exclusive.get("running")),
                "supported": True,
                "dependenciesReady": self.runner.exists("bluealsa-aplay"),
                "kind": "bluetooth_exclusive",
                "code": "",
                "blockedReason": "",
                "message": "Exclusive BlueALSA speaker mode is ready",
                "detail": "bluetooth_exclusive_ready",
                "lastError": str(self._exclusive.get("lastError") or ""),
            },
            devices=devices,
            playback=playback,
        )

    async def _apply_bluetooth_liveness(
        self,
        payload: dict[str, Any],
        *,
        devices: list[dict[str, Any]] | None = None,
        playback: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        devices = devices if devices is not None else await self._cached(
            "connected_devices",
            3.0,
            self._connected_devices,
        )
        playback = playback if playback is not None else await self._cached(
            "bluealsa_playback",
            2.0,
            self.audio_runtime.bluealsa_playback_status,
        )
        if payload.get("running") and payload.get("address"):
            player = await self._exclusive_player_status(str(payload["address"]))
            payload.update(player)
            if player.get("activeState") and player.get("activeState") != "active":
                payload.update(
                    state="faulted",
                    running=False,
                    lastError=f"bluealsa player exited ({player.get('execMainStatus')})",
                    exitReason="bluealsa_player_exited",
                )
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
        matching_transport = next(
            (
                transport
                for transport in playback.get("transports", []) or []
                if str(transport.get("address") or "").upper() == effective_address
            ),
            None,
        )
        transport_state = str(
            (matching_transport or {}).get("state") or playback.get("transportState") or "idle"
        )
        exclusive_running = bool(
            payload.get("running") and payload.get("kind") == "bluetooth_exclusive"
        )
        worker_input_ready = bool(payload.get("machineInputReady") or exclusive_running)
        machine_input_ready = bool(
            payload.get("running")
            and connected
            and pcm_active
            and transport_state == "active"
            and worker_input_ready
        )
        machine_ready = bool(
            exclusive_running
            and payload.get("activeState") == "active"
            and bool(payload.get("playerPid"))
            and bool(payload.get("alsaSinkOpen"))
            and connected
            and pcm_active
            and transport_state == "active"
        )
        stale_reason = payload.get("staleReason")
        if payload.get("running") and not connected:
            stale_reason = "bluetooth_device_disconnected"
        elif payload.get("running") and not pcm_active:
            stale_reason = "bluealsa_pcm_inactive"
        elif payload.get("running") and not payload.get("alsaSinkOpen"):
            stale_reason = "alsa_sink_not_open"
        return {
            **payload,
            "connected": connected,
            "connectedDevices": devices,
            "candidateAddress": candidate_address or None,
            "bluealsaPcmActive": pcm_active,
            "transportState": transport_state,
            "pcmRunning": machine_ready,
            "activePcms": active_pcms,
            "machineInputReady": machine_input_ready,
            "machinePathReady": machine_ready,
            "audiblePathReady": machine_ready,
            "humanAudibleConfirmed": False,
            "staleReason": stale_reason,
            "detail": stale_reason
            or (
                "bluetooth_pcm_ready"
                if connected and pcm_active and not payload.get("running")
                else payload.get("detail")
            ),
            "playback": playback,
        }

    async def _exclusive_player_status(self, address: str) -> dict[str, Any]:
        if not self.runner.exists("systemctl"):
            return {}
        normalized = normalize_mac_address(address)
        unit = f"reachy-bluetooth-audio@{normalized}.service"
        result = await self.runner.run(
            [
                "systemctl",
                "show",
                unit,
                "--property=MainPID",
                "--property=ActiveState",
                "--property=SubState",
                "--property=ExecMainStatus",
                "--no-pager",
            ],
            timeout=3,
        )
        if not result.ok:
            return {"playerStatusError": result.stderr or result.stdout}
        values = _parse_systemd_properties(result.stdout)
        pid = _safe_int(values.get("MainPID"))
        resources = self._sample_player_resources(pid)
        sink = await self._inspect_player_alsa_sink(pid)
        return {
            "playerPid": pid or None,
            "activeState": values.get("ActiveState", ""),
            "subState": values.get("SubState", ""),
            "execMainStatus": _safe_int(values.get("ExecMainStatus")),
            **sink,
            **resources,
        }

    async def _inspect_player_alsa_sink(self, pid: int) -> dict[str, Any]:
        """Prove that the managed player opened an ALSA playback device.

        BlueZ transport and BlueALSA PCM state describe the input side only.  The
        output side is authoritative only when the player process itself owns a
        playback fd under /dev/snd.
        """
        devices: list[str] = []
        error = ""
        if pid > 0:
            result = await self.runner.run(
                ["sudo", "-n", BLUETOOTH_HELPER, "inspect", str(pid)],
                timeout=3,
            )
            if result.ok:
                devices.extend(
                    line.strip()
                    for line in result.stdout.splitlines()
                    if line.strip().startswith("/dev/snd/pcmC")
                    and line.strip().endswith("p")
                )
            else:
                error = result.stderr or result.stdout or "alsa sink inspection failed"
        devices = sorted(set(devices))
        sink_open = bool(devices)
        if sink_open and self._last_sink_opened_at is None:
            self._last_sink_opened_at = int(self.now() * 1000)
        elif not sink_open and pid <= 0:
            self._last_sink_opened_at = None
        return {
            "alsaSinkOpen": sink_open,
            "alsaPcmDevice": devices[0] if devices else "",
            "alsaPcmDevices": devices,
            "lastSinkOpenedAt": self._last_sink_opened_at,
            "audioOpenError": error,
        }

    def _sample_player_resources(self, pid: int) -> dict[str, Any]:
        if pid <= 0:
            self._player_cpu_sample = None
            return {"cpuPercent": None, "rssBytes": None}
        process_root = Path("/proc") / str(pid)
        rss_bytes: int | None = None
        try:
            for line in (process_root / "status").read_text(encoding="utf-8", errors="replace").splitlines():
                if line.startswith("VmRSS:"):
                    rss_bytes = _safe_int(line.split()[1]) * 1024
                    break
        except OSError:
            pass
        cpu_percent: float | None = None
        try:
            fields = (process_root / "stat").read_text(encoding="utf-8", errors="replace").split()
            ticks = float(fields[13]) + float(fields[14])
            sampled_at = time.monotonic()
            prior = self._player_cpu_sample
            if prior and prior[0] == pid and sampled_at > prior[2]:
                clock_ticks = float(os.sysconf("SC_CLK_TCK"))
                cpu_percent = max(0.0, (ticks - prior[1]) / clock_ticks / (sampled_at - prior[2]) * 100.0)
            self._player_cpu_sample = (pid, ticks, sampled_at)
        except (OSError, ValueError, IndexError):
            self._player_cpu_sample = None
        return {"cpuPercent": cpu_percent, "rssBytes": rss_bytes}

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
    def __init__(self, *, now: Callable[[], float]) -> None:
        self.now = now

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
    route_available = bool(
        backend.get("tools", {}).get("bluealsa") and bridge.get("dependenciesReady")
    )
    next_routes: list[dict[str, Any]] = []
    for route in payload.get("routes", []):
        if not isinstance(route, dict):
            continue
        next_route = dict(route)
        if next_route.get("id") == "bluealsa-reachy-speaker":
            next_route.update(
                {
                    "name": "Bluetooth A2DP (exclusive speaker)",
                    "kind": "bluetooth-exclusive",
                    "available": route_available,
                    "default": bool(bridge.get("running")),
                    "status": bridge,
                }
            )
        next_routes.append(next_route)
    payload["routes"] = next_routes
    payload["bluetoothBridge"] = bridge
    payload["bluetoothBridgeSupported"] = True
    payload["audiblePathReady"] = bool(bridge.get("audiblePathReady"))
    filtered_errors: list[dict[str, Any]] = []
    for error in payload.get("errors", []):
        code = error.get("code")
        # Exclusive BlueALSA is now a supported project mode, so the legacy
        # "official daemon capability" error is never an accurate diagnosis.
        if code == "unsupported_official_daemon_capability":
            continue
        if (
            route_available
            and code == "audio_stream_not_audible"
            and not bool(payload.get("outputBusy"))
        ):
            continue
        filtered_errors.append(error)
    payload["errors"] = filtered_errors
    if route_available:
        payload["defaultRouteId"] = "bluealsa-reachy-speaker" if bridge.get("running") else None
        payload["reachySpeakerRouteId"] = "bluealsa-reachy-speaker"
        payload["ok"] = not bool(payload.get("outputBusy"))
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


def _unsupported_bluetooth_audio_payload(now: Callable[[], float]) -> dict[str, Any]:
    return {
        "ok": False,
        "supported": False,
        "dependenciesReady": False,
        "kind": "official-daemon-audio-only-unavailable",
        "running": False,
        "requested": False,
        "code": BLUETOOTH_AUDIO_UNSUPPORTED_CODE,
        "lastError": BLUETOOTH_AUDIO_UNSUPPORTED_MESSAGE,
        "message": BLUETOOTH_AUDIO_UNSUPPORTED_MESSAGE,
        "detail": BLUETOOTH_AUDIO_UNSUPPORTED_CODE,
        "blockedReason": BLUETOOTH_AUDIO_UNSUPPORTED_CODE,
        "machineInputReady": False,
        "machinePathReady": False,
        "audiblePathReady": False,
        "humanAudibleConfirmed": False,
        "timestamp": int(now() * 1000),
    }
