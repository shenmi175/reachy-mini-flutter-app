from __future__ import annotations

import base64
import json
import os
import re
import struct
import subprocess
import sys
import threading
import time
import traceback
import urllib.request
import zlib
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

PREVIEW_FRAME_PATH = Path(os.getenv("REACHY_AGENT_CAMERA_PREVIEW_FRAME", "/tmp/reachy-agent-camera-preview.jpg"))
PREVIEW_META_PATH = Path(os.getenv("REACHY_AGENT_CAMERA_PREVIEW_META", "/tmp/reachy-agent-camera-preview.json"))
PREVIEW_MAX_WIDTH = 320
PREVIEW_MAX_HEIGHT = 180
PREVIEW_JPEG_QUALITY = 35
PREVIEW_MAX_AGE_SECONDS = 0.8


def main() -> None:
    worker = OfficialWebRtcMediaWorker()
    for raw_line in sys.stdin:
        if not raw_line.strip():
            continue
        try:
            request = json.loads(raw_line)
            request_id = request.get("id")
            data = worker.handle(request)
            _write_response({"id": request_id, "ok": True, "data": data})
        except WorkerError as exc:
            _write_response(
                {
                    "id": _request_id(raw_line),
                    "ok": False,
                    "error": {"code": exc.code, "message": exc.message, "detail": exc.detail},
                }
            )
        except Exception as exc:  # noqa: BLE001
            traceback.print_exc(file=sys.stderr)
            _write_response(
                {
                    "id": _request_id(raw_line),
                    "ok": False,
                    "error": {
                        "code": "media_webrtc_worker_error",
                        "message": str(exc) or exc.__class__.__name__,
                    },
                }
            )


class WorkerError(Exception):
    def __init__(self, code: str, message: str, detail: Any | None = None) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.detail = detail


