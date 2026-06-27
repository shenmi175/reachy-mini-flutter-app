from __future__ import annotations

import asyncio
import os
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from typing import Any, Awaitable, Callable, Protocol


BT_MIXER_OUTPUT_DEVICE = os.getenv("REACHY_BT_MIXER_OUTPUT_DEVICE", "bluealsa")


class ProcessLike(Protocol):
    @property
    def returncode(self) -> int | None: ...

    def terminate(self) -> None: ...

    def kill(self) -> None: ...

    async def wait(self) -> int: ...


ProcessStarter = Callable[[list[str], dict[str, str]], Awaitable[ProcessLike]]


@dataclass
class MixerCapability:
    available: bool
    checks: dict[str, bool]
    errors: list[dict[str, Any]]
    python: str | None = None


class BluetoothMixerService:
    """Supervise the controlled GStreamer mixer process.

    The worker mirrors the hello_world mixer shape: a persistent GStreamer
    `audiomixer` pipeline with an ALSA sink targeting BlueALSA. It is explicit
    and opt-in because the current phone-to-Reachy-speaker path still depends on
    BlueALSA A2DP input plus bluealsa-aplay.
    """

    def __init__(
        self,
        *,
        now: Callable[[], float] | None = None,
        output_device: str = BT_MIXER_OUTPUT_DEVICE,
        process_starter: ProcessStarter | None = None,
        capability_probe: Callable[[], Awaitable[MixerCapability]] | None = None,
    ) -> None:
        self.now = now or time.time
        self.output_device = output_device
        self._process: ProcessLike | None = None
        self._process_starter = process_starter or start_worker_process
        self._capability_probe = capability_probe or self._probe_capabilities
        self._last_started_at: int | None = None
        self._last_exit_code: int | None = None
        self._last_error: str | None = None
        self._lock = asyncio.Lock()

    async def status(self) -> dict[str, Any]:
        capability = await self._capability_probe()
        running = self.running
        if self._process and self._process.returncode is not None:
            self._last_exit_code = int(self._process.returncode)
            self._process = None
            running = False
        return {
            "backend": "gstreamer",
            "available": capability.available,
            "running": running,
            "pipeline": "audiomixer -> audioconvert -> audioresample -> alsasink",
            "outputDevice": self.output_device,
            "direction": "reachy-to-bluealsa",
            "autoStart": False,
            "lastStartedAt": self._last_started_at,
            "lastExitCode": self._last_exit_code,
            "lastError": self._last_error,
            "checks": capability.checks,
            "errors": [*capability.errors, *([status_error("mixer_last_error", self._last_error)] if self._last_error else [])],
            "timestamp": int(self.now() * 1000),
        }

    async def restart(self) -> dict[str, Any]:
        async with self._lock:
            await self._stop_locked()
            started = await self._start_locked()
        return {
            "ok": bool(started.get("ok")),
            "message": started.get("message", "ok" if started.get("ok") else "failed to restart Bluetooth mixer"),
            "mixer": await self.status(),
            "timestamp": int(self.now() * 1000),
        }

    async def stop(self) -> dict[str, Any]:
        async with self._lock:
            await self._stop_locked()
        return {"ok": True, "mixer": await self.status(), "timestamp": int(self.now() * 1000)}

    @property
    def running(self) -> bool:
        return bool(self._process and self._process.returncode is None)

    async def _start_locked(self) -> dict[str, Any]:
        if self.running:
            return {"ok": True, "message": "Bluetooth mixer already running"}
        capability = await self._capability_probe()
        if not capability.available:
            self._last_error = first_error_message(capability.errors) or "Bluetooth mixer dependencies are unavailable"
            return {"ok": False, "message": self._last_error}
        argv = worker_command(self.output_device, capability.python)
        try:
            self._process = await self._process_starter(argv, os.environ.copy())
            self._last_started_at = int(self.now() * 1000)
            self._last_exit_code = None
            self._last_error = None
            return {"ok": True, "message": "Bluetooth mixer restarted"}
        except Exception as exc:  # noqa: BLE001
            self._process = None
            self._last_error = str(exc) or exc.__class__.__name__
            return {"ok": False, "message": self._last_error}

    async def _stop_locked(self) -> None:
        process = self._process
        self._process = None
        if not process or process.returncode is not None:
            if process and process.returncode is not None:
                self._last_exit_code = int(process.returncode)
            return
        process.terminate()
        try:
            await asyncio.wait_for(process.wait(), timeout=3.0)
        except asyncio.TimeoutError:
            process.kill()
            await process.wait()
        if process.returncode is not None:
            self._last_exit_code = int(process.returncode)

    async def _probe_capabilities(self) -> MixerCapability:
        python, gi_ok, gst_ok = await asyncio.to_thread(probe_python_gst)
        checks = {
            "python": bool(python),
            "gstLaunch": shutil.which("gst-launch-1.0") is not None,
            "bluealsa": shutil.which("bluealsa") is not None,
            "bluealsaCli": shutil.which("bluealsa-cli") is not None,
        }
        checks["pythonGi"] = gi_ok
        checks["gstPython"] = gst_ok
        errors: list[dict[str, Any]] = []
        if not checks["python"]:
            errors.append(status_error("mixer_python_missing", "Python is required to run the GStreamer Bluetooth mixer"))
        if not checks["gstLaunch"]:
            errors.append(status_error("mixer_gstreamer_missing", "GStreamer is not installed or gst-launch-1.0 is not on PATH"))
        if not checks["pythonGi"] or not checks["gstPython"]:
            errors.append(status_error("mixer_python_gst_missing", "python3-gi and Gst introspection are required for the Bluetooth mixer"))
        if not checks["bluealsa"]:
            errors.append(status_error("mixer_bluealsa_missing", "BlueALSA is required for the mixer output device"))
        return MixerCapability(available=not errors, checks=checks, errors=errors, python=python)


