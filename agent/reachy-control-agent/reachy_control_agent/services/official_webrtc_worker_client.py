from __future__ import annotations

import asyncio
import base64
import json
import os
import sys
import uuid
from collections import deque
from pathlib import Path
from typing import Any

WORKER_GST_PLUGIN_PATHS = (
    "/opt/gst-plugins-rs/lib/aarch64-linux-gnu/gstreamer-1.0",
    "/usr/local/lib/aarch64-linux-gnu/gstreamer-1.0",
)
WORKER_LD_LIBRARY_PATHS = ("/usr/local/lib/aarch64-linux-gnu",)
WORKER_STDIO_LIMIT = 32 * 1024 * 1024


class OfficialWebRtcWorkerError(Exception):
    def __init__(self, code: str, message: str, detail: Any | None = None) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.detail = detail


class OfficialWebRtcMediaWorkerClient:
    """Small JSON-line client for the isolated official WebRTC media worker."""

    def __init__(
        self,
        *,
        python_executable: str | None = None,
        request_timeout: float = 12.0,
        diagnostics_cache_ttl: float = 30.0,
    ) -> None:
        self._python_executable = python_executable
        self._request_timeout = request_timeout
        self._diagnostics_cache_ttl = diagnostics_cache_ttl
        self._diagnostics_cache: tuple[float, dict[str, Any]] | None = None
        self._process: asyncio.subprocess.Process | None = None
        self._stderr_tail: deque[str] = deque(maxlen=80)
        self._lock = asyncio.Lock()

    async def capture(self, *, daemon_url: str, wait_seconds: float = 5.0) -> dict[str, Any]:
        return await self.request(
            {
                "command": "capture",
                "daemonUrl": daemon_url,
                "waitSeconds": wait_seconds,
            },
            timeout=max(self._request_timeout, wait_seconds + 3.0),
        )

    async def start_camera_runtime(self, *, daemon_url: str, wait_seconds: float = 8.0) -> dict[str, Any]:
        return await self.request(
            {
                "command": "start_camera_runtime",
                "daemonUrl": daemon_url,
                "waitSeconds": wait_seconds,
            },
            timeout=max(self._request_timeout, wait_seconds + 5.0),
        )

    async def stop_camera_runtime(self) -> dict[str, Any]:
        if not self.running:
            return _idle_stream_status({"workerRunning": False})
        return await self.request({"command": "stop_camera_runtime"}, timeout=max(self._request_timeout, 10.0))

    async def camera_status(self) -> dict[str, Any]:
        if not self.running:
            return _idle_stream_status({"workerRunning": False})
        return await self.request({"command": "camera_status"}, timeout=5.0)

    async def latest_frame(
        self,
        *,
        daemon_url: str,
        media_type: str = "image/png",
        wait_seconds: float = 1.0,
        quality: int | None = None,
        max_width: int | None = None,
        max_height: int | None = None,
    ) -> dict[str, Any]:
        payload: dict[str, Any] = {
            "command": "latest_frame",
            "daemonUrl": daemon_url,
            "mediaType": media_type,
            "waitSeconds": wait_seconds,
        }
        if quality is not None:
            payload["quality"] = quality
        if max_width is not None:
            payload["maxWidth"] = max_width
        if max_height is not None:
            payload["maxHeight"] = max_height
        return await self.request(
            payload,
            timeout=max(1.2, wait_seconds + 0.8),
        )

    async def latest_frame_bytes(
        self,
        *,
        daemon_url: str,
        media_type: str = "image/png",
        wait_seconds: float = 1.0,
        quality: int | None = None,
        max_width: int | None = None,
        max_height: int | None = None,
    ) -> tuple[bytes, dict[str, Any]]:
        payload = await self.latest_frame(
            daemon_url=daemon_url,
            media_type=media_type,
            wait_seconds=wait_seconds,
            quality=quality,
            max_width=max_width,
            max_height=max_height,
        )
        data = base64.b64decode(str(payload.get("imageBase64") or ""))
        return data, {key: value for key, value in payload.items() if key != "imageBase64"}

    async def start_recording(self, *, daemon_url: str, path: str) -> dict[str, Any]:
        return await self.request(
            {
                "command": "start_recording",
                "daemonUrl": daemon_url,
                "path": path,
            },
            timeout=max(self._request_timeout, 15.0),
        )

    async def stop_recording(self) -> dict[str, Any]:
        return await self.request({"command": "stop_recording"}, timeout=max(self._request_timeout, 20.0))

    async def recording_status(self) -> dict[str, Any]:
        if not self.running:
            diagnostics = await self.diagnostics()
            recording_ready = bool(diagnostics.get("recordingReady"))
            return _idle_recording_status(
                {
                    "ok": recording_ready,
                    "supported": recording_ready,
                    "workerRunning": self.running,
                    "workerDiagnostics": diagnostics,
                    "blockedReason": None
                    if recording_ready
                    else _dependency_blocked_reason(diagnostics, "recording"),
                }
            )
        return await self.request({"command": "recording_status"}, timeout=5.0)

    async def stream_quality(self) -> dict[str, Any]:
        if not self.running:
            diagnostics = await self.diagnostics()
            camera_ready = bool(diagnostics.get("cameraReady", diagnostics.get("webRtcReady")))
            return _idle_stream_status(
                {
                    "ok": camera_ready,
                    "workerRunning": self.running,
                    "workerIdle": True,
                    "workerDiagnostics": diagnostics,
                }
            )
        return await self.request({"command": "stream_quality"}, timeout=5.0)

    async def diagnostics(self) -> dict[str, Any]:
        if self.running:
            payload = await self.request({"command": "diagnostics"}, timeout=5.0)
            stderr_text = _stderr_tail_text(self._stderr_tail)
            return {**payload, **({"stderrTail": stderr_text} if stderr_text else {})}
        async with self._lock:
            cached = self._cached_diagnostics()
            if cached is not None:
                return cached
            payload = await self._diagnostics_probe()
            self._diagnostics_cache = (asyncio.get_running_loop().time(), dict(payload))
            return dict(payload)

    async def start_bluetooth_audio(self, *, daemon_url: str, address: str) -> dict[str, Any]:
        return await self.request(
            {
                "command": "start_bluetooth_audio",
                "daemonUrl": daemon_url,
                "address": address,
            },
            timeout=max(self._request_timeout, 15.0),
        )

    async def stop_bluetooth_audio(self) -> dict[str, Any]:
        if not self.running:
            return _idle_bluetooth_status({"workerRunning": False, "stopped": True})
        return await self.request({"command": "stop_bluetooth_audio"}, timeout=max(self._request_timeout, 10.0))

    async def bluetooth_audio_status(self) -> dict[str, Any]:
        if not self.running:
            diagnostics = self._cached_diagnostics()
            if diagnostics is None:
                return _idle_bluetooth_status(
                    {
                        "ok": True,
                        "workerRunning": self.running,
                        "dependenciesReady": None,
                        "detail": "worker_dependency_probe_deferred",
                    }
                )
            bluetooth_ready = bool(diagnostics.get("bluetoothReady"))
            return _idle_bluetooth_status(
                {
                    "ok": bluetooth_ready,
                    "workerRunning": self.running,
                    "workerDiagnostics": diagnostics,
                    "dependenciesReady": bluetooth_ready,
                    "blockedReason": None
                    if bluetooth_ready
                    else _dependency_blocked_reason(diagnostics, "bluetooth"),
                }
            )
        return await self.request({"command": "bluetooth_audio_status"}, timeout=5.0)

    @property
    def running(self) -> bool:
        return self._process is not None and self._process.returncode is None

    async def request(self, payload: dict[str, Any], *, timeout: float | None = None) -> dict[str, Any]:
        async with self._lock:
            process = await self._ensure_process()
            if process.stdin is None or process.stdout is None:
                await self._reset_process()
                raise OfficialWebRtcWorkerError(
                    "media_webrtc_worker_unavailable",
                    "Official WebRTC media worker pipes are unavailable",
                    self._diagnostic_detail(),
                )
            request_id = uuid.uuid4().hex
            request_payload = {**payload, "id": request_id}
            try:
                process.stdin.write((json.dumps(request_payload, separators=(",", ":")) + "\n").encode("utf-8"))
                await process.stdin.drain()
                line = await asyncio.wait_for(process.stdout.readline(), timeout=timeout or self._request_timeout)
            except asyncio.CancelledError:
                await self._reset_process()
                raise
            except asyncio.TimeoutError as exc:
                await self._reset_process()
                raise OfficialWebRtcWorkerError(
                    "media_webrtc_worker_timeout",
                    f"Official WebRTC media worker timed out handling {payload.get('command')}",
                    self._diagnostic_detail(),
                ) from exc
            except (BrokenPipeError, ConnectionError) as exc:
                await self._reset_process()
                raise OfficialWebRtcWorkerError(
                    "media_webrtc_worker_unavailable",
                    "Official WebRTC media worker is not accepting requests",
                    self._diagnostic_detail(),
                ) from exc
            if not line:
                await self._reset_process()
                raise OfficialWebRtcWorkerError(
                    "media_webrtc_worker_exited",
                    "Official WebRTC media worker exited without a response",
                    self._diagnostic_detail(),
                )
            try:
                response = json.loads(line.decode("utf-8"))
            except json.JSONDecodeError as exc:
                await self._reset_process()
                raise OfficialWebRtcWorkerError(
                    "media_webrtc_worker_invalid_response",
                    "Official WebRTC media worker returned non-JSON output",
                    self._diagnostic_detail({"line": line.decode("utf-8", errors="replace")[:500]}),
                ) from exc
            if response.get("id") != request_id:
                detail = {"expected": request_id, "actual": response.get("id")}
                await self._reset_process()
                raise OfficialWebRtcWorkerError(
                    "media_webrtc_worker_response_mismatch",
                    "Official WebRTC media worker response id did not match request id",
                    self._diagnostic_detail(detail),
                )
            if response.get("ok") is False:
                error = response.get("error") if isinstance(response.get("error"), dict) else {}
                raise OfficialWebRtcWorkerError(
                    str(error.get("code") or "media_webrtc_worker_error"),
                    str(error.get("message") or "Official WebRTC media worker failed"),
                    self._diagnostic_detail(error.get("detail")),
                )
            data = response.get("data")
            result = data if isinstance(data, dict) else {"ok": True, "data": data}
            if result.get("workerIdle") is True:
                await self._reset_process()
            return result

    async def _ensure_process(self) -> asyncio.subprocess.Process:
        if self.running and self._process is not None:
            return self._process
        await self._reset_process()
        python = self._python_executable or _select_worker_python()
        self._stderr_tail.clear()
        env = dict(os.environ)
        env.setdefault("PYTHONUNBUFFERED", "1")
        env = worker_subprocess_environment(env)
        source_root = str(Path(__file__).resolve().parents[2])
        env["PYTHONPATH"] = source_root if not env.get("PYTHONPATH") else f"{source_root}{os.pathsep}{env['PYTHONPATH']}"
        process = await asyncio.create_subprocess_exec(
            python,
            "-m",
            "reachy_control_agent.workers.official_webrtc_media_worker",
            stdin=asyncio.subprocess.PIPE,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
            env=env,
            limit=WORKER_STDIO_LIMIT,
        )
        if process.stderr is not None:
            asyncio.create_task(_drain_stderr(process.stderr, self._stderr_tail))
        self._process = process
        return process

    async def _diagnostics_probe(self) -> dict[str, Any]:
        python = self._python_executable or _select_worker_python()
        env = dict(os.environ)
        env.setdefault("PYTHONUNBUFFERED", "1")
        env = worker_subprocess_environment(env)
        source_root = str(Path(__file__).resolve().parents[2])
        env["PYTHONPATH"] = source_root if not env.get("PYTHONPATH") else f"{source_root}{os.pathsep}{env['PYTHONPATH']}"
        code = (
            "import json;"
            "from reachy_control_agent.workers.official_webrtc_media_worker import worker_dependency_diagnostics;"
            "print(json.dumps(worker_dependency_diagnostics(), separators=(',', ':')))"
        )
        try:
            process = await asyncio.create_subprocess_exec(
                python,
                "-c",
                code,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
                env=env,
                limit=1024 * 1024,
            )
            stdout, stderr = await asyncio.wait_for(process.communicate(), timeout=8.0)
        except asyncio.TimeoutError as exc:
            raise OfficialWebRtcWorkerError(
                "media_webrtc_dependency_probe_timeout",
                "Official WebRTC media worker dependency probe timed out",
            ) from exc
        except OSError as exc:
            raise OfficialWebRtcWorkerError(
                "media_webrtc_dependency_probe_failed",
                str(exc) or exc.__class__.__name__,
            ) from exc
        if process.returncode != 0:
            raise OfficialWebRtcWorkerError(
                "media_webrtc_dependency_probe_failed",
                stderr.decode("utf-8", errors="replace").strip() or "Official WebRTC dependency probe failed",
            )
        try:
            payload = json.loads(stdout.decode("utf-8"))
        except json.JSONDecodeError as exc:
            raise OfficialWebRtcWorkerError(
                "media_webrtc_dependency_probe_failed",
                "Official WebRTC dependency probe returned invalid JSON",
                {"stdout": stdout.decode("utf-8", errors="replace")[:500]},
            ) from exc
        result = payload if isinstance(payload, dict) else {"ok": False, "detail": payload}
        if isinstance(result, dict):
            stderr_text = _stderr_tail_text(self._stderr_tail)
            if stderr_text:
                result = {**result, "stderrTail": stderr_text}
        return result

    def _cached_diagnostics(self) -> dict[str, Any] | None:
        cached = self._diagnostics_cache
        if cached is None:
            return None
        cached_at, payload = cached
        if asyncio.get_running_loop().time() - cached_at > self._diagnostics_cache_ttl:
            self._diagnostics_cache = None
            return None
        return dict(payload)

    async def _reset_process(self) -> None:
        process = self._process
        self._process = None
        if process is None or process.returncode is not None:
            return
        process.terminate()
        try:
            await asyncio.wait_for(process.wait(), timeout=3.0)
        except asyncio.TimeoutError:
            process.kill()
            await process.wait()

    def _diagnostic_detail(self, detail: Any | None = None) -> dict[str, Any]:
        payload = dict(detail) if isinstance(detail, dict) else {"detail": detail} if detail is not None else {}
        stderr_text = _stderr_tail_text(self._stderr_tail)
        if stderr_text:
            payload["stderrTail"] = stderr_text
        return payload