class OfficialWebRtcMediaWorker:
    def __init__(self) -> None:
        self._session: OfficialMediaSession | None = None
        self._session_daemon_url: str | None = None
        self._bluetooth_session: OfficialMediaSession | None = None
        self._bluetooth_session_daemon_url: str | None = None
        self._recording: RecordingWorker | None = None
        self._bluetooth: BluetoothAudioBridgeWorker | None = None
        self._camera_runtime_active = False

    def handle(self, request: dict[str, Any]) -> dict[str, Any]:
        command = str(request.get("command") or "")
        if command == "diagnostics":
            return self.diagnostics()
        if command == "start_camera_runtime":
            self._require_dependencies("capture")
            self._camera_runtime_active = True
            session, frame = self._ensure_session_with_fresh_frame(
                str(request.get("daemonUrl") or ""),
                float(request.get("waitSeconds") or 8.0),
            )
            if frame is None:
                self._camera_runtime_active = False
                self._maybe_close_idle_session()
                raise WorkerError(
                    "media_camera_no_fresh_frame",
                    "Official local camera worker did not receive a fresh video frame",
                    session.status(),
                )
            return {**session.status(), "workerIdle": False}
        if command == "stop_camera_runtime":
            self._camera_runtime_active = False
            self._maybe_close_idle_session()
            return idle_stream_status({"workerDiagnostics": self._diagnostics_safe(), "workerIdle": self._is_worker_idle()})
        if command == "camera_status":
            if self._session is None:
                return idle_stream_status({"workerDiagnostics": self._diagnostics_safe()})
            return self._session.status()
        if command == "latest_frame":
            if self._session is None and not self._has_active_owner():
                raise WorkerError(
                    "media_camera_runtime_not_active",
                    "Start the Agent camera runtime before requesting live preview frames",
                    idle_stream_status(),
                )
            self._require_dependencies("capture")
            session = self._ensure_session(str(request.get("daemonUrl") or ""))
            session.start_frame_pump()
            wait_seconds = min(max(float(request.get("waitSeconds") or 0.15), 0.0), 0.25)
            frame = session.fresh_frame()
            if frame is None:
                frame = session.wait_fresh_frame(wait_seconds)
            if frame is None:
                raise WorkerError(
                    "media_camera_no_fresh_frame",
                    "Official local camera worker has no fresh video frame",
                    session.status(),
                )
            encoded_frame = resize_bgr_to_fit(
                frame,
                int(request.get("maxWidth") or 0),
                int(request.get("maxHeight") or 0),
            )
            media_type = str(request.get("mediaType") or "image/png").lower()
            if "png" in media_type:
                encoded = encode_png_from_bgr(encoded_frame)
                media_type = "image/png"
            else:
                encoded = encode_jpeg_from_bgr(encoded_frame, int(request.get("quality") or 82))
                media_type = "image/jpeg"
            session_status = session.status()
            return {
                "ok": True,
                "mediaType": media_type,
                "imageBase64": base64.b64encode(encoded).decode("ascii"),
                "width": int(encoded_frame.shape[1]),
                "height": int(encoded_frame.shape[0]),
                "sourceWidth": int(frame.shape[1]),
                "sourceHeight": int(frame.shape[0]),
                "capturedAtMs": int(time.time() * 1000),
                "source": session_status.get("source") or "official-local",
                "frameFresh": True,
                "frameCount": session.frame_count,
                "lastFrameAgeMs": session.last_frame_age_ms(),
                "workerOwner": session_status.get("workerOwner") or "agent-official-local-camera-worker",
                "workerIdle": False,
            }
        if command == "capture":
            self._require_dependencies("capture")
            session = self._ensure_session(str(request.get("daemonUrl") or ""))
            session.start_frame_pump()
            wait_seconds = float(request.get("waitSeconds") or 5.0)
            frame = session.wait_fresh_frame(wait_seconds)
            if frame is None:
                self._maybe_close_idle_session()
                raise WorkerError(
                    "media_capture_no_video_frame",
                    "Official local camera worker did not receive a fresh video frame",
                    session.status(),
                )
            png = encode_png_from_bgr(frame)
            self._maybe_close_idle_session()
            session_status = session.status()
            return {
                "ok": True,
                "mediaType": "image/png",
                "imageBase64": base64.b64encode(png).decode("ascii"),
                "width": int(frame.shape[1]),
                "height": int(frame.shape[0]),
                "capturedAtMs": int(time.time() * 1000),
                "source": session_status.get("source") or "official-local",
                "workerIdle": self._is_worker_idle(),
            }
        if command == "start_recording":
            self._require_dependencies("recording")
            session = self._ensure_session(str(request.get("daemonUrl") or ""))
            session.start_frame_pump()
            path = str(request.get("path") or "")
            if not path:
                raise WorkerError("media_recording_path_missing", "Recording path is required")
            if self._recording and self._recording.running:
                raise WorkerError(
                    "media_recording_already_running",
                    "A media recording is already running",
                    self._recording.status(),
                )
            frame = session.wait_fresh_frame(6.0)
            if frame is None:
                raise WorkerError(
                    "media_recording_no_fresh_frame",
                    "Official local camera worker did not receive a fresh video frame",
                    session.status(),
                )
            self._recording = RecordingWorker(session=session, path=path, first_frame=frame)
            try:
                self._recording.start()
            except Exception:
                self._recording = None
                self._maybe_close_idle_session()
                raise
            return {**self._recording.status(), "workerIdle": False}
        if command == "stop_recording":
            if not self._recording:
                raise WorkerError("media_recording_not_running", "No media recording is running")
            status = self._recording.stop()
            self._recording = None
            self._maybe_close_idle_session()
            return {**status, "workerIdle": self._is_worker_idle()}
        if command == "recording_status":
            if self._recording:
                return self._recording.status()
            return idle_recording_status({"workerDiagnostics": self._diagnostics_safe()})
        if command == "stream_quality":
            if self._session:
                return {**self._session.status(), "workerIdle": False}
            return idle_stream_status(
                {
                    "workerDiagnostics": self._diagnostics_safe(),
                    "workerIdle": self._is_worker_idle(),
                }
            )
        if command == "start_bluetooth_audio":
            self._require_dependencies("bluetooth")
            session = self._ensure_bluetooth_session(str(request.get("daemonUrl") or ""))
            address = normalize_mac(str(request.get("address") or ""))
            if not address:
                raise WorkerError("bluetooth_audio_address_missing", "Bluetooth device address is required")
            if self._bluetooth and self._bluetooth.running:
                if self._bluetooth.address == address:
                    return self._bluetooth.status()
                self._bluetooth.stop()
            self._bluetooth = BluetoothAudioBridgeWorker(session=session, address=address)
            try:
                self._bluetooth.start()
            except Exception:
                status = self._bluetooth.status()
                self._bluetooth.stop()
                self._bluetooth = None
                if isinstance(sys.exc_info()[1], WorkerError):
                    raise
                raise WorkerError(
                    "bluetooth_audio_start_failed",
                    str(sys.exc_info()[1]) or "Bluetooth audio bridge failed to start",
                    status,
                )
            return self._bluetooth.status()
        if command == "stop_bluetooth_audio":
            if not self._bluetooth:
                self._maybe_close_idle_bluetooth_session()
                return idle_bluetooth_status({"stopped": True, "workerIdle": self._is_worker_idle()})
            status = self._bluetooth.stop()
            self._bluetooth = None
            self._maybe_close_idle_bluetooth_session()
            return {**status, "workerIdle": self._is_worker_idle()}
        if command == "bluetooth_audio_status":
            if self._bluetooth:
                return self._bluetooth.status()
            self._maybe_close_idle_bluetooth_session()
            return idle_bluetooth_status(
                {"workerDiagnostics": self._diagnostics_safe(), "workerIdle": self._is_worker_idle()}
            )
        raise WorkerError("media_webrtc_worker_unknown_command", f"Unknown worker command: {command}")

    def diagnostics(self) -> dict[str, Any]:
        return worker_dependency_diagnostics()

    def _diagnostics_safe(self) -> dict[str, Any]:
        try:
            return self.diagnostics()
        except Exception as exc:  # noqa: BLE001
            return {
                "ok": False,
                "code": "media_webrtc_dependency_missing",
                "message": str(exc) or exc.__class__.__name__,
                "python": sys.executable,
            }

    def _require_dependencies(self, mode: str) -> None:
        diagnostics = self.diagnostics()
        if mode in {"capture", "recording"}:
            camera_missing = list(diagnostics.get("cameraMissing") or [])
            if camera_missing:
                raise WorkerError(
                    "media_local_camera_dependency_missing",
                    "Official local camera worker dependencies are missing: "
                    + ", ".join(str(item) for item in camera_missing),
                    diagnostics,
                )
        if mode == "recording" and not diagnostics.get("h264Encoder"):
            raise WorkerError(
                "media_webrtc_dependency_missing",
                "Official local camera worker has no H.264 encoder for MP4 recording",
                diagnostics,
            )
        if mode == "bluetooth":
            missing = list(diagnostics.get("missing") or [])
            if missing:
                raise WorkerError(
                    "media_webrtc_dependency_missing",
                    "Official WebRTC Bluetooth audio dependencies are missing: "
                    + ", ".join(str(item) for item in missing),
                    diagnostics,
                )
            bluetooth_missing = list(diagnostics.get("bluetoothMissing") or [])
            if bluetooth_missing:
                raise WorkerError(
                    "media_webrtc_dependency_missing",
                    "Official WebRTC Bluetooth audio bridge dependencies are missing: "
                    + ", ".join(str(item) for item in bluetooth_missing),
                    diagnostics,
                )
        elif mode not in {"capture", "recording"}:
            raise WorkerError(
                "media_worker_mode_unknown",
                f"Unknown official media worker dependency mode: {mode}",
            )

    def _ensure_session(self, daemon_url: str) -> "OfficialMediaSession":
        daemon_url = (daemon_url or "http://127.0.0.1:8000").rstrip("/")
        if self._session is not None and self._session_daemon_url == daemon_url:
            return self._session
        if self._session is not None:
            self._session.close()
        self._session = OfficialMediaSession(daemon_url, backend="local")
        self._session.open()
        self._session_daemon_url = daemon_url
        return self._session

    def _ensure_bluetooth_session(self, daemon_url: str) -> "OfficialMediaSession":
        daemon_url = (daemon_url or "http://127.0.0.1:8000").rstrip("/")
        if self._bluetooth_session is not None and self._bluetooth_session_daemon_url == daemon_url:
            return self._bluetooth_session
        if self._bluetooth_session is not None:
            self._bluetooth_session.close()
        self._bluetooth_session = OfficialMediaSession(daemon_url, backend="webrtc")
        self._bluetooth_session.open()
        self._bluetooth_session_daemon_url = daemon_url
        return self._bluetooth_session

    def _ensure_session_with_fresh_frame(
        self,
        daemon_url: str,
        wait_seconds: float,
    ) -> tuple["OfficialMediaSession", Any | None]:
        session = self._ensure_session(daemon_url)
        session.start_frame_pump()
        frame = session.wait_fresh_frame(wait_seconds)
        if frame is not None:
            return session, frame

        # The daemon IPC reader can briefly attach before the daemon has
        # started pushing frames. Re-open once before surfacing a no-frame
        # error to the UI.
        session.close()
        self._session = None
        self._session_daemon_url = None
        time.sleep(0.35)
        session = self._ensure_session(daemon_url)
        session.start_frame_pump()
        return session, session.wait_fresh_frame(wait_seconds)

    def _has_active_owner(self) -> bool:
        return bool(
            self._camera_runtime_active
            or (self._recording and self._recording.running)
        )

    def _has_active_bluetooth_owner(self) -> bool:
        return bool(self._bluetooth and self._bluetooth.running)

    def _maybe_close_idle_session(self) -> bool:
        if self._session is not None and not self._has_active_owner():
            self._session.close()
            self._session = None
            self._session_daemon_url = None
        return self._session is None and not self._has_active_owner()

    def _maybe_close_idle_bluetooth_session(self) -> bool:
        if self._bluetooth_session is not None and not self._has_active_bluetooth_owner():
            self._bluetooth_session.close()
            self._bluetooth_session = None
            self._bluetooth_session_daemon_url = None
        return self._bluetooth_session is None and not self._has_active_bluetooth_owner()

    def _is_worker_idle(self) -> bool:
        return (
            self._session is None
            and not self._has_active_owner()
            and self._bluetooth_session is None
            and not self._has_active_bluetooth_owner()
        )