async def start_worker_process(argv: list[str], env: dict[str, str]) -> ProcessLike:
    env["PYTHONUNBUFFERED"] = "1"
    return await asyncio.create_subprocess_exec(
        *argv,
        env=env,
        stdout=asyncio.subprocess.DEVNULL,
        stderr=asyncio.subprocess.DEVNULL,
    )


def worker_command(output_device: str, python: str | None = None) -> list[str]:
    python = python or sys.executable or shutil.which("python3") or "python3"
    return [
        python,
        "-m",
        "reachy_control_agent.bluetooth_mixer_worker",
        "--output-device",
        output_device,
    ]


def probe_python_gst() -> tuple[str | None, bool, bool]:
    for python in python_candidates():
        try:
            result = subprocess.run(
                [
                    python,
                    "-c",
                    (
                        "import gi; "
                        "gi.require_version('Gst','1.0'); "
                        "from gi.repository import Gst; "
                        "Gst.init(None)"
                    ),
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=5,
                check=False,
            )
        except (OSError, subprocess.TimeoutExpired):
            continue
        if result.returncode == 0:
            return python, True, True
        try:
            gi_result = subprocess.run(
                [python, "-c", "import gi"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=5,
                check=False,
            )
        except (OSError, subprocess.TimeoutExpired):
            continue
        if gi_result.returncode == 0:
            return python, True, False
    return None, False, False


def python_candidates() -> list[str]:
    candidates = [
        os.getenv("REACHY_BT_MIXER_PYTHON", ""),
        "/usr/bin/python3",
        shutil.which("python3") or "",
        sys.executable,
    ]
    deduped: list[str] = []
    for candidate in candidates:
        if candidate and candidate not in deduped:
            deduped.append(candidate)
    return deduped


def status_error(code: str, message: str, severity: str = "error") -> dict[str, Any]:
    return {"code": code, "message": message, "severity": severity}


def first_error_message(errors: list[dict[str, Any]]) -> str | None:
    for error in errors:
        message = error.get("message")
        if isinstance(message, str) and message:
            return message
    return None