def default_official_media_worker() -> OfficialWebRtcMediaWorkerClient:
    global _DEFAULT_WORKER
    try:
        return _DEFAULT_WORKER
    except NameError:
        _DEFAULT_WORKER = OfficialWebRtcMediaWorkerClient()
        return _DEFAULT_WORKER


def _select_worker_python() -> str:
    configured = os.getenv("REACHY_OFFICIAL_PYTHON")
    if configured:
        return configured
    daemon_python = Path("/venvs/mini_daemon/bin/python")
    if daemon_python.exists():
        return str(daemon_python)
    return sys.executable


def worker_subprocess_environment(base_env: dict[str, str] | None = None) -> dict[str, str]:
    env = dict(base_env or os.environ)
    env["GST_PLUGIN_PATH"] = _prepend_path_list(env.get("GST_PLUGIN_PATH"), WORKER_GST_PLUGIN_PATHS)
    env["LD_LIBRARY_PATH"] = _prepend_path_list(env.get("LD_LIBRARY_PATH"), WORKER_LD_LIBRARY_PATHS)
    return env


def _prepend_path_list(existing: str | None, defaults: tuple[str, ...]) -> str:
    parts: list[str] = []
    seen: set[str] = set()
    for value in (*defaults, *((existing or "").split(os.pathsep))):
        item = value.strip()
        if not item or item in seen:
            continue
        seen.add(item)
        parts.append(item)
    return os.pathsep.join(parts)