class OfficialMediaSession:
    FRESH_FRAME_MAX_AGE_SECONDS = 2.0
    FRAME_PUMP_INTERVAL_SECONDS = 1.0 / 8.0

    def __init__(self, daemon_url: str, *, backend: str = "local") -> None:
        self.daemon_url = daemon_url.rstrip("/")
        self.backend = backend
        self.signalling_host = urlparse(self.daemon_url).hostname or "127.0.0.1"
        self.media: Any | None = None
        self.camera: Any | None = None
        self.last_frame: Any | None = None
        self.last_frame_at = 0.0
        self.frame_count = 0
        self.audio_sample_count = 0
        self.last_error: str | None = None
        self._state_lock = threading.Lock()
        self._frame_stop = threading.Event()
        self._frame_thread: threading.Thread | None = None

    def open(self) -> None:
        _ensure_official_sdk_importable()
        camera_specs = official_camera_specs(self.daemon_url)
        if self.backend == "webrtc":
            from reachy_mini.media.media_manager import MediaBackend, MediaManager

            self.media = MediaManager(
                backend=MediaBackend.WEBRTC,
                signalling_host=self.signalling_host,
                daemon_url=self.daemon_url,
                camera_specs=camera_specs,
            )
            return

        from reachy_mini.media.camera_gstreamer import GStreamerCamera

        self.camera = GStreamerCamera(log_level="INFO", camera_specs=camera_specs)
        self.camera.open()

    def start_frame_pump(self) -> None:
        if self._frame_thread is not None and self._frame_thread.is_alive():
            return
        self._frame_stop.clear()
        self._frame_thread = threading.Thread(target=self._frame_loop, name="agent-webrtc-frame-pump", daemon=True)
        self._frame_thread.start()

    def _frame_loop(self) -> None:
        while not self._frame_stop.is_set():
            self.read_frame()
            self._frame_stop.wait(self.FRAME_PUMP_INTERVAL_SECONDS)

    def wait_fresh_frame(
        self,
        timeout_seconds: float,
        *,
        poll_media: bool = False,
        prefer_new: bool = False,
    ) -> Any | None:
        deadline = time.time() + max(0.1, timeout_seconds)
        while time.time() < deadline:
            if poll_media and (prefer_new or self.fresh_frame() is None):
                frame = self.read_frame()
                if frame is not None:
                    return frame
            frame = self.fresh_frame()
            if frame is not None:
                return frame
            time.sleep(0.05)
        return None

    def fresh_frame(self) -> Any | None:
        with self._state_lock:
            if self.last_frame is None:
                return None
            if time.time() - self.last_frame_at > self.FRESH_FRAME_MAX_AGE_SECONDS:
                return None
            return self.last_frame

    def read_frame(self) -> Any | None:
        with self._state_lock:
            media = self.media
            camera = self.camera
        if media is None and camera is None:
            return None
        try:
            frame = camera.read() if camera is not None else media.get_frame()
        except Exception as exc:  # noqa: BLE001
            with self._state_lock:
                self.last_error = str(exc) or exc.__class__.__name__
            return None
        if frame is not None:
            captured_at = time.time()
            with self._state_lock:
                self.last_frame = frame
                self.last_frame_at = captured_at
                self.frame_count += 1
                frame_count = self.frame_count
            self._write_preview_frame(frame, frame_count, captured_at)
        return frame

    def _write_preview_frame(self, frame: Any, frame_count: int, captured_at: float) -> None:
        try:
            encoded_frame = resize_bgr_to_fit(frame, PREVIEW_MAX_WIDTH, PREVIEW_MAX_HEIGHT)
            encoded = encode_jpeg_from_bgr(encoded_frame, PREVIEW_JPEG_QUALITY)
            PREVIEW_FRAME_PATH.parent.mkdir(parents=True, exist_ok=True)
            frame_tmp = PREVIEW_FRAME_PATH.with_suffix(PREVIEW_FRAME_PATH.suffix + ".tmp")
            meta_tmp = PREVIEW_META_PATH.with_suffix(PREVIEW_META_PATH.suffix + ".tmp")
            frame_tmp.write_bytes(encoded)
            frame_tmp.replace(PREVIEW_FRAME_PATH)
            meta = {
                "ok": True,
                "mediaType": "image/jpeg",
                "width": int(encoded_frame.shape[1]),
                "height": int(encoded_frame.shape[0]),
                "sourceWidth": int(frame.shape[1]),
                "sourceHeight": int(frame.shape[0]),
                "capturedAt": captured_at,
                "capturedAtMs": int(captured_at * 1000),
                "source": "official-local",
                "frameFresh": True,
                "frameCount": frame_count,
                "workerOwner": "agent-official-local-camera-worker",
                "workerIdle": False,
            }
            meta_tmp.write_text(json.dumps(meta, separators=(",", ":")), encoding="utf-8")
            meta_tmp.replace(PREVIEW_META_PATH)
        except Exception as exc:  # noqa: BLE001
            with self._state_lock:
                self.last_error = str(exc) or exc.__class__.__name__

    def push_audio_sample(self, samples: Any) -> None:
        with self._state_lock:
            media = self.media
        if media is None:
            raise WorkerError("media_webrtc_session_closed", "Official WebRTC media session is not open")
        if not self.audio_send_chain_ready():
            raise WorkerError(
                "bluetooth_audio_webrtc_send_chain_not_ready",
                "Official WebRTC audio send chain is not ready",
                self.status(),
            )
        media.start_playing()
        media.push_audio_sample(samples)
        with self._state_lock:
            self.audio_sample_count += 1

    def audio_send_chain_ready(self) -> bool:
        with self._state_lock:
            media = self.media
        audio = getattr(media, "audio", None) if media is not None else None
        return bool(audio is not None and getattr(audio, "_appsrc", None) is not None)

    def wait_audio_send_chain_ready(self, timeout_seconds: float) -> bool:
        deadline = time.time() + max(0.1, timeout_seconds)
        while time.time() < deadline:
            if self.audio_send_chain_ready():
                return True
            time.sleep(0.05)
        return self.audio_send_chain_ready()

    def close(self) -> None:
        self._frame_stop.set()
        frame_thread = self._frame_thread
        if frame_thread is not None and frame_thread.is_alive():
            frame_thread.join(timeout=2.0)
        self._frame_thread = None
        with self._state_lock:
            media = self.media
            self.media = None
            camera = self.camera
            self.camera = None
        if media is not None:
            media.close()
        if camera is not None:
            camera.close()

    def last_frame_age_ms(self) -> int | None:
        with self._state_lock:
            last_frame_at = self.last_frame_at
        return int((time.time() - last_frame_at) * 1000) if last_frame_at else None

    def status(self) -> dict[str, Any]:
        with self._state_lock:
            media = self.media
            camera = self.camera
            last_frame = self.last_frame
            frame_count = self.frame_count
            audio_sample_count = self.audio_sample_count
            last_error = self.last_error
            last_frame_at = self.last_frame_at
        age_ms = int((time.time() - last_frame_at) * 1000) if last_frame_at else None
        frame_fresh = age_ms is not None and age_ms <= int(self.FRESH_FRAME_MAX_AGE_SECONDS * 1000)
        width = int(last_frame.shape[1]) if last_frame is not None else None
        height = int(last_frame.shape[0]) if last_frame is not None else None
        stale_reason = None
        if media is None and camera is None:
            stale_reason = "media_session_closed"
        elif last_frame is None:
            stale_reason = "no_frame_received"
        elif not frame_fresh:
            stale_reason = "last_frame_stale"
        return {
            "ok": True,
            "available": media is not None or camera is not None,
            "metricsComplete": frame_fresh,
            "source": "official-webrtc" if self.backend == "webrtc" else "official-local",
            "daemonUrl": self.daemon_url,
            "signallingHost": self.signalling_host,
            "backend": self.backend,
            "width": width,
            "height": height,
            "fps": int(round(1.0 / self.FRAME_PUMP_INTERVAL_SECONDS)) if frame_fresh else None,
            "frames": frame_count,
            "frameCount": frame_count,
            "frameFresh": frame_fresh,
            "lastFrameAgeMs": age_ms,
            "audioSendChainReady": self.audio_send_chain_ready(),
            "audioSamples": audio_sample_count,
            "workerOwner": "agent-official-webrtc-worker"
            if self.backend == "webrtc"
            else "agent-official-local-camera-worker",
            "staleReason": stale_reason,
            "lastError": last_error,
            "detail": "fresh frame available" if frame_fresh else (stale_reason or "waiting for first frame"),
        }


class RecordingWorker:
    def __init__(self, *, session: OfficialMediaSession, path: str, first_frame: Any, fps: int = 30) -> None:
        self.session = session
        self.path = path
        self.fps = fps
        self.width = int(first_frame.shape[1])
        self.height = int(first_frame.shape[0])
        self.video_frames = 0
        self.audio_samples = 0
        self.started_at = time.time()
        self.finished_at: float | None = None
        self.last_error: str | None = None
        self.last_error_code: str | None = None
        self._stop = threading.Event()
        self._ready = threading.Event()
        self._thread = threading.Thread(target=self._run, args=(first_frame,), daemon=True)
        self._writer: GstMp4VideoWriter | None = None

    @property
    def running(self) -> bool:
        return self._thread.is_alive() and not self._stop.is_set()

    def start(self) -> None:
        self._thread.start()
        if not self._ready.wait(timeout=6.0):
            raise WorkerError("media_recording_start_timeout", "Timed out while starting the MP4 recorder")
        if self.last_error is not None:
            raise WorkerError(
                self.last_error_code or "media_recording_start_failed",
                self.last_error,
                self.status(),
            )

    def stop(self) -> dict[str, Any]:
        self._stop.set()
        self._thread.join(timeout=8.0)
        if self._thread.is_alive():
            self.last_error = "recording thread did not stop before timeout"
        if self._writer is not None:
            self._writer.close()
            self._writer = None
        self.finished_at = time.time()
        return self.status()

    def status(self) -> dict[str, Any]:
        size = Path(self.path).stat().st_size if Path(self.path).exists() else 0
        duration_ms = int(((self.finished_at or time.time()) - self.started_at) * 1000)
        session_status = self.session.status()
        return {
            "ok": self.last_error is None,
            "supported": True,
            "state": "running" if self.running else ("failed" if self.last_error else "idle"),
            "running": self.running,
            "path": self.path,
            "durationMs": max(0, duration_ms),
            "sizeBytes": int(size),
            "videoFrames": self.video_frames,
            "audioSamples": self.audio_samples,
            "hasAudio": False,
            "audioReady": False,
            "audioRequired": False,
            "videoCodec": "h264",
            "audioCodec": "none",
            "mediaType": "video/mp4",
            "width": self.width,
            "height": self.height,
            "fps": self.fps,
            "frameFresh": bool(session_status.get("frameFresh")),
            "lastFrameAgeMs": session_status.get("lastFrameAgeMs"),
            "workerOwner": session_status.get("workerOwner"),
            "staleReason": session_status.get("staleReason"),
            "lastError": self.last_error,
            "detail": self.last_error or ("recording" if self.running else "idle"),
        }

    def _run(self, first_frame: Any) -> None:
        try:
            self._writer = GstMp4VideoWriter(self.path, self.width, self.height, self.fps)
            self._ready.set()
            next_at = time.time()
            frame = first_frame
            while not self._stop.is_set():
                if frame is None:
                    frame = self.session.read_frame()
                if frame is not None:
                    self._writer.push(frame, self.video_frames)
                    self.video_frames += 1
                next_at += 1.0 / self.fps
                sleep_for = next_at - time.time()
                if sleep_for > 0:
                    time.sleep(min(sleep_for, 0.05))
                frame = self.session.read_frame()
        except Exception as exc:  # noqa: BLE001
            self.last_error_code = exc.code if isinstance(exc, WorkerError) else "media_recording_failed"
            self.last_error = str(exc) or exc.__class__.__name__
            self._ready.set()
            traceback.print_exc(file=sys.stderr)
        finally:
            if self._writer is not None:
                self._writer.close()
                self._writer = None