def _dependency_blocked_reason(diagnostics: dict[str, Any], mode: str) -> str:
    missing = [str(item) for item in diagnostics.get("missing") or []]
    code = "media_webrtc_dependency_missing"
    if mode == "recording":
        camera_missing = [str(item) for item in diagnostics.get("cameraMissing") or []]
        if camera_missing:
            missing = camera_missing + missing
            code = "media_local_camera_dependency_missing"
    if mode == "bluetooth":
        missing.extend(str(item) for item in diagnostics.get("bluetoothMissing") or [])
    if mode == "recording" and not diagnostics.get("h264Encoder"):
        missing.append("h264 encoder")
    if not missing:
        return code
    return code + ": " + ", ".join(missing)


async def _drain_stderr(stream: asyncio.StreamReader, tail: deque[str]) -> None:
    while True:
        chunk = await stream.readline()
        if not chunk:
            return
        text = chunk.decode("utf-8", errors="replace").rstrip()
        if text:
            tail.append(text)


def _stderr_tail_text(tail: deque[str]) -> str:
    return "\n".join(tail)


def _idle_recording_status(extra: dict[str, Any] | None = None) -> dict[str, Any]:
    return {
        "ok": True,
        "supported": True,
        "state": "idle",
        "running": False,
        "path": None,
        "durationMs": 0,
        "sizeBytes": 0,
        "videoFrames": 0,
        "audioSamples": 0,
        "hasAudio": False,
        "audioReady": False,
        "audioRequired": False,
        "videoCodec": "h264",
        "audioCodec": "none",
        "mediaType": "video/mp4",
        "frameFresh": False,
        "lastFrameAgeMs": None,
        "workerOwner": "agent-official-local-camera-worker",
        "staleReason": "recording_idle",
        "detail": "idle",
        **(extra or {}),
    }


def _idle_stream_status(extra: dict[str, Any] | None = None) -> dict[str, Any]:
    return {
        "ok": True,
        "available": False,
        "metricsComplete": False,
        "source": "official-local",
        "width": None,
        "height": None,
        "fps": None,
        "frames": 0,
        "frameCount": 0,
        "frameFresh": False,
        "lastFrameAgeMs": None,
        "workerOwner": "agent-official-local-camera-worker",
        "staleReason": "media_session_idle",
        "lastError": None,
        "detail": "official local camera worker is idle",
        **(extra or {}),
    }


def _idle_bluetooth_status(extra: dict[str, Any] | None = None) -> dict[str, Any]:
    return {
        "ok": True,
        "kind": "webrtc-audio-bridge",
        "running": False,
        "address": None,
        "bluealsaPcm": None,
        "webRtcConnected": False,
        "buffers": 0,
        "bytes": 0,
        "audiblePathReady": False,
        "lastError": None,
        "detail": "idle",
        **(extra or {}),
    }