class GstMp4VideoWriter:
    def __init__(self, path: str, width: int, height: int, fps: int) -> None:
        _ensure_gst_importable()
        from gi.repository import Gst

        encoder = _video_encoder(Gst)
        if encoder is None:
            raise WorkerError(
                "media_recording_video_encoder_missing",
                "No supported GStreamer H.264 encoder is available for MP4 recording",
            )
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        location = path.replace("\\", "\\\\").replace('"', '\\"')
        pipeline_description = (
            f'appsrc name=src is-live=true format=time do-timestamp=false '
            f'caps=video/x-raw,format=BGR,width={width},height={height},framerate={fps}/1 '
            f'! queue max-size-buffers=8 leaky=downstream ! videoconvert ! {encoder} '
            f'! h264parse ! mp4mux faststart=true ! filesink location="{location}"'
        )
        self.Gst = Gst
        self.pipeline = Gst.parse_launch(pipeline_description)
        self.appsrc = self.pipeline.get_by_name("src")
        self.frame_duration = Gst.SECOND // fps
        self.pipeline.set_state(Gst.State.PLAYING)

    def push(self, frame: Any, index: int) -> None:
        buf = self.Gst.Buffer.new_wrapped(frame.tobytes())
        pts = index * self.frame_duration
        buf.pts = pts
        buf.dts = pts
        buf.duration = self.frame_duration
        result = self.appsrc.emit("push-buffer", buf)
        if result != self.Gst.FlowReturn.OK:
            raise WorkerError("media_recording_write_failed", f"GStreamer rejected video buffer: {result}")

    def close(self) -> None:
        try:
            self.appsrc.emit("end-of-stream")
            bus = self.pipeline.get_bus()
            bus.timed_pop_filtered(
                3 * self.Gst.SECOND,
                self.Gst.MessageType.EOS | self.Gst.MessageType.ERROR,
            )
        finally:
            self.pipeline.set_state(self.Gst.State.NULL)


class BluetoothAudioBridgeWorker:
    FIRST_BUFFER_TIMEOUT_SECONDS = 5.0
    STALE_BUFFER_SECONDS = 2.0
    AUDIO_SEND_CHAIN_TIMEOUT_SECONDS = 6.0

    def __init__(self, *, session: OfficialMediaSession, address: str) -> None:
        self.session = session
        self.address = address
        self.buffers = 0
        self.bytes = 0
        self.push_count = 0
        self.started_at = time.time()
        self.first_buffer_at: float | None = None
        self.last_buffer_at: float | None = None
        self.first_push_at: float | None = None
        self.last_push_at: float | None = None
        self.last_error: str | None = None
        self.last_error_code: str | None = None
        self._stop = threading.Event()
        self._first_push = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    @property
    def running(self) -> bool:
        return self._thread.is_alive() and not self._stop.is_set()

    def start(self) -> None:
        self._thread.start()
        deadline = time.time() + self.FIRST_BUFFER_TIMEOUT_SECONDS
        while time.time() < deadline and self.last_error is None:
            if self._first_push.is_set():
                return
            time.sleep(0.02)
        if self.last_error is not None:
            self._stop.set()
            raise WorkerError(
                self.last_error_code or "bluetooth_audio_start_failed",
                self.last_error,
                self.status(),
            )
        if self.last_error is None and not self._first_push.is_set():
            self.last_error = "Bluetooth A2DP PCM produced no audio buffer before timeout"
            self.last_error_code = "bluetooth_audio_no_first_buffer"
            self._stop.set()
            raise WorkerError(
                self.last_error_code,
                self.last_error,
                self.status(),
            )

    def stop(self) -> dict[str, Any]:
        self._stop.set()
        self._thread.join(timeout=5.0)
        return self.status({"stopped": True})

    def status(self, extra: dict[str, Any] | None = None) -> dict[str, Any]:
        now = time.time()
        last_age_ms = int((now - self.last_buffer_at) * 1000) if self.last_buffer_at else None
        last_push_age_ms = int((now - self.last_push_at) * 1000) if self.last_push_at else None
        first_buffer_at_ms = int(self.first_buffer_at * 1000) if self.first_buffer_at else None
        first_push_at_ms = int(self.first_push_at * 1000) if self.first_push_at else None
        audio_send_ready = self.session.audio_send_chain_ready()
        machine_input_ready = bool(
            self.buffers > 0
            and last_age_ms is not None
            and last_age_ms <= int(self.STALE_BUFFER_SECONDS * 1000)
            and self.last_error is None
        )
        machine_path_ready = bool(
            self.running
            and audio_send_ready
            and self.push_count > 0
            and last_push_age_ms is not None
            and last_push_age_ms <= int(self.STALE_BUFFER_SECONDS * 1000)
            and self.last_error is None
        )
        stale_reason = None
        if self.last_error:
            stale_reason = "bridge_error"
        elif not self.running:
            stale_reason = "bridge_not_running"
        elif not audio_send_ready:
            stale_reason = "webrtc_audio_send_chain_not_ready"
        elif not machine_input_ready:
            stale_reason = "bluealsa_pcm_inactive"
        elif self.push_count <= 0:
            stale_reason = "no_audio_pushed"
        elif last_push_age_ms is None:
            stale_reason = "no_push_recorded"
        elif last_push_age_ms > int(self.STALE_BUFFER_SECONDS * 1000):
            stale_reason = "last_push_stale"
        return {
            "ok": self.last_error is None,
            "kind": "webrtc-audio-bridge",
            "running": self.running,
            "address": self.address,
            "bluealsaPcm": bluealsa_pcm_name(self.address),
            "webRtcConnected": self.session.media is not None,
            "audioSendChainReady": audio_send_ready,
            "machineInputReady": machine_input_ready,
            "candidateAddress": self.address,
            "buffers": self.buffers,
            "bytes": self.bytes,
            "pushCount": self.push_count,
            "firstBufferAtMs": first_buffer_at_ms,
            "lastBufferAgeMs": last_age_ms,
            "firstPushAtMs": first_push_at_ms,
            "lastPushAgeMs": last_push_age_ms,
            "machinePathReady": machine_path_ready,
            "humanAudibleConfirmed": False,
            "audiblePathReady": machine_path_ready,
            "staleReason": stale_reason,
            "lastError": self.last_error,
            "detail": self.last_error or ("bridging" if machine_path_ready else (stale_reason or "idle")),
            "timestamp": int(time.time() * 1000),
            **(extra or {}),
        }

    def _run(self) -> None:
        pipeline = None
        Gst = None
        try:
            if not self.session.wait_audio_send_chain_ready(self.AUDIO_SEND_CHAIN_TIMEOUT_SECONDS):
                raise WorkerError(
                    "bluetooth_audio_webrtc_send_chain_not_ready",
                    "Official WebRTC audio send chain did not become ready",
                    self.session.status(),
                )
            _ensure_gst_importable()
            import numpy as np
            from gi.repository import Gst

            pipeline = _bluealsa_pipeline(Gst, self.address)
            appsink = pipeline.get_by_name("sink")
            pipeline.set_state(Gst.State.PLAYING)
            while not self._stop.is_set():
                sample = appsink.emit("try-pull-sample", 200_000_000)
                if sample is None:
                    continue
                buffer = sample.get_buffer()
                data = buffer.extract_dup(0, buffer.get_size())
                now = time.time()
                self.bytes += len(data)
                self.buffers += 1
                self.first_buffer_at = self.first_buffer_at or now
                self.last_buffer_at = now
                audio = np.frombuffer(data, dtype=np.float32).reshape(-1, 2)
                self.session.push_audio_sample(audio)
                self.first_push_at = self.first_push_at or time.time()
                self.last_push_at = time.time()
                self.push_count += 1
                self._first_push.set()
        except Exception as exc:  # noqa: BLE001
            self.last_error_code = exc.code if isinstance(exc, WorkerError) else "bluetooth_audio_bridge_failed"
            self.last_error = str(exc) or exc.__class__.__name__
            traceback.print_exc(file=sys.stderr)
        finally:
            if pipeline is not None:
                pipeline.set_state(Gst.State.NULL if Gst is not None else _gst_null_state())


def _bluealsa_pipeline(Gst: Any, address: str) -> Any:
    pipeline = Gst.Pipeline.new("bluetooth-webrtc-audio-bridge")
    alsasrc = Gst.ElementFactory.make("alsasrc", "source")
    queue = Gst.ElementFactory.make("queue", "queue")
    convert = Gst.ElementFactory.make("audioconvert", "convert")
    resample = Gst.ElementFactory.make("audioresample", "resample")
    capsfilter = Gst.ElementFactory.make("capsfilter", "caps")
    appsink = Gst.ElementFactory.make("appsink", "sink")
    elements = [alsasrc, queue, convert, resample, capsfilter, appsink]
    missing = [name for name, elem in zip(["alsasrc", "queue", "audioconvert", "audioresample", "capsfilter", "appsink"], elements) if elem is None]
    if missing:
        raise WorkerError("bluetooth_audio_gstreamer_element_missing", f"Missing GStreamer elements: {', '.join(missing)}")
    alsasrc.set_property("device", bluealsa_pcm_name(address))
    capsfilter.set_property(
        "caps",
        Gst.Caps.from_string("audio/x-raw,format=F32LE,rate=16000,channels=2,layout=interleaved"),
    )
    appsink.set_property("drop", True)
    appsink.set_property("max-buffers", 20)
    for element in elements:
        pipeline.add(element)
    for left, right in zip(elements, elements[1:]):
        if not left.link(right):
            raise WorkerError("bluetooth_audio_pipeline_link_failed", f"Failed to link {left.get_name()} to {right.get_name()}")
    return pipeline


def _gst_null_state() -> Any:
    from gi.repository import Gst

    return Gst.State.NULL


def _video_encoder(Gst: Any) -> str | None:
    if Gst.ElementFactory.find("x264enc") is not None:
        return "x264enc tune=zerolatency speed-preset=veryfast key-int-max=30 bitrate=2500"
    if Gst.ElementFactory.find("openh264enc") is not None:
        return "openh264enc bitrate=2500000"
    return None


def worker_dependency_diagnostics() -> dict[str, Any]:
    _ensure_official_sdk_importable()
    _ensure_gst_importable()
    from gi.repository import Gst

    camera_required = ("unixfdsrc", "queue", "videoconvert", "appsink")
    required = ("webrtcsrc", "webrtcsink", "webrtcbin")
    bluetooth_required = ("alsasrc", "queue", "audioconvert", "audioresample", "capsfilter", "appsink")
    elements = {
        name: Gst.ElementFactory.find(name) is not None
        for name in (*camera_required, *required, *bluetooth_required, "x264enc", "openh264enc")
    }
    camera_missing = [name for name in camera_required if not elements.get(name)]
    missing = [name for name in required if not elements.get(name)]
    bluetooth_missing = [name for name in bluetooth_required if not elements.get(name)]
    encoder = _video_encoder(Gst)
    camera_ready = not camera_missing
    web_rtc_ready = not missing
    recording_ready = camera_ready and encoder is not None
    bluetooth_ready = web_rtc_ready and not bluetooth_missing
    return {
        "ok": recording_ready,
        "python": sys.executable,
        "gstPluginPath": os.getenv("GST_PLUGIN_PATH", ""),
        "ldLibraryPath": os.getenv("LD_LIBRARY_PATH", ""),
        "elements": elements,
        "cameraMissing": camera_missing,
        "missing": missing,
        "bluetoothMissing": bluetooth_missing,
        "h264Encoder": encoder,
        "cameraReady": camera_ready,
        "webRtcReady": web_rtc_ready,
        "recordingReady": recording_ready,
        "bluetoothReady": bluetooth_ready,
        "detail": "ready" if recording_ready else "missing local camera worker dependencies",
    }


def encode_png_from_bgr(frame: Any) -> bytes:
    height = int(frame.shape[0])
    width = int(frame.shape[1])
    rgb = frame[:, :, ::-1]
    raw = b"".join(b"\x00" + rgb[row].tobytes() for row in range(height))
    return (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + _png_chunk(b"IDAT", zlib.compress(raw, 3))
        + _png_chunk(b"IEND", b"")
    )


def resize_bgr_to_fit(frame: Any, max_width: int = 0, max_height: int = 0) -> Any:
    if max_width <= 0 and max_height <= 0:
        return frame
    height = int(frame.shape[0])
    width = int(frame.shape[1])
    scale = 1.0
    if max_width > 0:
        scale = min(scale, max_width / max(width, 1))
    if max_height > 0:
        scale = min(scale, max_height / max(height, 1))
    if scale >= 0.999:
        return frame
    target_width = max(1, int(round(width * scale)))
    target_height = max(1, int(round(height * scale)))
    try:
        import cv2
    except Exception as exc:  # noqa: BLE001
        raise WorkerError(
            "media_frame_resize_unavailable",
            "Preview frame resizing requires OpenCV in the official media worker environment",
        ) from exc
    return cv2.resize(frame, (target_width, target_height), interpolation=cv2.INTER_AREA)


def official_camera_specs(daemon_url: str) -> Any | None:
    try:
        with urllib.request.urlopen(f"{daemon_url.rstrip('/')}/api/camera/specs", timeout=3.0) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except Exception:  # noqa: BLE001
        return None
    if not isinstance(payload, dict):
        return None
    name = str(payload.get("name") or payload.get("camera_specs_name") or "").strip()
    if not name:
        return None
    try:
        from reachy_mini.media.camera_constants import get_camera_specs_by_name

        return get_camera_specs_by_name(name)
    except Exception:  # noqa: BLE001
        return None


def encode_jpeg_from_bgr(frame: Any, quality: int = 82) -> bytes:
    try:
        import cv2
    except Exception as exc:  # noqa: BLE001
        raise WorkerError(
            "media_frame_jpeg_unavailable",
            "JPEG frame encoding requires OpenCV in the official media worker environment",
        ) from exc
    ok, encoded = cv2.imencode(".jpg", frame, [int(cv2.IMWRITE_JPEG_QUALITY), max(1, min(100, quality))])
    if not ok:
        raise WorkerError("media_frame_jpeg_failed", "OpenCV failed to encode the latest camera frame as JPEG")
    return encoded.tobytes()


def read_cached_preview_frame(
    *,
    max_width: int,
    max_height: int,
    max_age_seconds: float = PREVIEW_MAX_AGE_SECONDS,
) -> tuple[bytes, dict[str, Any]] | None:
    if max_width > PREVIEW_MAX_WIDTH or max_height > PREVIEW_MAX_HEIGHT:
        return None
    try:
        meta = json.loads(PREVIEW_META_PATH.read_text(encoding="utf-8"))
        captured_at = float(meta.get("capturedAt") or 0)
        age_ms = int((time.time() - captured_at) * 1000)
        if captured_at <= 0 or age_ms > int(max_age_seconds * 1000):
            return None
        data = PREVIEW_FRAME_PATH.read_bytes()
    except (OSError, ValueError, json.JSONDecodeError):
        return None
    frame_meta = dict(meta)
    frame_meta["lastFrameAgeMs"] = age_ms
    return data, frame_meta


def _png_chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def idle_stream_status(extra: dict[str, Any] | None = None) -> dict[str, Any]:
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
        "detail": "official local camera session is idle",
        **(extra or {}),
    }


def idle_recording_status(extra: dict[str, Any] | None = None) -> dict[str, Any]:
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


def idle_bluetooth_status(extra: dict[str, Any] | None = None) -> dict[str, Any]:
    return {
        "ok": True,
        "kind": "webrtc-audio-bridge",
        "running": False,
        "address": None,
        "candidateAddress": None,
        "bluealsaPcm": None,
        "webRtcConnected": False,
        "audioSendChainReady": False,
        "machineInputReady": False,
        "buffers": 0,
        "bytes": 0,
        "pushCount": 0,
        "firstBufferAtMs": None,
        "lastBufferAgeMs": None,
        "firstPushAtMs": None,
        "lastPushAgeMs": None,
        "machinePathReady": False,
        "humanAudibleConfirmed": False,
        "audiblePathReady": False,
        "lastError": None,
        "detail": "idle",
        "timestamp": int(time.time() * 1000),
        **(extra or {}),
    }


def normalize_mac(value: str) -> str:
    text = value.strip().upper().replace("-", ":")
    return text if re.fullmatch(r"[0-9A-F]{2}(?::[0-9A-F]{2}){5}", text) else ""


def bluealsa_pcm_name(address: str) -> str:
    return f"bluealsa:DEV={address},PROFILE=a2dp"


def _ensure_official_sdk_importable() -> None:
    configured = os.getenv("REACHY_MINI_SDK_PATH")
    candidates = [
        *(configured.split(os.pathsep) if configured else []),
        "/venvs/src/reachy_mini/src",
        "/opt/reachy_mini/src",
    ]
    for candidate in candidates:
        if candidate and Path(candidate).exists() and candidate not in sys.path:
            sys.path.insert(0, candidate)
    try:
        import reachy_mini  # noqa: F401
    except Exception as exc:  # noqa: BLE001
        raise WorkerError(
            "media_webrtc_dependency_missing",
            "The official reachy_mini SDK is not importable in the media worker Python environment",
            {"python": sys.executable, "error": str(exc)},
        ) from exc


def _ensure_gst_importable() -> None:
    try:
        import gi

        gi.require_version("Gst", "1.0")
        from gi.repository import Gst

        Gst.init(None)
    except Exception as exc:  # noqa: BLE001
        raise WorkerError(
            "media_webrtc_dependency_missing",
            "GStreamer/PyGObject is not available in the media worker Python environment",
            {"python": sys.executable, "error": str(exc)},
        ) from exc


def _write_response(response: dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(response, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def _request_id(raw_line: str) -> Any:
    try:
        payload = json.loads(raw_line)
        return payload.get("id")
    except Exception:  # noqa: BLE001
        return None


if __name__ == "__main__":
    main()
