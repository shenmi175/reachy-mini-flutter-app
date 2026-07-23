"""Host GStreamer bridge from Reachy daemon WebRTC into native LiveKit RTC.

This helper is the host-side media bridge for the Edge Gateway logical role:

    Reachy daemon WebRTC/H.264 -> I420 appsink -> LiveKit Python RTC

The latest-frame JPEG branch is only for the Edge screenshot API; it is not a
realtime video transport.
"""

from __future__ import annotations

import argparse
import asyncio
import concurrent.futures
from collections import deque
import hashlib
import json
import math
import os
import signal
import sys
import threading
import time
from datetime import UTC, datetime
from ipaddress import IPv4Address, ip_address
from pathlib import Path
from urllib.parse import urlparse

from websockets.sync.client import connect as websocket_connect


def _normalize_windows_gstreamer_environment() -> None:
    if os.name != "nt":
        return

    # This bridge only talks to the robot/LAN and host-local LiveKit services.
    # Keep its local control plane direct without changing the parent Edge
    # service or remote-client networking.
    for name in (
        "HTTP_PROXY",
        "HTTPS_PROXY",
        "ALL_PROXY",
        "http_proxy",
        "https_proxy",
        "all_proxy",
    ):
        os.environ.pop(name, None)
    local_no_proxy = "localhost,127.0.0.1,::1"
    os.environ["NO_PROXY"] = local_no_proxy
    os.environ["no_proxy"] = local_no_proxy

    # The GStreamer Python wheels append their environment from a .pth file.
    # When an Anaconda Edge process starts this Anaconda bridge, singular paths
    # such as GST_PLUGIN_SCANNER_1_0 become "path;path" and stop codec discovery.
    singular_paths = ("GST_PLUGIN_SCANNER_1_0", "GST_REGISTRY_1_0")
    list_paths = (
        "GIO_EXTRA_MODULES",
        "GI_TYPELIB_PATH",
        "GST_PLUGIN_PATH_1_0",
        "GST_PLUGIN_SYSTEM_PATH_1_0",
        "GST_PYTHONPATH_1_0",
        "PYGI_DLL_DIRS",
        "XDG_CONFIG_DIRS",
        "XDG_DATA_DIRS",
    )
    for name in singular_paths:
        parts = _unique_path_parts(os.environ.get(name, ""))
        if parts:
            os.environ[name] = parts[0]
    for name in list_paths:
        parts = _unique_path_parts(os.environ.get(name, ""))
        if parts:
            os.environ[name] = os.pathsep.join(parts)

    # Keep codec selection deterministic on Windows hosts where the NVIDIA
    # encoder can outrank x264 but cannot initialize in a supervised process.
    os.environ.setdefault("GST_PLUGIN_FEATURE_RANK", "x264enc:MAX,nvh264enc:NONE")


def _unique_path_parts(value: str) -> list[str]:
    result: list[str] = []
    seen: set[str] = set()
    for part in value.split(os.pathsep):
        part = part.strip()
        key = os.path.normcase(os.path.normpath(part))
        if not part or key in seen:
            continue
        seen.add(key)
        result.append(part)
    return result


_normalize_windows_gstreamer_environment()

# Load LiveKit's native Windows extension before PyGObject/GStreamer starts.
# Loading this extension lazily after the GStreamer runtime owns its worker
# threads can deadlock inside the Windows DLL loader.  This preload creates no
# participant or media source. Those are created only by the bridge lifecycle.
try:
    from livekit import rtc as _PRELOADED_LIVEKIT_RTC
except Exception as _livekit_preload_error:  # pragma: no cover - deployment
    _PRELOADED_LIVEKIT_RTC = None
    _PRELOADED_LIVEKIT_RTC_ERROR = str(_livekit_preload_error)
else:
    _PRELOADED_LIVEKIT_RTC_ERROR = ""

try:
    import gi
except ImportError as exc:  # pragma: no cover - environment preflight
    raise SystemExit(
        "PyGObject/GStreamer is not available. Run this with the GStreamer "
        "Python environment, for example Anaconda on Windows."
    ) from exc

gi.require_version("Gst", "1.0")
gi.require_version("GstApp", "1.0")
gi.require_version("GstVideo", "1.0")
from gi.repository import GLib, Gst, GstApp, GstVideo  # noqa: E402


ALLOWED_SOURCES = {"daemon"}
DAEMON_PRODUCER_NAME = "reachymini"
DAEMON_PRODUCER_STABLE_SECONDS = 0.75
DAEMON_PRODUCER_STABLE_OBSERVATIONS = 3
ALLOWED_DAEMON_ICE_POLICIES = {"all", "route_pinned"}
VOICE_GATEWAY_IDENTITY = "edge-voice-gateway"
ROBOT_VIDEO_TRACK_NAME = "reachy_robot_video"
ROBOT_AUDIO_TRACK_NAME = "reachy_robot_audio"
ROBOT_AUDIO_SAMPLE_RATE = 48_000
ROBOT_AUDIO_CHANNELS = 2
ROBOT_AUDIO_FRAME_SIZE_MS = 10
ROBOT_AUDIO_SAMPLES_PER_CHANNEL = 480
ROBOT_AUDIO_FRAME_BYTES = (
    ROBOT_AUDIO_SAMPLES_PER_CHANNEL * ROBOT_AUDIO_CHANNELS * 2
)


def _native_video_publish_options(
    rtc: object,
    *,
    fps: float,
    max_bitrate: int,
) -> object:
    """Build protobuf publish options without assigning a message field.

    LiveKit 1.1.x exposes ``TrackPublishOptions`` and ``VideoEncoding`` as
    protobuf messages.  Protobuf scalar fields allow assignment, but nested
    message fields such as ``video_encoding`` must be initialized by the
    constructor (or copied with ``CopyFrom``).  Keeping this in one helper
    makes the deployed SDK contract executable in tests.
    """

    return rtc.TrackPublishOptions(
        source=rtc.TrackSource.SOURCE_CAMERA,
        video_codec=rtc.VideoCodec.H264,
        video_encoding=rtc.VideoEncoding(
            max_framerate=fps,
            max_bitrate=max_bitrate,
        ),
    )


class OperatorFeedbackGuard:
    """Break a co-located computer-mic -> Reachy-speaker feedback loop.

    The Windows microphone remains open during live PTT, so it can pick up the
    Reachy speaker and send a delayed copy back to the robot.  XMOS AEC cannot
    remove that copy because it occurs before audio reaches the robot.  This
    guard compares the current operator microphone window with audio already
    sent to Reachy and subtracts only the matched delayed speaker component.
    Muting the complete frame breaks the loop but also makes sustained speech
    audibly intermittent, because near-end speech and echo commonly overlap.
    Projection cancellation preserves the unmatched near-end speech.
    """

    def __init__(
        self,
        *,
        sample_rate: int = 16_000,
        frame_samples: int = 160,
        min_delay_ms: int = 80,
        max_delay_ms: int = 1_000,
        analysis_ms: int = 100,
        correlation_threshold: float = 0.35,
    ) -> None:
        self.sample_rate = sample_rate
        self.frame_samples = frame_samples
        self.min_delay_frames = max(1, min_delay_ms // 10)
        self.max_delay_frames = max(self.min_delay_frames, max_delay_ms // 10)
        self.analysis_frames = max(4, analysis_ms // 10)
        self.correlation_threshold = correlation_threshold
        self._raw_frames: deque[object] = deque(maxlen=self.analysis_frames)
        self._sent_frames: deque[object] = deque(
            maxlen=self.max_delay_frames + self.analysis_frames + 4
        )
        self._frame_index = 0
        self._consecutive_hits = 0
        self._consecutive_misses = 0
        self.active = False
        self.suppressed_frames = 0
        self.candidate_frames = 0
        self.max_correlation = 0.0
        self.estimated_delay_ms = 0.0
        self._echo_gain = 0.0
        self.current_removed_rms_ratio = 0.0
        self.max_removed_rms_ratio = 0.0

    def reset(self) -> None:
        self.__init__(
            sample_rate=self.sample_rate,
            frame_samples=self.frame_samples,
            min_delay_ms=self.min_delay_frames * 10,
            max_delay_ms=self.max_delay_frames * 10,
            analysis_ms=self.analysis_frames * 10,
            correlation_threshold=self.correlation_threshold,
        )

    def process(self, samples: object) -> tuple[object, dict[str, object]]:
        import numpy as np

        stereo = np.asarray(samples, dtype=np.int16).reshape(-1, 2)
        mono = stereo.astype(np.float32).mean(axis=1) / 32768.0
        self._raw_frames.append(mono.copy())
        self._frame_index += 1
        correlation = 0.0
        delay_frames = 0
        echo_gain = self._echo_gain
        # Analyze every 20 ms.  Three hits activate cancellation.  Four misses
        # release it; a longer hold caused normal sustained speech to be muted
        # for hundreds of milliseconds after the matching echo had ended.
        if (
            self._frame_index % 2 == 0
            and len(self._raw_frames) == self.analysis_frames
            and len(self._sent_frames)
            >= self.analysis_frames + self.min_delay_frames
        ):
            current = np.concatenate(tuple(self._raw_frames))
            current_norm = float(np.linalg.norm(current))
            sent = tuple(self._sent_frames)
            max_delay = min(
                self.max_delay_frames,
                len(sent) - self.analysis_frames,
            )
            if current_norm > 0.01:
                for candidate_delay in range(
                    self.min_delay_frames,
                    max_delay + 1,
                    2,
                ):
                    # ``sent`` ends one frame before the current microphone
                    # frame, hence the inclusive delay alignment needs +1.
                    end = len(sent) - candidate_delay + 1
                    start = end - self.analysis_frames
                    if start < 0:
                        continue
                    reference = np.concatenate(sent[start:end])
                    reference_norm = float(np.linalg.norm(reference))
                    denominator = current_norm * reference_norm
                    if denominator <= 1e-9:
                        continue
                    dot = float(np.dot(current, reference))
                    candidate = abs(dot / denominator)
                    if candidate > correlation:
                        correlation = candidate
                        delay_frames = candidate_delay
                        echo_gain = max(
                            -1.5,
                            min(1.5, dot / max(reference_norm * reference_norm, 1e-9)),
                        )
            self.max_correlation = max(self.max_correlation, correlation)
            if correlation >= self.correlation_threshold:
                self.candidate_frames += 1
                self._consecutive_hits += 1
                self._consecutive_misses = 0
                self.estimated_delay_ms = float(delay_frames * 10)
                self._echo_gain = echo_gain
                if self._consecutive_hits >= 3:
                    self.active = True
            else:
                self._consecutive_hits = 0
                self._consecutive_misses += 1
                if self._consecutive_misses >= 4:
                    self.active = False
        output = stereo
        self.current_removed_rms_ratio = 0.0
        sent = tuple(self._sent_frames)
        active_delay_frames = int(round(self.estimated_delay_ms / 10.0))
        if self.active and 0 < active_delay_frames <= len(sent):
            delayed = np.asarray(sent[-active_delay_frames], dtype=np.float32)
            if delayed.size == stereo.shape[0]:
                input_float = stereo.astype(np.float32) / 32768.0
                cancelled = input_float - (self._echo_gain * delayed[:, None])
                output = np.clip(
                    np.rint(cancelled * 32768.0), -32768, 32767
                ).astype(np.int16)
                removed = input_float - (output.astype(np.float32) / 32768.0)
                input_rms = float(np.sqrt(np.mean(input_float * input_float)))
                removed_rms = float(np.sqrt(np.mean(removed * removed)))
                self.current_removed_rms_ratio = removed_rms / max(input_rms, 1e-9)
                self.max_removed_rms_ratio = max(
                    self.max_removed_rms_ratio,
                    self.current_removed_rms_ratio,
                )
                self.suppressed_frames += 1
        self._sent_frames.append(
            output.astype(np.float32, copy=False).mean(axis=1) / 32768.0
        )
        return output.reshape(-1), {
            "active": self.active,
            "correlation": round(correlation, 6),
            "estimatedDelayMs": self.estimated_delay_ms,
            "suppressedFrames": self.suppressed_frames,
            "mutedFrames": 0,
            "candidateFrames": self.candidate_frames,
            "maxCorrelation": round(self.max_correlation, 6),
            "echoGain": round(self._echo_gain, 6),
            "removedRmsRatio": round(self.current_removed_rms_ratio, 6),
            "maxRemovedRmsRatio": round(self.max_removed_rms_ratio, 6),
            "mode": "projection_cancellation",
        }


class DaemonIceConfigurationError(RuntimeError):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="only validate dependencies")
    parser.add_argument(
        "--source",
        choices=sorted(ALLOWED_SOURCES),
        default=os.environ.get("REACHY_EDGE_BRIDGE_SOURCE", "daemon").strip().lower(),
        help="video input source: Reachy daemon WebRTC",
    )
    args = parser.parse_args()

    Gst.init(None)
    _emit_process_phase("preflight")
    missing = _missing_elements(
        [
            "webrtcsrc",
            "queue",
            "videoconvert",
            "videoscale",
            "videorate",
            "capsfilter",
            "tee",
            "h264parse",
            "avdec_h264",
            "rtph264pay",
            "jpegenc",
            "appsink",
            "appsrc",
            "audioconvert",
            "audioresample",
            "audiobuffersplit",
            "audiomixer",
            "audiotestsrc",
            "valve",
            "opusenc",
            "rtpopuspay",
            "splitmuxsink",
            "x264enc",
            "avenc_aac",
            "aacparse",
            "fakesink",
        ]
    )
    if not _find_h264_encoder():
        missing.append("h264 encoder (x264enc/openh264enc/vtenc_h264/vtenc_h264_hw)")
    if missing:
        print(f"Missing GStreamer elements: {', '.join(missing)}", file=sys.stderr)
        return 2
    try:
        _check_daemon_h264_decode_contract()
        _check_i420_content_sampling()
    except RuntimeError as exc:
        print(f"Invalid GStreamer native media contract: {exc}", file=sys.stderr)
        return 2
    _emit_process_phase("dependencies_ready")
    if args.check:
        print("GStreamer native LiveKit media bridge dependencies are available")
        return 0
    if args.source not in ALLOWED_SOURCES:
        print(f"Invalid source: {args.source}", file=sys.stderr)
        return 2

    try:
        _daemon_ice_config_from_env()
    except DaemonIceConfigurationError as exc:
        print(
            json.dumps(
                {
                    "event": "bridge.error",
                    "failureCode": exc.code,
                    "error": exc.message,
                },
                separators=(",", ":"),
            ),
            file=sys.stderr,
            flush=True,
        )
        return 2

    producer_peer_id = os.environ.get(
        "REACHY_DAEMON_WEBRTC_PRODUCER_PEER_ID", ""
    ).strip()
    if args.source == "daemon" and not producer_peer_id:
        producer_peer_id = discover_daemon_producer(
            _daemon_signaling_url(),
            producer_name=os.environ.get(
                "REACHY_DAEMON_WEBRTC_PRODUCER_NAME",
                DAEMON_PRODUCER_NAME,
            ).strip()
            or DAEMON_PRODUCER_NAME,
            timeout_seconds=_int_env(
                "REACHY_DAEMON_WEBRTC_PRODUCER_TIMEOUT_SECONDS", 8
            ),
        )
        if not producer_peer_id:
            return 1

    bridge = MediaBridge.from_env(
        source=args.source,
        producer_peer_id=producer_peer_id,
    )
    bridge.run()
    return 1 if bridge.failed else 0


def discover_daemon_producer(
    signaling_url: str,
    *,
    producer_name: str,
    timeout_seconds: int,
) -> str:
    """Discover the official daemon producer through its signalling protocol.

    The daemon media acquire endpoint returns before its webrtcsink producer is
    registered. Reachy's official ``webrtc_utils.get_producer_list`` uses the
    rswebrtc signaller's ``list`` message; polling that message avoids racing
    the first empty list and lets the production source use an explicit peer id.
    """
    _emit_process_phase("producer_discovery")
    deadline = time.monotonic() + max(1, timeout_seconds)
    last_failure = ""
    stable_peer_id = ""
    stable_since = 0.0
    stable_observations = 0
    while time.monotonic() < deadline:
        try:
            with websocket_connect(
                signaling_url,
                open_timeout=1,
                close_timeout=1,
            ) as websocket:
                websocket.recv(timeout=1)
                websocket.send(json.dumps({"type": "list"}))
                response = json.loads(websocket.recv(timeout=1))
                if response.get("type") != "list":
                    raise RuntimeError(
                        f"Unexpected daemon signaller response: {response.get('type')}"
                    )
                matches: list[str] = []
                for producer in response.get("producers", []):
                    peer_id = str(producer.get("id") or "")
                    meta = producer.get("meta") or {}
                    name = str(meta.get("name") or "")
                    print(
                        json.dumps(
                            {
                                "event": "bridge.producer_candidate",
                                "peerId": peer_id,
                                "name": name,
                            },
                            separators=(",", ":"),
                        ),
                        flush=True,
                    )
                    if name != producer_name or not peer_id:
                        continue
                    matches.append(peer_id)
                if len(matches) > 1:
                    raise RuntimeError(
                        f"Multiple daemon producers named {producer_name}: {matches}"
                    )
                if not matches:
                    stable_peer_id = ""
                    stable_since = 0.0
                    stable_observations = 0
                    time.sleep(0.1)
                    continue
                peer_id = matches[0]
                now = time.monotonic()
                if peer_id != stable_peer_id:
                    stable_peer_id = peer_id
                    stable_since = now
                    stable_observations = 1
                else:
                    stable_observations += 1
                if (
                    stable_observations < DAEMON_PRODUCER_STABLE_OBSERVATIONS
                    or now - stable_since < DAEMON_PRODUCER_STABLE_SECONDS
                ):
                    time.sleep(0.1)
                    continue
                print(
                    json.dumps(
                        {
                            "event": "bridge.producer",
                            "state": "selected",
                            "peerId": peer_id,
                            "name": producer_name,
                            "discoveredAt": _utc_now(),
                        },
                        separators=(",", ":"),
                    ),
                    flush=True,
                )
                return peer_id
        except Exception as exc:  # noqa: BLE001 - retry until the hard deadline
            last_failure = str(exc) or exc.__class__.__name__
        time.sleep(0.1)

    message = f"Timed out waiting for daemon producer meta.name={producer_name}"
    print(
        json.dumps(
            {
                "event": "bridge.error",
                "phase": "producer_discovery",
                "failureCode": "edge_daemon_producer_discovery_timeout",
                "error": message,
                "timeoutSeconds": timeout_seconds,
                "lastSignallerError": last_failure,
            },
            separators=(",", ":"),
        ),
        file=sys.stderr,
        flush=True,
    )
    return ""


class MediaBridge:
    def __init__(
        self,
        *,
        source: str,
        daemon_signaling_url: str,
        daemon_producer_peer_id: str,
        daemon_ice_policy: str,
        daemon_ice_local_address: str,
        livekit_ws_url: str,
        livekit_auth_token: str,
        operator_identity: str,
        livekit_room: str,
        latest_frame_path: Path,
        width: int,
        height: int,
        fps: int,
    ) -> None:
        self.source = source
        self.daemon_signaling_url = daemon_signaling_url
        self.daemon_producer_peer_id = daemon_producer_peer_id
        self.daemon_ice_policy = daemon_ice_policy
        self.daemon_ice_local_address = daemon_ice_local_address
        self.livekit_ws_url = livekit_ws_url
        self.livekit_auth_token = livekit_auth_token
        self.operator_identity = operator_identity
        self.livekit_room = livekit_room
        self.latest_frame_path = latest_frame_path
        self.width = width
        self.height = height
        self.fps = fps
        self.pipeline = Gst.Pipeline.new("reachy-livekit-native-media-bridge")
        self.loop = GLib.MainLoop()
        self.frames = 0
        self._last_frames = 0
        self._decoded_frames = 0
        self._last_decoded_frames = 0
        self._decoded_fps = 0.0
        self._last_metrics_time = time.monotonic()
        self._last_frame_at = ""
        self._last_error = ""
        self._video_linked = False
        self._robot_audio_linked = False
        self._daemon_audio_producer_present = False
        self._desktop_listen_desired = False
        self._audio_demand_reasons: set[str] = set()
        self._voice_diagnostics_active = False
        self._diagnostic_session_id = ""
        self._diagnostic_evidence_path = ""
        self._capture_audio_evidence = False
        self._echo_probe_active = False
        self._echo_probe_operation_id = ""
        self._echo_probe_signal: object | None = None
        self._echo_probe_frame_index = 0
        self._echo_probe_reference: list[float] = []
        self._echo_probe_observed: list[float] = []
        self._robot_audio_processing_active = False
        self._robot_audio_tee: Gst.Element | None = None
        self._robot_audio_publish_elements: list[Gst.Element] = []
        self._robot_audio_publish_tee_pad: Gst.Pad | None = None
        self._recording_audio_elements: list[Gst.Element] = []
        self._recording_audio_tee_pad: Gst.Pad | None = None
        self._deferred_daemon_elements: list[Gst.Element] = []
        self._operator_audio_linked = False
        self._daemon_webrtcbin: Gst.Element | None = None
        # PyGObject exposes ice-agent as a borrowed object.  Keep the wrapper
        # alive for the complete WebRTC session; otherwise its finalizer can
        # invalidate the native ICE object after add-local-ip-address returns.
        self._daemon_ice_agent: object | None = None
        self._daemon_ice_configured = False
        self._daemon_ice_gathering_state = "new"
        self._daemon_ice_connection_state = "new"
        self._daemon_ice_local_candidates: list[dict[str, object]] = []
        self._daemon_ice_selected_candidate_pair: dict[str, object] | None = None
        self._daemon_ice_last_state_changed_at = ""
        self._daemon_stats_request_pending = False
        self._daemon_audio_appsrc: GstApp.AppSrc | None = None
        self._daemon_audio_send_ready = False
        self._daemon_audio_send_elements: list[Gst.Element] = []
        self._daemon_audio_send_sink_pad: Gst.Pad | None = None
        self._operator_audio_packets = 0
        self._operator_audio_forwarded_packets = 0
        self._operator_audio_dropped_packets = 0
        self._operator_audio_discontinuities = 0
        self._operator_audio_clipped_samples = 0
        self._operator_audio_total_samples = 0
        self._operator_audio_peak = 0.0
        self._operator_audio_square_sum = 0.0
        self._operator_audio_max_packet_interval_ms = 0.0
        self._operator_audio_next_pts: int | None = None
        self._operator_audio_last_packet_monotonic = 0.0
        self._operator_audio_last_packet_at = ""
        self._operator_audio_last_discontinuity_at = ""
        self._ptt_active = False
        self._ptt_owner = ""
        self._ptt_operation_id = ""
        self._ptt_generation = 0
        self._voice_phase = "idle"
        self._robot_audio_suppressed = False
        self._audio_suspend_reason = ""
        self._operator_audio_rate: Gst.Element | None = None
        self._rtc_receive_path = "livekit_rtc_audio_stream"
        self._voice_transport = "livekit_native_audio"
        self._rtc_connected = False
        self._rtc_participant_ready = False
        self._rtc_participant_sid = ""
        self._rtc_track_sid = ""
        self._rtc_operator_track_muted = True
        self._rtc_frame_size_ms = 10
        self._rtc_frames_received = 0
        self._rtc_last_frames_received = 0
        self._rtc_frames_per_second = 0.0
        self._rtc_queue_overflow_count = 0
        self._rtc_underrun_count = 0
        self._operator_audio_push_lock = threading.Lock()
        self._operator_audio_utterance_id = 0
        self._operator_audio_sequence = 0
        self._operator_audio_duplicate_frames = 0
        self._operator_audio_out_of_order_frames = 0
        self._operator_audio_last_hash = ""
        self._operator_audio_last_hash_sequence = 0
        self._rtc_audio_consumer_sids: set[str] = set()
        self._rtc_duplicate_subscription_events = 0
        self._ptt_rtc_frames_received = 0
        self._ptt_push_attempts = 0
        self._ptt_rtp_packets = 0
        self._ptt_operator_reference: list[float] = []
        self._ptt_robot_observed: list[float] = []
        self._ptt_echo_report: dict[str, object] = {}
        self._operator_feedback_guard = OperatorFeedbackGuard()
        self._operator_feedback_guard_report: dict[str, object] = {}
        self._robot_audio_frame_buffer = bytearray()
        self._robot_audio_frame_lock = threading.Lock()
        self._rtc_stop_event = threading.Event()
        self._rtc_loop: asyncio.AbstractEventLoop | None = None
        self._rtc_room: object | None = None
        self._rtc_module: object | None = _PRELOADED_LIVEKIT_RTC
        self._rtc_video_source: object | None = None
        self._rtc_video_track: object | None = None
        self._rtc_video_publication: object | None = None
        self._rtc_video_queue: asyncio.Queue[tuple[bytes, int]] | None = None
        self._rtc_video_track_sid = ""
        self._publisher_input_frames = 0
        self._publisher_published_frames = 0
        self._publisher_dropped_frames = 0
        self._publisher_last_published_at = ""
        self._rtc_audio_source: object | None = None
        self._rtc_audio_track: object | None = None
        self._rtc_audio_publication: object | None = None
        self._gateway_participant_sid = ""
        self._robot_audio_track_sid = ""
        self._robot_audio_publish_ready = False
        self._robot_audio_frames_received = 0
        self._robot_audio_frames_published = 0
        self._robot_audio_last_frames_published = 0
        self._robot_audio_publish_fps = 0.0
        self._robot_audio_publish_overflow_count = 0
        self._robot_audio_last_published_at = ""
        self._robot_audio_peak = 0.0
        self._robot_audio_square_sum = 0.0
        self._robot_audio_total_samples = 0
        self._robot_audio_clipped_samples = 0
        self._robot_audio_last_non_silent_hash = ""
        self._robot_audio_duplicate_frames = 0
        self._robot_audio_consecutive_duplicate_frames = 0
        self._robot_audio_max_consecutive_duplicate_frames = 0
        self._rtc_thread: threading.Thread | None = None
        self._rtc_audio_fault = (
            "" if self._rtc_module is not None else "livekit_rtc_audio_unavailable"
        )
        self._ptt_started_monotonic = 0.0
        self._recording_video_sink: GstApp.AppSink | None = None
        self._recording_audio_sink: GstApp.AppSink | None = None
        self._recording_pipeline: Gst.Pipeline | None = None
        self._recording_video_appsrc: GstApp.AppSrc | None = None
        self._recording_audio_appsrc: GstApp.AppSrc | None = None
        self._recording_operation_id = ""
        self._recording_path = ""
        self._recording_state = "idle"
        self._recording_started_monotonic = 0.0
        self._recording_started_at = ""
        self._recording_first_sample_at = ""
        self._recording_start_latency_ms = 0
        self._recording_audio_packets = 0
        self._recording_audio_next_pts: int | None = None
        self._recording_video_frames = 0
        self._recording_lock = threading.RLock()
        self._control_thread: threading.Thread | None = None
        self.failed = False
        self._decoder = "avdec_h264"
        self._publisher_encoder = ""
        self._input_caps = ""
        self._parsed_h264_caps = ""
        self._output_caps = ""
        self._content_state = "pending"
        self._content_examined_frames = 0
        self._content_valid_samples = 0
        self._luma_range = 0
        self._latest_frame_write_at = ""
        self._latest_frame_error = ""
        self._first_decoded_frame_at = ""
        self._livekit_track_published_at = ""
        self._stopping = False
        self._latest_frame_temp_path = self.latest_frame_path.with_name(
            f".{self.latest_frame_path.name}.{os.getpid()}.tmp"
        )

    @classmethod
    def from_env(
        cls,
        *,
        source: str,
        producer_peer_id: str = "",
    ) -> "MediaBridge":
        media_root = Path(os.environ.get("REACHY_EDGE_MEDIA_ROOT", "edge-media"))
        latest = Path(
            os.environ.get(
                "REACHY_EDGE_LATEST_FRAME_PATH",
                str(media_root / "latest-frame.jpg"),
            )
        )
        daemon_ice_policy, daemon_ice_local_address = _daemon_ice_config_from_env()
        return cls(
            source=source,
            daemon_signaling_url=_daemon_signaling_url(),
            daemon_producer_peer_id=producer_peer_id
            or os.environ.get(
                "REACHY_DAEMON_WEBRTC_PRODUCER_PEER_ID", ""
            ).strip(),
            daemon_ice_policy=daemon_ice_policy,
            daemon_ice_local_address=daemon_ice_local_address,
            livekit_ws_url=os.environ.get(
                "REACHY_EDGE_LIVEKIT_WS_URL", ""
            ).strip(),
            livekit_auth_token=os.environ.get(
                "REACHY_EDGE_LIVEKIT_AUTH_TOKEN", ""
            ).strip(),
            operator_identity=os.environ.get(
                "REACHY_EDGE_OPERATOR_IDENTITY", ""
            ).strip(),
            livekit_room=os.environ.get(
                "REACHY_EDGE_LIVEKIT_ROOM", "reachy-mini-lan"
            ).strip(),
            latest_frame_path=latest,
            width=_int_env("REACHY_EDGE_VIDEO_WIDTH", 1280),
            height=_int_env("REACHY_EDGE_VIDEO_HEIGHT", 720),
            fps=_int_env("REACHY_EDGE_VIDEO_FPS", 25),
        )

    def run(self) -> None:
        self.latest_frame_path.parent.mkdir(parents=True, exist_ok=True)
        self._emit_event(
            "bridge.producer",
            {
                "state": "selected",
                "peerId": self.daemon_producer_peer_id,
                "discoveredAt": _utc_now(),
            },
        )
        self._set_phase("producer_selected")
        # The native LiveKit participant owns video for the complete bridge
        # lifetime. Audio conversion remains demand-driven on the same room.
        self._add_daemon_source()
        self._set_phase("daemon_signaling")

        bus = self.pipeline.get_bus()
        bus.add_signal_watch()
        bus.connect("message", self._on_bus_message)
        GLib.timeout_add_seconds(1, self._emit_metrics)
        self._control_thread = threading.Thread(
            target=self._read_control_commands,
            name="edge-media-bridge-control",
            daemon=True,
        )
        self._control_thread.start()
        self._start_livekit_rtc_audio_receiver()
        for item in (signal.SIGINT, signal.SIGTERM):
            signal.signal(item, lambda *_: self.stop())

        self._emit_event(
            "bridge.starting",
            {
                "source": self.source,
                "publisherTransport": "livekit_native",
                "latestFramePath": str(self.latest_frame_path),
            },
        )
        self.pipeline.set_state(Gst.State.PLAYING)
        try:
            self.loop.run()
        finally:
            self._stopping = True
            self._ptt_active = False
            self._voice_diagnostics_active = False
            self._desktop_listen_desired = False
            self._audio_demand_reasons.clear()
            self._stop_livekit_rtc_audio_receiver()
            self._stop_recording_pipeline(emit_complete=False)
            self._teardown_daemon_audio_send_chain()
            self.pipeline.set_state(Gst.State.NULL)
            self._latest_frame_temp_path.unlink(missing_ok=True)
            self._emit_metrics()

    def stop(self) -> None:
        self._stopping = True
        self._stop_livekit_rtc_audio_receiver()
        if self.loop.is_running():
            self.loop.quit()

    def _read_control_commands(self) -> None:
        for line in sys.stdin:
            if self._stopping:
                return
            text = line.strip()
            if not text:
                continue
            try:
                payload = json.loads(text)
                if not isinstance(payload, dict):
                    raise ValueError("control command must be a JSON object")
            except (json.JSONDecodeError, ValueError) as exc:
                self._emit_event(
                    "bridge.control",
                    {"state": "rejected", "error": str(exc)},
                    stderr=True,
                )
                continue
            GLib.idle_add(self._handle_control_command, payload)

    def _handle_control_command(self, payload: dict[str, object]) -> bool:
        command = str(payload.get("command") or "").strip()
        operation_id = str(payload.get("operationId") or "").strip()
        try:
            if command == "record.start":
                self._start_recording_pipeline(
                    operation_id=operation_id,
                    output_path=Path(str(payload.get("path") or "")),
                )
            elif command == "record.stop":
                self._begin_recording_finalize(operation_id=operation_id)
            elif command == "ptt.start":
                self._start_ptt(
                    operation_id=operation_id,
                    owner=str(payload.get("owner") or ""),
                    ptt_operation_id=str(payload.get("pttOperationId") or ""),
                    generation=int(payload.get("generation") or 0),
                )
            elif command == "ptt.stop":
                self._stop_ptt(
                    operation_id=operation_id,
                    ptt_operation_id=str(payload.get("pttOperationId") or ""),
                    generation=int(payload.get("generation") or 0),
                )
            elif command == "ptt.release":
                self._release_ptt(
                    operation_id=operation_id,
                    ptt_operation_id=str(payload.get("pttOperationId") or ""),
                    generation=int(payload.get("generation") or 0),
                )
            elif command == "audio.flush":
                self._flush_operator_audio()
                self._emit_event(
                    "bridge.control",
                    {"state": "complete", "command": command, "operationId": operation_id},
                )
            elif command == "audio.suspend":
                self._suspend_robot_audio(
                    operation_id=operation_id,
                    reason=str(payload.get("reason") or "external"),
                )
            elif command == "audio.resume":
                self._resume_robot_audio(operation_id=operation_id)
            elif command == "audio.listen.start":
                self._set_desktop_listen(
                    enabled=True,
                    operation_id=operation_id,
                )
            elif command == "audio.listen.stop":
                self._set_desktop_listen(
                    enabled=False,
                    operation_id=operation_id,
                )
            elif command == "voice.diagnostics.start":
                self._start_voice_diagnostics(
                    operation_id=operation_id,
                    session_id=str(payload.get("sessionId") or ""),
                    evidence_path=str(payload.get("evidencePath") or ""),
                    capture_audio_evidence=bool(payload.get("captureAudioEvidence")),
                )
            elif command == "voice.diagnostics.stop":
                self._stop_voice_diagnostics(operation_id=operation_id)
            elif command == "echo.probe.start":
                self._start_echo_probe(operation_id=operation_id)
            elif command == "bridge.stop":
                # Acknowledge before leaving the GLib loop so the supervisor
                # can distinguish a graceful media teardown from a forced
                # Windows Job Object termination.  The run() finally block then
                # disconnects RTC and transitions both GStreamer pipelines to
                # NULL, allowing the native RTC session to close promptly.
                self._emit_event(
                    "bridge.control",
                    {
                        "state": "stopping",
                        "command": command,
                        "operationId": operation_id,
                    },
                )
                GLib.idle_add(self.stop)
            else:
                raise RuntimeError(f"unsupported bridge control command: {command}")
        except Exception as exc:  # noqa: BLE001 - command boundary
            event = "bridge.recording" if command.startswith("record.") else "bridge.voice"
            self._emit_event(
                event,
                {
                    "state": "faulted",
                    "command": command,
                    "operationId": operation_id,
                    "error": str(exc) or exc.__class__.__name__,
                },
                stderr=True,
            )
        return False

    def _add_daemon_source(self) -> None:
        source = _make("webrtcsrc", "daemon_webrtc")
        self.pipeline.add(source)
        if not self.daemon_producer_peer_id:
            raise RuntimeError("A deterministic daemon producer peer id is required")
        source.set_property("connect-to-first-producer", False)
        # Keep the official rswebrtc control data channel enabled.  The Reachy
        # producer advertises an application m-line and webrtcsrc uses that
        # channel for its session lifecycle.  Disabling it produces an SDP
        # answer that looks valid but leaves the daemon ICE watchdog in
        # `connecting` on GStreamer 1.28.
        source.set_property("stun-server", "")
        _set_if_present(source, "video-codecs", ["H264"])
        source_signaller = source.get_property("signaller")
        _set_if_present(source_signaller, "uri", self.daemon_signaling_url)
        _set_if_present(source_signaller, "producer-peer-id", self.daemon_producer_peer_id)
        source_signaller.connect("producer-removed", self._on_daemon_producer_removed)
        source.connect("deep-element-added", self._on_daemon_deep_element_added)
        source.connect("pad-added", self._on_daemon_pad_added)
        source.sync_state_with_parent()

    def _on_daemon_producer_removed(
        self,
        _signaller: object,
        peer_id: str,
        _meta: object,
    ) -> None:
        if self._stopping:
            return
        if str(peer_id) != self.daemon_producer_peer_id:
            return
        self.failed = True
        self._last_error = "Selected Reachy daemon producer was removed"
        self._emit_event(
            "bridge.producer",
            {
                "state": "removed",
                "peerId": peer_id,
                "removedAt": _utc_now(),
            },
            stderr=True,
        )
        self._emit_event(
            "bridge.error",
            {
                "source": self.source,
                "failureCode": "edge_daemon_producer_removed",
                "error": self._last_error,
            },
            stderr=True,
        )
        GLib.idle_add(self._stop_from_idle)

    def _on_daemon_deep_element_added(
        self,
        _bin: Gst.Bin,
        _sub_bin: Gst.Bin,
        element: Gst.Element,
    ) -> None:
        factory = element.get_factory()
        if factory is None or factory.get_name() != "webrtcbin":
            return
        self._daemon_webrtcbin = element
        element.connect("on-new-transceiver", self._on_daemon_new_transceiver)
        element.connect("on-ice-candidate", self._on_daemon_ice_candidate)
        element.connect(
            "notify::ice-gathering-state",
            self._on_daemon_ice_gathering_state_changed,
        )
        element.connect(
            "notify::ice-connection-state",
            self._on_daemon_ice_connection_state_changed,
        )
        try:
            self._daemon_ice_agent = _configure_daemon_ice_agent(
                element,
                policy=self.daemon_ice_policy,
                local_address=self.daemon_ice_local_address,
            )
        except DaemonIceConfigurationError as exc:
            self._fail_daemon_ice(exc.code, exc.message)
            return
        self._daemon_ice_configured = True
        self._daemon_ice_last_state_changed_at = _utc_now()
        self._set_phase("daemon_ice_configured")
        self._emit_daemon_ice_status()

    def _on_daemon_ice_candidate(
        self,
        _webrtcbin: Gst.Element,
        _mline_index: int,
        candidate: str,
    ) -> None:
        parsed = _parse_ice_candidate(candidate)
        if parsed is None:
            return
        key = (
            parsed.get("address"),
            parsed.get("port"),
            parsed.get("protocol"),
            parsed.get("type"),
        )
        if not any(
            (
                item.get("address"),
                item.get("port"),
                item.get("protocol"),
                item.get("type"),
            )
            == key
            for item in self._daemon_ice_local_candidates
        ):
            self._daemon_ice_local_candidates.append(parsed)
        self._emit_daemon_ice_status()

    def _on_daemon_ice_gathering_state_changed(
        self,
        webrtcbin: Gst.Element,
        _property: object,
    ) -> None:
        state = _enum_nick(webrtcbin.get_property("ice-gathering-state"))
        if state == self._daemon_ice_gathering_state:
            return
        self._daemon_ice_gathering_state = state
        self._daemon_ice_last_state_changed_at = _utc_now()
        if state == "gathering":
            self._set_phase("daemon_ice_gathering")
        self._emit_daemon_ice_status()

    def _on_daemon_ice_connection_state_changed(
        self,
        webrtcbin: Gst.Element,
        _property: object,
    ) -> None:
        state = _enum_nick(webrtcbin.get_property("ice-connection-state"))
        if state == self._daemon_ice_connection_state:
            return
        self._daemon_ice_connection_state = state
        self._daemon_ice_last_state_changed_at = _utc_now()
        if state in {"checking", "connecting"}:
            self._set_phase("daemon_ice_connecting")
        elif state in {"connected", "completed"}:
            self._set_phase(f"daemon_ice_{state}")
            self._request_daemon_webrtc_stats()
        elif state == "failed" and not self._stopping:
            self._fail_daemon_ice(
                "edge_daemon_ice_connection_failed",
                "The daemon WebRTC ICE agent exhausted its candidate pairs",
            )
            return
        self._emit_daemon_ice_status()

    def _request_daemon_webrtc_stats(self) -> None:
        if self._daemon_webrtcbin is None or self._daemon_stats_request_pending:
            return
        self._daemon_stats_request_pending = True
        promise = Gst.Promise.new_with_change_func(
            self._on_daemon_webrtc_stats,
            None,
        )
        self._daemon_webrtcbin.emit("get-stats", None, promise)

    def _on_daemon_webrtc_stats(self, promise: Gst.Promise, _data: object) -> None:
        self._daemon_stats_request_pending = False
        reply = promise.get_reply()
        selected = _selected_candidate_pair_from_stats(reply)
        if selected is None:
            return
        self._daemon_ice_selected_candidate_pair = selected
        self._emit_daemon_ice_status()

    def _emit_daemon_ice_status(self) -> None:
        self._emit_event(
            "bridge.ice",
            {
                "policy": self.daemon_ice_policy,
                "localAddress": self.daemon_ice_local_address,
                "localCandidates": list(self._daemon_ice_local_candidates),
                "gatheringState": self._daemon_ice_gathering_state,
                "connectionState": self._daemon_ice_connection_state,
                "selectedCandidatePair": self._daemon_ice_selected_candidate_pair,
                "lastStateChangedAt": self._daemon_ice_last_state_changed_at,
            },
        )

    def _fail_daemon_ice(self, code: str, message: str) -> None:
        if self.failed or self._stopping:
            return
        self.failed = True
        self._last_error = message
        self._emit_event(
            "bridge.error",
            {
                "source": self.source,
                "failureCode": code,
                "error": message,
                "ice": {
                    "policy": self.daemon_ice_policy,
                    "localAddress": self.daemon_ice_local_address,
                    "gatheringState": self._daemon_ice_gathering_state,
                    "connectionState": self._daemon_ice_connection_state,
                },
            },
            stderr=True,
        )
        GLib.idle_add(self._stop_from_idle)

    def _on_daemon_new_transceiver(
        self,
        _webrtcbin: Gst.Element,
        transceiver: object,
    ) -> None:
        caps = transceiver.get_property("codec-preferences")
        # Match Reachy's official GstWebRTCClient.  The producer offer is
        # bidirectional and rswebrtc creates transceivers before codec caps are
        # always populated, so an unknown early transceiver must also be
        # SENDRECV.  Explicitly identified video is left unchanged.
        if not _is_daemon_audio_transceiver_caps(caps):
            return
        transceiver.set_property("direction", 4)

    def _start_livekit_rtc_audio_receiver(self) -> None:
        if self._rtc_thread is not None:
            return
        if self._rtc_module is None:
            self._rtc_audio_fault = "livekit_rtc_runtime_unavailable"
            self._last_error = _PRELOADED_LIVEKIT_RTC_ERROR or self._rtc_audio_fault
            self._emit_event(
                "bridge.voice",
                {
                    "state": "faulted",
                    "reason": self._rtc_audio_fault,
                    "error": _PRELOADED_LIVEKIT_RTC_ERROR,
                    "receivePath": self._rtc_receive_path,
                },
                stderr=True,
            )
            return
        if not (
            self.livekit_ws_url
            and self.livekit_auth_token
            and self.livekit_room
            and self.operator_identity
        ):
            self._rtc_audio_fault = "livekit_native_identity_unavailable"
            self._last_error = self._rtc_audio_fault
            self._emit_event(
                "bridge.voice",
                {
                    "state": "listen_only",
                    "reason": self._rtc_audio_fault,
                    "receivePath": self._rtc_receive_path,
                },
            )
            return
        self._rtc_stop_event.clear()
        self._rtc_thread = threading.Thread(
            target=self._run_livekit_rtc_audio,
            name="edge-livekit-rtc-gateway",
            daemon=True,
        )
        self._rtc_thread.start()
        self._emit_event(
            "bridge.voice",
            {
                "state": "gateway_subscribing",
                "operatorIdentity": self.operator_identity,
                "receivePath": self._rtc_receive_path,
                "frameSizeMs": self._rtc_frame_size_ms,
            },
        )

    def _prepare_livekit_rtc_runtime(self) -> None:
        if self._rtc_module is not None or self._rtc_audio_fault:
            return
        self._emit_event(
            "bridge.voice",
            {
                "state": "rtc_runtime_loading",
                "operatorIdentity": self.operator_identity,
                "receivePath": self._rtc_receive_path,
            },
        )
        try:
            from livekit import rtc
        except Exception as exc:  # pragma: no cover - deployment preflight
            self._rtc_audio_fault = "livekit_rtc_audio_unavailable"
            self._emit_event(
                "bridge.voice",
                {
                    "state": "listen_only",
                    "reason": self._rtc_audio_fault,
                    "error": str(exc),
                    "receivePath": self._rtc_receive_path,
                },
                stderr=True,
            )
            return
        self._rtc_module = rtc
        self._emit_event(
            "bridge.voice",
            {
                "state": "rtc_runtime_ready",
                "operatorIdentity": self.operator_identity,
                "receivePath": self._rtc_receive_path,
            },
        )

    def _run_livekit_rtc_audio(self) -> None:
        # Give the GLib control callback enough time to emit its operationId
        # acknowledgement before the first native LiveKit import.  That import
        # can briefly hold the GIL on Windows; without this small hand-off the
        # API falsely times out even though the worker subsequently succeeds.
        if self._rtc_stop_event.wait(0.05):
            restart_requested = False
            self._rtc_thread = None
            if restart_requested:
                self._rtc_stop_event.clear()
                self._start_livekit_rtc_audio_receiver()
            return
        self._prepare_livekit_rtc_runtime()
        rtc = self._rtc_module
        if rtc is None:
            self._rtc_audio_fault = "livekit_rtc_audio_unavailable"
            return

        async def receive() -> None:
            room = rtc.Room()
            self._rtc_room = room

            def participant_ready(participant: object) -> None:
                identity = str(getattr(participant, "identity", "") or "")
                if identity != self.operator_identity:
                    return
                self._rtc_participant_ready = True
                self._rtc_participant_sid = str(
                    getattr(participant, "sid", "") or ""
                )
                self._emit_event(
                    "bridge.voice",
                    {
                        "state": "operator_participant_ready",
                        "operatorIdentity": identity,
                        "participantSid": self._rtc_participant_sid,
                        "receivePath": self._rtc_receive_path,
                    },
                )

            def track_subscribed(track: object, publication: object, participant: object) -> None:
                identity = str(getattr(participant, "identity", "") or "")
                sid = str(getattr(publication, "sid", "") or "")
                source = getattr(publication, "source", None)
                kind = getattr(track, "kind", None)
                if (
                    identity != self.operator_identity
                    or kind != rtc.TrackKind.KIND_AUDIO
                    or source != rtc.TrackSource.SOURCE_MICROPHONE
                ):
                    return
                if self._rtc_track_sid and self._rtc_track_sid != sid:
                    self._rtc_audio_fault = "livekit_rtc_duplicate_operator_track"
                    self._emit_event(
                        "bridge.voice",
                        {
                            "state": "faulted",
                            "reason": self._rtc_audio_fault,
                            "participantSid": self._rtc_participant_sid,
                            "trackSid": sid,
                            "receivePath": self._rtc_receive_path,
                        },
                        stderr=True,
                    )
                    return
                # LiveKit may repeat a subscription callback while reconnecting.
                # A second AudioStream for the same SID consumes and injects the
                # same microphone track twice, which is heard as a strong echo at
                # the robot even though there is only one published track.
                if sid in self._rtc_audio_consumer_sids:
                    self._rtc_duplicate_subscription_events += 1
                    self._emit_event(
                        "bridge.voice",
                        {
                            "state": "duplicate_subscription_ignored",
                            "participantSid": self._rtc_participant_sid,
                            "trackSid": sid,
                            "consumerCount": len(self._rtc_audio_consumer_sids),
                            "duplicateSubscriptionEvents": (
                                self._rtc_duplicate_subscription_events
                            ),
                        },
                    )
                    return
                self._rtc_participant_ready = True
                self._rtc_participant_sid = str(getattr(participant, "sid", "") or "")
                self._rtc_track_sid = sid
                self._rtc_operator_track_muted = bool(
                    getattr(publication, "muted", True)
                )
                self._operator_audio_linked = True
                self._emit_event(
                    "bridge.voice",
                    {
                        "state": "operator_audio_live",
                        "operatorIdentity": identity,
                        "participantSid": self._rtc_participant_sid,
                        "trackSid": sid,
                        "microphoneMuted": self._rtc_operator_track_muted,
                        "receivePath": self._rtc_receive_path,
                        "frameSizeMs": self._rtc_frame_size_ms,
                    },
                )
                self._rtc_audio_consumer_sids.add(sid)
                asyncio.create_task(self._consume_livekit_rtc_track(rtc, track, sid))

            def track_unsubscribed(_track: object, publication: object, participant: object) -> None:
                identity = str(getattr(participant, "identity", "") or "")
                sid = str(getattr(publication, "sid", "") or "")
                if identity == self.operator_identity and sid == self._rtc_track_sid:
                    self._rtc_track_sid = ""
                    self._operator_audio_linked = False
                    self._rtc_operator_track_muted = True
                    self._flush_operator_audio()

            def track_muted(publication: object, participant: object) -> None:
                identity = str(getattr(participant, "identity", "") or "")
                sid = str(getattr(publication, "sid", "") or "")
                if identity == self.operator_identity and sid == self._rtc_track_sid:
                    self._rtc_operator_track_muted = True

            def track_unmuted(publication: object, participant: object) -> None:
                identity = str(getattr(participant, "identity", "") or "")
                sid = str(getattr(publication, "sid", "") or "")
                if identity == self.operator_identity and sid == self._rtc_track_sid:
                    self._rtc_operator_track_muted = False

            room.on("participant_connected", participant_ready)
            room.on("track_subscribed", track_subscribed)
            room.on("track_unsubscribed", track_unsubscribed)
            room.on("track_muted", track_muted)
            room.on("track_unmuted", track_unmuted)
            self._emit_event(
                "bridge.voice",
                {
                    "state": "rtc_connecting",
                    "operatorIdentity": self.operator_identity,
                    "receivePath": self._rtc_receive_path,
                },
            )
            await asyncio.wait_for(
                room.connect(self.livekit_ws_url, self.livekit_auth_token),
                timeout=5.0,
            )
            self._rtc_connected = True
            self._rtc_module = rtc
            local_participant = room.local_participant
            self._gateway_participant_sid = str(
                getattr(local_participant, "sid", "") or ""
            )
            video_task = await self._publish_video_track_async(rtc, room)
            if self._desktop_listen_desired:
                await self._publish_robot_audio_track_async(rtc, room)
            for participant in room.remote_participants.values():
                participant_ready(participant)
            self._emit_event(
                "bridge.voice",
                {
                    "state": "gateway_connected",
                    "operatorIdentity": self.operator_identity,
                    "receivePath": self._rtc_receive_path,
                    "transport": self._voice_transport,
                    "gatewayParticipantSid": self._gateway_participant_sid,
                    "robotTrackSid": self._robot_audio_track_sid,
                    "desktopListenDesired": self._desktop_listen_desired,
                },
            )
            while not self._rtc_stop_event.is_set():
                await asyncio.sleep(0.1)
            video_task.cancel()
            try:
                await video_task
            except asyncio.CancelledError:
                pass
            await self._unpublish_robot_audio_track_async(room)
            await self._unpublish_video_track_async(room)
            await room.disconnect()

        try:
            self._rtc_loop = asyncio.new_event_loop()
            asyncio.set_event_loop(self._rtc_loop)
            self._rtc_loop.run_until_complete(receive())
        except Exception as exc:  # noqa: BLE001 - RTC thread boundary
            self._rtc_audio_fault = "livekit_rtc_runtime_unavailable"
            if not self._stopping:
                self.failed = True
                self._last_error = str(exc) or self._rtc_audio_fault
                self._emit_event(
                    "bridge.error",
                    {
                        "failureCode": "edge_native_video_publish_failed",
                        "error": self._last_error,
                        "publisherTransport": "livekit_native",
                    },
                    stderr=True,
                )
                GLib.idle_add(self._stop_from_idle)
            self._emit_event(
                "bridge.voice",
                {
                    "state": "listen_only",
                    "reason": self._rtc_audio_fault,
                    "error": str(exc),
                    "receivePath": self._rtc_receive_path,
                },
                stderr=True,
            )
        finally:
            restart_requested = False
            self._rtc_connected = False
            self._robot_audio_publish_ready = False
            self._clear_robot_audio_publish_queue()
            self._rtc_video_source = None
            self._rtc_video_track = None
            self._rtc_video_publication = None
            self._rtc_video_queue = None
            self._rtc_video_track_sid = ""
            self._rtc_audio_source = None
            self._rtc_audio_track = None
            self._rtc_audio_publication = None
            self._gateway_participant_sid = ""
            self._robot_audio_track_sid = ""
            self._rtc_room = None
            if self._rtc_loop is not None:
                self._rtc_loop.close()
                self._rtc_loop = None
            self._rtc_thread = None
            if not self._stopping:
                settled_state = (
                    "diagnostic_starting"
                    if self._voice_diagnostics_active
                    else "starting"
                    if self._desktop_listen_desired
                    else "idle"
                )
                self._emit_voice_state(settled_state, "")
            if restart_requested:
                self._start_livekit_rtc_audio_receiver()

    async def _publish_video_track_async(self, rtc: object, room: object) -> asyncio.Task[None]:
        source = rtc.VideoSource(self.width, self.height)
        track = rtc.LocalVideoTrack.create_video_track(ROBOT_VIDEO_TRACK_NAME, source)
        options = _native_video_publish_options(
            rtc,
            fps=self.fps,
            max_bitrate=_int_env("REACHY_EDGE_VIDEO_MAX_BITRATE", 4_000_000),
        )
        publication = await room.local_participant.publish_track(track, options)
        self._rtc_video_source = source
        self._rtc_video_track = track
        self._rtc_video_publication = publication
        self._rtc_video_track_sid = str(getattr(publication, "sid", "") or "")
        self._rtc_video_queue = asyncio.Queue(maxsize=1)
        self._publisher_encoder = "livekit-native-h264"
        self._livekit_track_published_at = _utc_now()
        self._emit_event(
            "bridge.publisher",
            {
                "state": "track_published",
                "publisherTransport": "livekit_native",
                "participantSid": self._gateway_participant_sid,
                "videoTrackSid": self._rtc_video_track_sid,
                "trackName": ROBOT_VIDEO_TRACK_NAME,
            },
        )
        return asyncio.create_task(self._pump_native_video_frames(rtc, source))

    async def _pump_native_video_frames(self, rtc: object, source: object) -> None:
        queue = self._rtc_video_queue
        if queue is None:
            return
        while True:
            payload, timestamp_us = await queue.get()
            try:
                frame = rtc.VideoFrame(
                    self.width,
                    self.height,
                    rtc.VideoBufferType.I420,
                    payload,
                )
                source.capture_frame(frame, timestamp_us=timestamp_us)
                self._publisher_published_frames += 1
                self._publisher_last_published_at = _utc_now()
            finally:
                queue.task_done()

    async def _unpublish_video_track_async(self, room: object) -> None:
        track_sid = self._rtc_video_track_sid
        if track_sid:
            try:
                await room.local_participant.unpublish_track(track_sid)
            except Exception as exc:  # noqa: BLE001 - shutdown evidence only
                self._emit_event(
                    "bridge.warning",
                    {"warning": "native_video_unpublish_failed", "error": str(exc)},
                    stderr=True,
                )
        source = self._rtc_video_source
        if source is not None:
            close = getattr(source, "aclose", None)
            if close is not None:
                try:
                    await close()
                except Exception:
                    pass
        self._rtc_video_queue = None
        self._rtc_video_source = None
        self._rtc_video_track = None
        self._rtc_video_publication = None
        self._rtc_video_track_sid = ""

    def _enqueue_native_video_frame(self, payload: bytes, timestamp_us: int) -> None:
        queue = self._rtc_video_queue
        if queue is None:
            self._publisher_dropped_frames += 1
            return
        if queue.full():
            try:
                queue.get_nowait()
                queue.task_done()
                self._publisher_dropped_frames += 1
            except asyncio.QueueEmpty:
                pass
        try:
            queue.put_nowait((payload, timestamp_us))
        except asyncio.QueueFull:
            self._publisher_dropped_frames += 1

    async def _publish_robot_audio_track_async(self, rtc: object, room: object) -> None:
        if self._robot_audio_publish_ready:
            return
        local_participant = room.local_participant
        audio_source = rtc.AudioSource(
            ROBOT_AUDIO_SAMPLE_RATE,
            ROBOT_AUDIO_CHANNELS,
            queue_size_ms=200,
        )
        audio_track = rtc.LocalAudioTrack.create_audio_track(
            ROBOT_AUDIO_TRACK_NAME,
            audio_source,
        )
        publish_options = rtc.TrackPublishOptions()
        publish_options.source = rtc.TrackSource.SOURCE_MICROPHONE
        publication = await local_participant.publish_track(
            audio_track,
            publish_options,
        )
        self._rtc_audio_source = audio_source
        self._rtc_audio_track = audio_track
        self._rtc_audio_publication = publication
        self._robot_audio_track_sid = str(getattr(publication, "sid", "") or "")
        self._robot_audio_publish_ready = True
        self._clear_robot_audio_publish_queue()
        if self._robot_audio_suppressed or not self._desktop_listen_desired:
            audio_track.mute()
        else:
            audio_track.unmute()
        self._emit_event(
            "bridge.voice",
            {
                "state": "robot_audio_published",
                "transport": self._voice_transport,
                "gatewayParticipantSid": self._gateway_participant_sid,
                "robotTrackSid": self._robot_audio_track_sid,
                "trackName": ROBOT_AUDIO_TRACK_NAME,
                "desktopListenDesired": self._desktop_listen_desired,
            },
        )

    async def _unpublish_robot_audio_track_async(self, room: object) -> None:
        source = self._rtc_audio_source
        track = self._rtc_audio_track
        track_sid = self._robot_audio_track_sid
        self._robot_audio_publish_ready = False
        self._clear_robot_audio_publish_queue()
        if track is not None:
            track.mute()
        if source is not None:
            try:
                source.clear_queue()
            except Exception:
                pass
        if track_sid:
            try:
                await room.local_participant.unpublish_track(track_sid)
            except Exception as exc:  # noqa: BLE001 - cleanup is best effort
                self._emit_event(
                    "bridge.warning",
                    {"warning": "robot_audio_unpublish_failed", "error": str(exc)},
                    stderr=True,
                )
        self._rtc_audio_source = None
        self._rtc_audio_track = None
        self._rtc_audio_publication = None
        self._robot_audio_track_sid = ""

    async def _capture_robot_audio_frame_async(
        self,
        rtc: object,
        audio_source: object,
        pcm: bytes,
    ) -> None:
        frame = rtc.AudioFrame(
            data=pcm,
            sample_rate=ROBOT_AUDIO_SAMPLE_RATE,
            num_channels=ROBOT_AUDIO_CHANNELS,
            samples_per_channel=ROBOT_AUDIO_SAMPLES_PER_CHANNEL,
        )
        await audio_source.capture_frame(frame)
        self._robot_audio_frames_published += 1
        self._robot_audio_last_published_at = _utc_now()

    async def _consume_livekit_rtc_track(self, rtc: object, track: object, sid: str) -> None:
        import numpy as np

        stream = rtc.AudioStream.from_track(
            track=track,
            capacity=20,
            sample_rate=16_000,
            num_channels=2,
            frame_size_ms=self._rtc_frame_size_ms,
        )
        try:
            async for event in stream:
                if sid != self._rtc_track_sid or self._rtc_stop_event.is_set():
                    break
                frame = event.frame
                if (
                    frame.sample_rate != 16_000
                    or frame.num_channels != 2
                    or frame.samples_per_channel != 160
                ):
                    self._rtc_audio_fault = "livekit_rtc_audio_frame_contract_invalid"
                    self._emit_event(
                        "bridge.voice",
                        {
                            "state": "faulted",
                            "reason": self._rtc_audio_fault,
                            "sampleRate": frame.sample_rate,
                            "numChannels": frame.num_channels,
                            "samplesPerChannel": frame.samples_per_channel,
                        },
                        stderr=True,
                    )
                    GLib.idle_add(self._handle_rtc_audio_fault)
                    break
                self._rtc_frames_received += 1
                if not self._ptt_active:
                    continue
                self._ptt_rtc_frames_received += 1
                samples = np.frombuffer(frame.data, dtype="<i2")
                expected_samples = frame.samples_per_channel * frame.num_channels
                if samples.size != expected_samples:
                    self._rtc_audio_fault = "livekit_rtc_audio_sample_count_invalid"
                    GLib.idle_add(self._handle_rtc_audio_fault)
                    break
                raw_pcm = (
                    samples.astype(np.float32, copy=False) / 32768.0
                ).astype("<f4", copy=False).tobytes()
                if len(self._ptt_operator_reference) < 15 * 16_000:
                    mono = samples.reshape(-1, 2).astype(np.float32).mean(axis=1)
                    remaining = 15 * 16_000 - len(self._ptt_operator_reference)
                    self._ptt_operator_reference.extend(
                        float(value) / 32768.0 for value in mono[:remaining]
                    )
                guarded_samples, guard_report = self._operator_feedback_guard.process(
                    samples
                )
                self._operator_feedback_guard_report = guard_report
                pcm = (
                    guarded_samples.astype(np.float32, copy=False) / 32768.0
                ).astype("<f4", copy=False).tobytes()
                self._operator_audio_sequence += 1
                frame_hash = hashlib.blake2s(
                    raw_pcm,
                    digest_size=8,
                ).hexdigest()
                if (
                    frame_hash == self._operator_audio_last_hash
                    and samples.size
                    and int(np.max(np.abs(samples))) >= 256
                ):
                    self._operator_audio_duplicate_frames += 1
                self._operator_audio_last_hash = frame_hash
                self._operator_audio_last_hash_sequence = self._operator_audio_sequence
                # AudioStream already emits clocked 10 ms frames. Pushing those
                # frames directly preserves the LiveKit playout clock. A second
                # Python pacer races that clock, producing artificial underruns,
                # repeated DISCONT anchors and audible bursts on the robot.
                self._push_operator_pcm(pcm)
        finally:
            self._rtc_audio_consumer_sids.discard(sid)
            await stream.aclose()

    def _push_operator_pcm(self, pcm: bytes, *, diagnostic_probe: bool = False) -> None:
        with self._operator_audio_push_lock:
            appsrc = self._daemon_audio_appsrc
            gate_open = self._ptt_active or (
                diagnostic_probe and self._echo_probe_active
            )
            if not gate_open or appsrc is None or not self._daemon_audio_send_ready:
                return
            self._ptt_push_attempts += 1
            self._operator_audio_packets += 1
            buffer = Gst.Buffer.new_allocate(None, len(pcm), None)
            buffer.fill(0, pcm)
            duration = self._rtc_frame_size_ms * Gst.MSECOND
            now_monotonic = time.monotonic()
            if self._operator_audio_last_packet_monotonic > 0:
                interval_ms = (
                    now_monotonic - self._operator_audio_last_packet_monotonic
                ) * 1000
                self._operator_audio_max_packet_interval_ms = max(
                    self._operator_audio_max_packet_interval_ms, interval_ms
                )
                if interval_ms > 200:
                    self._operator_audio_next_pts = None
            discontinuity = self._operator_audio_next_pts is None
            if discontinuity:
                running_time = self._pipeline_running_time()
                buffer.pts = running_time
                buffer.dts = running_time
                buffer.set_flags(Gst.BufferFlags.DISCONT)
                self._operator_audio_discontinuities += 1
                self._operator_audio_last_discontinuity_at = _utc_now()
                self._operator_audio_next_pts = running_time + duration
            else:
                buffer.pts = Gst.CLOCK_TIME_NONE
                buffer.dts = Gst.CLOCK_TIME_NONE
            buffer.duration = duration
            self._operator_audio_last_packet_monotonic = now_monotonic
            self._operator_audio_last_packet_at = _utc_now()
            self._measure_operator_audio(buffer)
            result = appsrc.emit("push-buffer", buffer)
            if result != Gst.FlowReturn.OK:
                self._rtc_audio_fault = f"daemon_audio_appsrc_{result.value_nick}"
                GLib.idle_add(self._handle_rtc_audio_fault)
                return
            self._operator_audio_forwarded_packets += 1
            if self._operator_audio_forwarded_packets == 1 or discontinuity:
                self._emit_event(
                    "bridge.voice",
                    {
                        "state": "operator_audio_packet",
                        "operatorIdentity": self.operator_identity,
                        "participantSid": self._rtc_participant_sid,
                        "trackSid": self._rtc_track_sid,
                        "lastPacketAt": self._operator_audio_last_packet_at,
                        "lastDiscontinuityAt": self._operator_audio_last_discontinuity_at,
                        "operatorGateOpen": True,
                        "robotAudioSuppressed": True,
                        "receivePath": self._rtc_receive_path,
                    },
                )

    def _handle_rtc_audio_fault(self) -> bool:
        code = self._rtc_audio_fault or "livekit_rtc_audio_fault"
        self._rtc_audio_fault = ""
        self._set_voice_gateway_fault(
            code,
            detail={"queueOverflowCount": self._rtc_queue_overflow_count},
        )
        return False

    def _stop_livekit_rtc_audio_receiver(self) -> None:
        self._rtc_stop_event.set()

    def _pipeline_running_time(self) -> int:
        clock = self.pipeline.get_pipeline_clock()
        if clock is None:
            return 0
        base_time = self.pipeline.get_base_time()
        if base_time == Gst.CLOCK_TIME_NONE:
            return 0
        return max(0, int(clock.get_time() - base_time))

    def _measure_operator_audio(self, buffer: Gst.Buffer) -> None:
        mapped, map_info = buffer.map(Gst.MapFlags.READ)
        if not mapped:
            return
        try:
            values = memoryview(map_info.data).cast("f")
            peak = max((abs(float(value)) for value in values), default=0.0)
            clipped = sum(1 for value in values if abs(float(value)) >= 0.999)
            self._operator_audio_peak = max(self._operator_audio_peak, peak)
            self._operator_audio_square_sum += sum(
                float(value) * float(value) for value in values
            )
            self._operator_audio_clipped_samples += clipped
            self._operator_audio_total_samples += len(values)
        finally:
            buffer.unmap(map_info)

    def _start_ptt(
        self,
        *,
        operation_id: str,
        owner: str,
        ptt_operation_id: str,
        generation: int,
    ) -> None:
        if self._audio_suspend_reason:
            raise RuntimeError(f"audio is suspended: {self._audio_suspend_reason}")
        if self._ptt_active:
            if (
                owner
                and owner == self._ptt_owner
                and ptt_operation_id == self._ptt_operation_id
                and generation == self._ptt_generation
            ):
                self._emit_voice_control("active", operation_id)
                return
            raise RuntimeError("PTT is already owned by another operator")
        if not ptt_operation_id or generation <= 0:
            raise RuntimeError("ptt_operation_identity_required")
        if generation < self._ptt_generation:
            raise RuntimeError("stale_ptt_generation")
        if not self._daemon_audio_send_ready:
            raise RuntimeError("daemon return audio is not ready")
        if not self._voice_diagnostics_active:
            raise RuntimeError("voice_diagnostics_not_active")
        if (
            not self._rtc_connected
            or not self._rtc_participant_ready
            or not self._operator_audio_linked
            or not self._rtc_track_sid
        ):
            raise RuntimeError("LiveKit RTC operator audio receiver is not ready")
        if self._rtc_audio_fault:
            raise RuntimeError(self._rtc_audio_fault)
        if not self._rtc_operator_track_muted:
            raise RuntimeError("operator microphone must be muted before PTT ownership starts")
        self._ptt_owner = owner or self.operator_identity
        self._ptt_operation_id = ptt_operation_id
        self._ptt_generation = generation
        self._ptt_active = True
        self._voice_phase = "active"
        self._ptt_started_monotonic = time.monotonic()
        self._rtc_underrun_count = 0
        self._operator_audio_next_pts = None
        self._operator_audio_last_packet_monotonic = 0.0
        self._operator_audio_forwarded_packets = 0
        self._operator_audio_utterance_id += 1
        self._operator_audio_sequence = 0
        self._operator_audio_last_hash = ""
        self._operator_audio_last_hash_sequence = 0
        self._operator_audio_duplicate_frames = 0
        self._operator_audio_out_of_order_frames = 0
        self._ptt_rtc_frames_received = 0
        self._ptt_push_attempts = 0
        self._ptt_rtp_packets = 0
        self._ptt_operator_reference = []
        self._ptt_robot_observed = []
        self._ptt_echo_report = {}
        self._operator_feedback_guard.reset()
        self._operator_feedback_guard_report = {}
        self._robot_audio_suppressed = True
        self._set_robot_audio_track_muted(True)
        self._flush_operator_audio()
        self._emit_voice_control("active", operation_id)

    def _stop_ptt(
        self,
        *,
        operation_id: str,
        ptt_operation_id: str,
        generation: int,
    ) -> None:
        self._validate_ptt_operation(ptt_operation_id, generation)
        self._ptt_active = False
        self._voice_phase = "draining"
        # Suppression is an invariant for the whole drain window.  Only the
        # explicit Edge-owned ptt.release command may lift it after the
        # official daemon queue clear has completed.
        self._robot_audio_suppressed = True
        self._set_robot_audio_track_muted(True)
        self._flush_operator_audio()
        self._finish_ptt_audio_evidence()
        self._emit_voice_control("draining", operation_id)

    def _release_ptt(
        self,
        *,
        operation_id: str,
        ptt_operation_id: str,
        generation: int,
    ) -> None:
        self._validate_ptt_operation(ptt_operation_id, generation)
        if self._ptt_active:
            raise RuntimeError("ptt_release_while_active")
        if self._audio_suspend_reason:
            raise RuntimeError(f"audio is suspended: {self._audio_suspend_reason}")
        self._robot_audio_suppressed = False
        self._set_robot_audio_track_muted(not self._desktop_listen_desired)
        self._ptt_owner = ""
        self._voice_phase = "idle"
        self._emit_voice_control("idle", operation_id)

    def _validate_ptt_operation(self, ptt_operation_id: str, generation: int) -> None:
        if (
            not ptt_operation_id
            or ptt_operation_id != self._ptt_operation_id
            or generation != self._ptt_generation
        ):
            raise RuntimeError("stale_ptt_operation")

    def _suspend_robot_audio(self, *, operation_id: str, reason: str) -> None:
        self._ptt_active = False
        self._ptt_owner = ""
        self._voice_phase = "suspended"
        self._audio_suspend_reason = reason or "external"
        self._flush_operator_audio()
        self._robot_audio_suppressed = True
        self._set_robot_audio_track_muted(True)
        self._emit_voice_control("suspended", operation_id)

    def _resume_robot_audio(self, *, operation_id: str) -> None:
        self._audio_suspend_reason = ""
        self._robot_audio_suppressed = False
        self._voice_phase = "idle"
        self._set_robot_audio_track_muted(not self._desktop_listen_desired)
        self._emit_voice_control("idle", operation_id)

    def _set_robot_audio_track_muted(self, muted: bool) -> None:
        self._clear_robot_audio_publish_queue()
        source = self._rtc_audio_source
        track = self._rtc_audio_track
        loop = self._rtc_loop
        if track is None or loop is None or loop.is_closed():
            return

        def apply() -> None:
            if source is not None:
                try:
                    source.clear_queue()
                except Exception:
                    pass
            if muted:
                track.mute()
            else:
                track.unmute()

        loop.call_soon_threadsafe(apply)

    def _flush_operator_audio(self) -> None:
        with self._operator_audio_push_lock:
            self._operator_audio_next_pts = None
            self._operator_audio_last_packet_monotonic = 0.0
            appsrc = self._daemon_audio_appsrc
            if appsrc is None:
                return
            appsrc.send_event(Gst.Event.new_flush_start())
            appsrc.send_event(Gst.Event.new_flush_stop(False))

    def _operator_audio_queue_depth_frames(self) -> int:
        appsrc = self._daemon_audio_appsrc
        if appsrc is None or appsrc.find_property("current-level-time") is None:
            return 0
        level = max(0, int(appsrc.get_property("current-level-time")))
        frame_duration = self._rtc_frame_size_ms * Gst.MSECOND
        return int((level + frame_duration - 1) // frame_duration)

    def _emit_voice_control(self, state: str, operation_id: str) -> None:
        queue_depth_ms = 0
        appsrc = self._daemon_audio_appsrc
        if appsrc is not None and appsrc.find_property("current-level-time") is not None:
            queue_depth_ms = int(appsrc.get_property("current-level-time") / 1_000_000)
        clipped_ratio = (
            self._operator_audio_clipped_samples / self._operator_audio_total_samples
            if self._operator_audio_total_samples
            else 0.0
        )
        rms = (
            math.sqrt(self._operator_audio_square_sum / self._operator_audio_total_samples)
            if self._operator_audio_total_samples
            else 0.0
        )
        payload = {
            "state": state,
                "phase": self._voice_phase,
                "operationId": operation_id,
                "pttOperationId": self._ptt_operation_id,
                "generation": self._ptt_generation,
                "owner": self._ptt_owner,
                "operatorIdentity": self.operator_identity,
                "transport": self._voice_transport,
                "receivePath": self._rtc_receive_path,
                "gatewayParticipantSid": self._gateway_participant_sid,
                "robotTrackSid": self._robot_audio_track_sid,
                "rtcConnected": self._rtc_connected,
                "operatorParticipantReady": self._rtc_participant_ready,
                "participantSid": self._rtc_participant_sid,
                "trackSid": self._rtc_track_sid,
                "operatorParticipantSid": self._rtc_participant_sid,
                "operatorTrackSid": self._rtc_track_sid,
                "microphoneMuted": self._rtc_operator_track_muted,
                "rtcFramesPerSecond": self._rtc_frames_per_second,
                "frameSizeMs": self._rtc_frame_size_ms,
                "queueDepthFrames": self._operator_audio_queue_depth_frames(),
                "queueOverflowCount": self._rtc_queue_overflow_count,
                "underrunCount": self._rtc_underrun_count,
                "captureProcessingRequested": True,
                "xmosEchoEnabled": None,
                "xmosConverged": None,
                "xmosStatusSource": "not_exposed_by_daemon_api",
                "operatorGateOpen": self._ptt_active,
                "gateOpen": self._ptt_active,
                "robotAudioSuppressed": self._robot_audio_suppressed,
                "audioSuppressedReason": self._audio_suspend_reason,
                "queueDepthMs": queue_depth_ms,
                "lastPacketAt": self._operator_audio_last_packet_at,
                "lastDiscontinuityAt": self._operator_audio_last_discontinuity_at,
                "clippedSampleRatio": round(clipped_ratio, 6),
                "peak": round(self._operator_audio_peak, 4),
                "rms": round(rms, 4),
                "maxPacketIntervalMs": round(self._operator_audio_max_packet_interval_ms, 2),
                "insertedSamples": 0,
                "droppedSamples": 0,
                "forwardedPackets": self._operator_audio_forwarded_packets,
                "forwardedFrames": self._operator_audio_forwarded_packets,
                "rtcFramesReceived": self._ptt_rtc_frames_received,
                "pushAttempts": self._ptt_push_attempts,
                "rtpPackets": self._ptt_rtp_packets,
                "duplicateFrames": self._operator_audio_duplicate_frames,
                "outOfOrderFrames": self._operator_audio_out_of_order_frames,
                "consumerCount": len(self._rtc_audio_consumer_sids),
                "duplicateSubscriptionEvents": self._rtc_duplicate_subscription_events,
                "pttEcho": dict(self._ptt_echo_report),
                "feedbackGuard": dict(self._operator_feedback_guard_report),
                "lastForwardedAt": self._operator_audio_last_packet_at,
                "droppedPackets": self._operator_audio_dropped_packets,
                "discontinuities": self._operator_audio_discontinuities,
            }
        self._append_voice_diagnostic_event(payload)
        self._emit_event("bridge.voice", payload)

    def _append_voice_diagnostic_event(self, payload: dict[str, object]) -> None:
        if not self._voice_diagnostics_active or not self._diagnostic_evidence_path:
            return
        evidence_dir = Path(self._diagnostic_evidence_path)
        evidence_dir.mkdir(parents=True, exist_ok=True)
        record = {"event": "ptt_state", "timestamp": _utc_now(), **payload}
        with (evidence_dir / "events.jsonl").open("a", encoding="utf-8") as stream:
            stream.write(json.dumps(record, ensure_ascii=False) + "\n")

    def _finish_ptt_audio_evidence(self) -> None:
        import wave

        import numpy as np

        from windows_edge_backend.echo_metrics import (
            analyze_delayed_self_echo,
            analyze_residual_echo,
        )

        reference = np.asarray(self._ptt_operator_reference, dtype=np.float32)
        observed = np.asarray(self._ptt_robot_observed, dtype=np.float32)
        size = min(reference.size, observed.size)
        metrics = analyze_residual_echo(
            reference[:size],
            observed[:size],
            noise_floor_seconds=0.25,
        )
        operator_feedback = analyze_delayed_self_echo(reference)
        report: dict[str, object] = {
            **metrics,
            "kind": "real_ptt_post_xmos",
            "operationId": self._ptt_operation_id,
            "generation": self._ptt_generation,
            "referenceSamples": int(reference.size),
            "observedSamples": int(observed.size),
            "comparedSamples": int(size),
            "sampleRate": 16_000,
            "captureAudioEvidence": self._capture_audio_evidence,
            "scope": (
                "real operator LiveKit track versus simultaneous post-XMOS "
                "robot microphone; does not prove the Windows microphone "
                "did not acoustically recapture the Reachy speaker"
            ),
            "operatorFeedback": operator_feedback,
            "feedbackGuard": dict(self._operator_feedback_guard_report),
        }
        evidence_dir = Path(self._diagnostic_evidence_path)
        if self._capture_audio_evidence and size and self._diagnostic_evidence_path:
            evidence_dir.mkdir(parents=True, exist_ok=True)
            for name, samples in (
                ("operator_ptt_reference.wav", reference[:size]),
                ("robot_post_aec_during_ptt.wav", observed[:size]),
            ):
                pcm16 = np.clip(samples, -1.0, 1.0)
                pcm16 = (pcm16 * 32767.0).astype("<i2", copy=False)
                with wave.open(str(evidence_dir / name), "wb") as writer:
                    writer.setnchannels(1)
                    writer.setsampwidth(2)
                    writer.setframerate(16_000)
                    writer.writeframes(pcm16.tobytes())
            self._capture_audio_evidence = False
        self._ptt_echo_report = report
        self._append_voice_diagnostic_event(
            {
                "state": "ptt_audio_evidence",
                "phase": self._voice_phase,
                "operationId": self._ptt_operation_id,
                "generation": self._ptt_generation,
                "pttEcho": report,
            }
        )

    def _setup_daemon_audio_send_chain(self) -> bool:
        if self._daemon_audio_send_ready or self._daemon_webrtcbin is None:
            return False
        sink_pad = None
        payload_type = 96
        iterator = self._daemon_webrtcbin.iterate_sink_pads()
        while True:
            result, pad = iterator.next()
            if result == Gst.IteratorResult.DONE:
                break
            if result == Gst.IteratorResult.RESYNC:
                iterator.resync()
                continue
            if result != Gst.IteratorResult.OK or pad.is_linked():
                continue
            caps = pad.query_caps(None)
            if caps is None or caps.get_size() == 0:
                continue
            structure = caps.get_structure(0)
            encoding = str(structure.get_string("encoding-name") or "").upper()
            if encoding != "OPUS":
                continue
            sink_pad = pad
            ok, value = structure.get_int("payload")
            if ok:
                payload_type = value
            break
        if sink_pad is None:
            return False

        appsrc = _make("appsrc", "daemon_voice_appsrc")
        appsrc.set_property("format", Gst.Format.TIME)
        appsrc.set_property("is-live", True)
        appsrc.set_property("do-timestamp", False)
        appsrc.set_property("caps", self._voice_raw_caps())
        app_queue = _make("queue", "daemon_voice_send_queue")
        app_queue.set_property("leaky", 0)
        app_queue.set_property("max-size-buffers", 25)
        app_queue.set_property("max-size-bytes", 0)
        app_queue.set_property("max-size-time", 250_000_000)
        convert = _make("audioconvert", None)
        resample = _make("audioresample", None)
        silence = _make("audiotestsrc", "daemon_voice_silence")
        silence.set_property("is-live", True)
        silence.set_property("wave", 4)
        silence_queue = _make("queue", None)
        mixer = _make("audiomixer", "daemon_voice_mixer")
        output_caps = _make("capsfilter", "daemon_voice_caps")
        output_caps.set_property(
            "caps",
            Gst.Caps.from_string("audio/x-raw,rate=16000,channels=2"),
        )
        encoder = _make("opusenc", "daemon_voice_opus")
        _set_if_present(encoder, "audio-type", "restricted-lowdelay")
        _set_if_present(encoder, "frame-size", 10)
        pay = _make("rtpopuspay", "daemon_voice_pay")
        pay.set_property("pt", payload_type)
        pay_src_pad = pay.get_static_pad("src")
        if pay_src_pad is not None:
            pay_src_pad.add_probe(
                Gst.PadProbeType.BUFFER,
                self._count_daemon_voice_rtp_probe,
            )
        elements = [
            appsrc,
            app_queue,
            convert,
            resample,
            silence,
            silence_queue,
            mixer,
            output_caps,
            encoder,
            pay,
        ]
        for element in elements:
            self.pipeline.add(element)
        for left, right in (
            (appsrc, app_queue),
            (app_queue, convert),
            (convert, resample),
            (resample, mixer),
            (silence, silence_queue),
            (silence_queue, mixer),
            (mixer, output_caps),
            (output_caps, encoder),
            (encoder, pay),
        ):
            if not left.link(right):
                raise RuntimeError(
                    f"Failed to link voice element {left.get_name()} -> {right.get_name()}"
                )
        src_pad = pay.get_static_pad("src")
        if src_pad is None or src_pad.link_full(
            sink_pad,
            Gst.PadLinkCheck.NOTHING,
        ) != Gst.PadLinkReturn.OK:
            raise RuntimeError("Failed to link operator Opus RTP into daemon WebRTC")
        for element in elements:
            element.sync_state_with_parent()
        self._daemon_audio_appsrc = appsrc
        self._daemon_audio_send_ready = True
        self._daemon_audio_send_elements = elements
        self._daemon_audio_send_sink_pad = sink_pad
        self.pipeline.recalculate_latency()
        self._emit_event(
            "bridge.voice",
            {
                "state": "return_audio_ready",
                "operatorIdentity": self.operator_identity,
            },
        )
        return False

    def _count_daemon_voice_rtp_probe(
        self,
        _pad: Gst.Pad,
        _info: Gst.PadProbeInfo,
    ) -> Gst.PadProbeReturn:
        if self._ptt_active:
            self._ptt_rtp_packets += 1
        return Gst.PadProbeReturn.OK

    def _teardown_daemon_audio_send_chain(self) -> None:
        appsrc = self._daemon_audio_appsrc
        self._flush_operator_audio()
        self._daemon_audio_appsrc = None
        self._daemon_audio_send_ready = False
        if appsrc is not None:
            try:
                appsrc.emit("end-of-stream")
            except Exception:
                pass
        sink_pad = self._daemon_audio_send_sink_pad
        self._daemon_audio_send_sink_pad = None
        if sink_pad is not None:
            peer = sink_pad.get_peer()
            if peer is not None:
                peer.unlink(sink_pad)
        elements = list(self._daemon_audio_send_elements)
        self._daemon_audio_send_elements = []
        for element in reversed(elements):
            element.set_state(Gst.State.NULL)
        for element in reversed(elements):
            if element.get_parent() is self.pipeline:
                self.pipeline.remove(element)
        if elements:
            self.pipeline.recalculate_latency()

    def _link_daemon_audio_to_livekit(self, pad: Gst.Pad) -> None:
        queue = _make("queue", "robot_audio_queue")
        queue.set_property("leaky", 2)
        queue.set_property("max-size-time", 100_000_000)
        queue.set_property("max-size-bytes", 0)
        encoded_caps = _make("capsfilter", "robot_audio_encoded_caps")
        encoded_caps.set_property("caps", Gst.Caps.from_string("audio/x-opus"))
        tee = _make("tee", "robot_audio_tee")
        drop_queue = _make("queue", "robot_audio_idle_drop_queue")
        drop_queue.set_property("leaky", 2)
        drop_queue.set_property("max-size-buffers", 2)
        drop_queue.set_property("max-size-bytes", 0)
        drop_queue.set_property("max-size-time", 20_000_000)
        drop_sink = _make("fakesink", "robot_audio_idle_drop")
        drop_sink.set_property("sync", False)
        drop_sink.set_property("async", False)
        # Keep the idle branch encoded. This gives the daemon audio pad a
        # deterministic format without paying for decode/resample callbacks
        # until a real consumer acquires an audio demand.
        main_elements = [queue, encoded_caps, tee]
        self._add_and_link(main_elements)
        self.pipeline.add(drop_queue)
        self.pipeline.add(drop_sink)
        if not drop_queue.link(drop_sink):
            raise RuntimeError("Failed to link robot audio idle drop branch")
        drop_pad = tee.request_pad_simple("src_%u")
        drop_sink_pad = drop_queue.get_static_pad("sink")
        if (
            drop_pad is None
            or drop_sink_pad is None
            or drop_pad.link(drop_sink_pad) != Gst.PadLinkReturn.OK
        ):
            raise RuntimeError("Failed to link robot audio tee -> idle drop")
        _link_pad_to_element(pad, queue)
        if not drop_queue.sync_state_with_parent() or not drop_sink.sync_state_with_parent():
            raise RuntimeError("Failed to start robot audio idle drop branch")
        self._robot_audio_tee = tee
        self._daemon_audio_producer_present = True
        self._emit_voice_state("idle", "")

    def _attach_recording_audio_branch(self) -> None:
        if self._recording_audio_elements or self._robot_audio_tee is None:
            return
        record_queue = _make("queue", "recording_audio_tap_queue")
        record_queue.set_property("leaky", 2)
        record_queue.set_property("max-size-buffers", 4)
        record_queue.set_property("max-size-bytes", 0)
        record_queue.set_property("max-size-time", 100_000_000)
        record_decoder = _make("opusdec", "recording_audio_tap_decoder")
        record_convert = _make("audioconvert", "recording_audio_tap_convert")
        record_resample = _make("audioresample", "recording_audio_tap_resample")
        record_caps = _make("capsfilter", "recording_audio_tap_caps")
        record_caps.set_property("caps", self._voice_raw_caps())
        record_split = _make("audiobuffersplit", "recording_audio_tap_split")
        record_split.set_property("output-buffer-duration", Gst.Fraction(1, 100))
        record_split.set_property("gapless", True)
        record_sink = _make("appsink", "recording_audio_tap")
        record_sink.set_property("emit-signals", True)
        record_sink.set_property("sync", False)
        record_sink.set_property("max-buffers", 2)
        record_sink.set_property("drop", True)
        record_sink.connect("new-sample", self._forward_recording_audio_sample)
        elements = [
            record_queue,
            record_decoder,
            record_convert,
            record_resample,
            record_caps,
            record_split,
            record_sink,
        ]
        self._add_and_link(elements, sync=False)
        tee_pad = self._robot_audio_tee.request_pad_simple("src_%u")
        sink_pad = record_queue.get_static_pad("sink")
        if (
            tee_pad is None
            or sink_pad is None
            or tee_pad.link(sink_pad) != Gst.PadLinkReturn.OK
        ):
            raise RuntimeError("Failed to link robot audio tee -> recording tap")
        for element in elements:
            if not element.sync_state_with_parent():
                raise RuntimeError(
                    f"Failed to start recording audio element {element.get_name()}"
                )
        self._recording_audio_elements = elements
        self._recording_audio_tee_pad = tee_pad
        self._recording_audio_sink = record_sink

    def _attach_robot_audio_publish_branch(self) -> None:
        if self._robot_audio_publish_elements or self._robot_audio_tee is None:
            return
        publish_queue = _make("queue", "robot_audio_livekit_queue")
        publish_queue.set_property("leaky", 0)
        publish_queue.set_property("max-size-buffers", 20)
        publish_queue.set_property("max-size-bytes", 0)
        publish_queue.set_property("max-size-time", 200_000_000)
        publish_decoder = _make("opusdec", "robot_audio_livekit_decoder")
        publish_convert = _make("audioconvert", "robot_audio_livekit_convert")
        publish_resample = _make("audioresample", "robot_audio_livekit_resample")
        publish_caps = _make("capsfilter", "robot_audio_livekit_caps")
        publish_caps.set_property(
            "caps",
            Gst.Caps.from_string(
                "audio/x-raw,format=S16LE,rate=48000,channels=2,layout=interleaved"
            ),
        )
        publish_split = _make("audiobuffersplit", "robot_audio_livekit_split")
        publish_split.set_property("output-buffer-duration", Gst.Fraction(1, 100))
        publish_split.set_property("gapless", True)
        publish_sink = _make("appsink", "robot_audio_livekit_sink")
        publish_sink.set_property("emit-signals", True)
        # The daemon jitter buffer can release a short burst after startup.
        # Honour the daemon pipeline clock here so the native LiveKit source
        # receives real-time 10 ms frames instead of a burst of decoded PCM.
        publish_sink.set_property("sync", True)
        publish_sink.set_property("max-buffers", 20)
        publish_sink.set_property("drop", False)
        publish_sink.connect("new-sample", self._on_robot_audio_publish_sample)
        elements = [
            publish_queue,
            publish_decoder,
            publish_convert,
            publish_resample,
            publish_caps,
            publish_split,
            publish_sink,
        ]
        # Dynamic branches are synchronised exactly once below.  Calling the
        # helper with its default would synchronise every element twice and
        # unnecessarily lengthen the user-visible listen transition.
        self._add_and_link(elements, sync=False)
        tee_pad = self._robot_audio_tee.request_pad_simple("src_%u")
        sink_pad = publish_queue.get_static_pad("sink")
        if (
            tee_pad is None
            or sink_pad is None
            or tee_pad.link(sink_pad) != Gst.PadLinkReturn.OK
        ):
            raise RuntimeError("Failed to link robot audio tee -> LiveKit native tap")
        for element in elements:
            if not element.sync_state_with_parent():
                raise RuntimeError(
                    f"Failed to start robot audio element {element.get_name()}"
                )
        self._robot_audio_publish_elements = elements
        self._robot_audio_publish_tee_pad = tee_pad
        self._emit_event(
            "bridge.voice",
            {
                "state": "robot_audio_source_ready",
                "transport": self._voice_transport,
                "frameSizeMs": ROBOT_AUDIO_FRAME_SIZE_MS,
            },
        )

    def _detach_audio_branch(
        self,
        elements: list[Gst.Element],
        tee_pad: Gst.Pad | None,
    ) -> None:
        tee = self._robot_audio_tee
        if tee is not None and tee_pad is not None:
            peer = tee_pad.get_peer()
            if peer is not None:
                tee_pad.unlink(peer)
            tee.release_request_pad(tee_pad)
        for element in reversed(elements):
            element.set_state(Gst.State.NULL)
        for element in reversed(elements):
            if element.get_parent() is self.pipeline:
                self.pipeline.remove(element)

    def _detach_robot_audio_publish_branch(self) -> None:
        elements = list(self._robot_audio_publish_elements)
        tee_pad = self._robot_audio_publish_tee_pad
        self._robot_audio_publish_elements = []
        self._robot_audio_publish_tee_pad = None
        self._detach_audio_branch(elements, tee_pad)
        self._clear_robot_audio_publish_queue()

    def _detach_recording_audio_branch(self) -> None:
        elements = list(self._recording_audio_elements)
        tee_pad = self._recording_audio_tee_pad
        self._recording_audio_elements = []
        self._recording_audio_tee_pad = None
        self._recording_audio_sink = None
        self._detach_audio_branch(elements, tee_pad)

    def _acquire_audio_demand(self, reason: str) -> None:
        if reason:
            self._audio_demand_reasons.add(reason)
        self._sync_audio_demands()

    def _release_audio_demand(self, reason: str) -> None:
        self._audio_demand_reasons.discard(reason)
        self._sync_audio_demands()

    def _sync_audio_demands(self) -> None:
        robot_analysis_needed = bool(
            {"desktop_listen", "voice_diagnostics", "echo_probe"}
            & self._audio_demand_reasons
        )
        if robot_analysis_needed:
            if not self._daemon_audio_producer_present:
                raise RuntimeError("robot_audio_unavailable")
            self._attach_robot_audio_publish_branch()
            if (
                "desktop_listen" in self._audio_demand_reasons
                and self._rtc_connected
                and not self._robot_audio_publish_ready
            ):
                self._schedule_robot_audio_publish(True)
            elif "desktop_listen" not in self._audio_demand_reasons:
                self._schedule_robot_audio_publish(False)
        else:
            self._schedule_robot_audio_publish(False)
            self._detach_robot_audio_publish_branch()
        if "recording_robot_audio" in self._audio_demand_reasons:
            if self._daemon_audio_producer_present:
                self._attach_recording_audio_branch()
            else:
                self._emit_event(
                    "bridge.warning",
                    {"warning": "robot_audio_unavailable", "consumer": "recording"},
                    stderr=True,
                )
        elif self._recording_pipeline is None:
            self._detach_recording_audio_branch()
        self._robot_audio_processing_active = bool(
            self._robot_audio_publish_elements or self._recording_audio_elements
        )
        # The RTC gateway is bridge-scoped because it always owns the video
        # publication. Audio branches may come and go without reconnecting it.

    def _schedule_robot_audio_publish(self, enabled: bool) -> None:
        loop = self._rtc_loop
        room = self._rtc_room
        rtc = self._rtc_module
        if loop is None or loop.is_closed() or room is None:
            return
        coroutine = (
            self._publish_robot_audio_track_async(rtc, room)
            if enabled and rtc is not None
            else self._unpublish_robot_audio_track_async(room)
        )
        asyncio.run_coroutine_threadsafe(coroutine, loop)

    def _set_desktop_listen(self, *, enabled: bool, operation_id: str) -> None:
        self._desktop_listen_desired = enabled
        if enabled:
            self._acquire_audio_demand("desktop_listen")
            state = "listening" if self._robot_audio_publish_ready else "starting"
        else:
            self._release_audio_demand("desktop_listen")
            state = "idle"
        self._emit_voice_state(state, operation_id)
        if enabled:
            # Native LiveKit's Windows extension must be imported on the GLib
            # owner thread; importing it from a worker after GStreamer has
            # started can deadlock.  The operationId event above is emitted
            # first, so Edge can acknowledge the user action immediately.
            self._prepare_livekit_rtc_runtime()
            self._start_livekit_rtc_audio_receiver()

    def _start_voice_diagnostics(
        self,
        *,
        operation_id: str,
        session_id: str,
        evidence_path: str,
        capture_audio_evidence: bool,
    ) -> None:
        if not self._daemon_audio_producer_present:
            raise RuntimeError("robot_audio_unavailable")
        if not session_id or not evidence_path:
            raise RuntimeError("voice_diagnostic_evidence_identity_required")
        self._diagnostic_session_id = session_id
        self._diagnostic_evidence_path = evidence_path
        self._capture_audio_evidence = capture_audio_evidence
        self._voice_diagnostics_active = True
        self._voice_phase = "diagnostic_starting"
        # Real PTT evidence compares the operator track with the simultaneous
        # post-XMOS microphone.  Keep that robot analysis tap alive for the
        # diagnostic session even when desktop listening is disabled.
        self._acquire_audio_demand("voice_diagnostics")
        self._setup_daemon_audio_send_chain()
        if not self._daemon_audio_send_ready:
            self._voice_diagnostics_active = False
            self._release_audio_demand("voice_diagnostics")
            raise RuntimeError("daemon_return_audio_unavailable")
        self._emit_voice_state("diagnostic_starting", operation_id)
        self._prepare_livekit_rtc_runtime()
        self._start_livekit_rtc_audio_receiver()

    def _stop_voice_diagnostics(self, *, operation_id: str) -> None:
        if self._echo_probe_active:
            self._echo_probe_active = False
            self._release_audio_demand("echo_probe")
            self._robot_audio_suppressed = True
            self._set_robot_audio_track_muted(True)
        self._voice_diagnostics_active = False
        self._release_audio_demand("voice_diagnostics")
        self._ptt_active = False
        self._ptt_owner = ""
        self._voice_phase = "idle"
        self._flush_operator_audio()
        self._teardown_daemon_audio_send_chain()
        self._robot_audio_suppressed = False
        self._set_robot_audio_track_muted(not self._desktop_listen_desired)
        self._emit_voice_state("idle", operation_id)

    def _start_echo_probe(self, *, operation_id: str) -> None:
        if not self._voice_diagnostics_active or not self._daemon_audio_send_ready:
            raise RuntimeError("voice_diagnostics_not_ready")
        if self._ptt_active or not self._rtc_operator_track_muted:
            raise RuntimeError("operator_microphone_must_be_muted_for_echo_probe")
        if self._echo_probe_active:
            if operation_id == self._echo_probe_operation_id:
                return
            raise RuntimeError("echo_probe_already_active")
        import numpy as np

        sample_rate = 16_000
        silence_head = np.zeros(sample_rate * 2, dtype=np.float32)
        rng = np.random.default_rng(3800)
        shaped = rng.standard_normal(sample_rate * 8).astype(np.float32)
        shaped = np.convolve(
            shaped,
            np.ones(7, dtype=np.float32) / 7.0,
            mode="same",
        ).astype(np.float32)
        shaped *= np.float32(0.063 / max(float(np.sqrt(np.mean(shaped * shaped))), 1e-6))
        fade = min(sample_rate // 10, shaped.size // 2)
        shaped[:fade] *= np.linspace(0.0, 1.0, fade, dtype=np.float32)
        shaped[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
        silence_tail = np.zeros(sample_rate * 3, dtype=np.float32)
        self._echo_probe_signal = np.concatenate(
            (silence_head, shaped, silence_tail),
        )
        self._echo_probe_operation_id = operation_id
        self._echo_probe_frame_index = 0
        self._echo_probe_reference = []
        self._echo_probe_observed = []
        # Keep the post-XMOS daemon audio branch alive for analysis while the
        # LiveKit publication remains muted.  Diagnostics must not depend on
        # desktop listening being enabled.
        self._acquire_audio_demand("echo_probe")
        self._echo_probe_active = True
        self._robot_audio_suppressed = True
        self._set_robot_audio_track_muted(True)
        self._voice_phase = "echo_probe"
        self._emit_event(
            "bridge.echo",
            {
                "state": "running",
                "operationId": operation_id,
                "sessionId": self._diagnostic_session_id,
                "captureAudioEvidence": self._capture_audio_evidence,
                "durationSeconds": 13,
                "robotAudioSuppressed": True,
            },
        )
        GLib.timeout_add(10, self._emit_echo_probe_frame)

    def _emit_echo_probe_frame(self) -> bool:
        if not self._echo_probe_active:
            return False
        import numpy as np

        signal_data = self._echo_probe_signal
        if not isinstance(signal_data, np.ndarray):
            self._finish_echo_probe(error="echo_probe_signal_unavailable")
            return False
        start = self._echo_probe_frame_index * 160
        if start >= signal_data.size:
            self._finish_echo_probe()
            return False
        mono = signal_data[start : start + 160]
        if mono.size < 160:
            mono = np.pad(mono, (0, 160 - mono.size))
        stereo = np.repeat(mono[:, None], 2, axis=1).astype("<f4", copy=False)
        self._echo_probe_reference.extend(float(value) for value in mono)
        self._push_operator_pcm(stereo.tobytes(), diagnostic_probe=True)
        self._echo_probe_frame_index += 1
        return True

    def _finish_echo_probe(self, *, error: str = "") -> None:
        import wave

        import numpy as np

        from windows_edge_backend.echo_metrics import analyze_residual_echo

        operation_id = self._echo_probe_operation_id
        self._echo_probe_active = False
        self._flush_operator_audio()
        reference = np.asarray(self._echo_probe_reference, dtype=np.float32)
        observed = np.asarray(self._echo_probe_observed, dtype=np.float32)
        size = min(reference.size, observed.size)
        metrics = analyze_residual_echo(reference[:size], observed[:size])
        evidence_dir = Path(self._diagnostic_evidence_path)
        evidence_dir.mkdir(parents=True, exist_ok=True)
        audio_files: list[str] = []
        if self._capture_audio_evidence and size:
            for name, samples in (
                ("operator_reference.wav", reference[:size]),
                ("robot_post_aec.wav", observed[:size]),
            ):
                path = evidence_dir / name
                pcm = np.clip(samples, -1.0, 1.0)
                pcm = (pcm * 32767.0).astype("<i2", copy=False)
                with wave.open(str(path), "wb") as writer:
                    writer.setnchannels(1)
                    writer.setsampwidth(2)
                    writer.setframerate(16_000)
                    writer.writeframes(pcm.tobytes())
                audio_files.append(str(path))
        report = {
            "event": "echo_probe_complete" if not error else "echo_probe_fault",
            "timestamp": _utc_now(),
            "sessionId": self._diagnostic_session_id,
            "operationId": operation_id,
            "captureAudioEvidence": self._capture_audio_evidence,
            "audioFiles": audio_files,
            "sampleRate": 16_000,
            "channels": 1,
            "referenceSamples": int(reference.size),
            "observedSamples": int(observed.size),
            "error": error,
            **metrics,
        }
        with (evidence_dir / "events.jsonl").open("a", encoding="utf-8") as stream:
            stream.write(json.dumps(report, separators=(",", ":")) + "\n")
        self._capture_audio_evidence = False
        self._release_audio_demand("echo_probe")
        self._robot_audio_suppressed = False
        self._set_robot_audio_track_muted(not self._desktop_listen_desired)
        self._voice_phase = "diagnostic_ready"
        bridge_report = dict(report)
        result_event = str(bridge_report.pop("event"))
        self._emit_event(
            "bridge.echo",
            {
                "state": "fault" if error else "complete",
                "robotAudioSuppressed": False,
                "evidencePath": str(evidence_dir),
                "resultEvent": result_event,
                **bridge_report,
            },
            stderr=bool(error),
        )

    def _emit_voice_state(self, state: str, operation_id: str) -> None:
        self._emit_event(
            "bridge.voice",
            {
                "state": state,
                "phase": state,
                "operationId": operation_id,
                "pttOperationId": self._ptt_operation_id,
                "generation": self._ptt_generation,
                "transport": self._voice_transport,
                "desktopListenDesired": self._desktop_listen_desired,
                "desktopPlaybackEnabled": (
                    self._desktop_listen_desired
                    and self._robot_audio_publish_ready
                    and not self._robot_audio_suppressed
                ),
                "audioDemandReasons": sorted(self._audio_demand_reasons),
                "robotAudioProcessingActive": self._robot_audio_processing_active,
                "daemonAudioProducerPresent": self._daemon_audio_producer_present,
                "gatewayState": "connected" if self._rtc_connected else "stopped",
                "robotTrackSid": self._robot_audio_track_sid,
                "diagnosticsActive": self._voice_diagnostics_active,
                "duplicateFrames": self._operator_audio_duplicate_frames,
                "outOfOrderFrames": self._operator_audio_out_of_order_frames,
            },
        )

    def _on_robot_audio_publish_sample(
        self,
        sink: GstApp.AppSink,
    ) -> Gst.FlowReturn:
        sample = sink.emit("pull-sample")
        if sample is None:
            return Gst.FlowReturn.OK
        buffer = sample.get_buffer()
        if buffer is None:
            return Gst.FlowReturn.OK
        mapped, map_info = buffer.map(Gst.MapFlags.READ)
        if not mapped:
            return Gst.FlowReturn.OK
        try:
            pcm = bytes(map_info.data)
        finally:
            buffer.unmap(map_info)
        if len(pcm) % (ROBOT_AUDIO_CHANNELS * 2) != 0:
            self._set_voice_gateway_fault(
                "livekit_robot_audio_sample_alignment_invalid",
                detail={
                    "bufferBytes": len(pcm),
                    "sampleFrameBytes": ROBOT_AUDIO_CHANNELS * 2,
                },
            )
            return Gst.FlowReturn.OK
        frames = self._assemble_robot_audio_frames(
            pcm,
            discont=buffer.has_flags(Gst.BufferFlags.DISCONT),
        )
        for frame_pcm in frames:
            self._robot_audio_frames_received += 1
            self._measure_robot_audio_pcm(frame_pcm)
            if (
                not self._robot_audio_publish_ready
                or self._robot_audio_suppressed
                or self._rtc_audio_fault
            ):
                continue
            if not self._capture_robot_audio_frame(frame_pcm):
                break
        return Gst.FlowReturn.OK

    def _capture_robot_audio_frame(self, pcm: bytes) -> bool:
        loop = self._rtc_loop
        rtc = self._rtc_module
        source = self._rtc_audio_source
        if (
            loop is None
            or loop.is_closed()
            or rtc is None
            or source is None
            or not self._robot_audio_publish_ready
        ):
            return True
        future = asyncio.run_coroutine_threadsafe(
            self._capture_robot_audio_frame_async(rtc, source, pcm),
            loop,
        )
        try:
            future.result(timeout=0.25)
            return True
        except concurrent.futures.TimeoutError:
            future.cancel()
            self._robot_audio_publish_overflow_count += 1
            self._set_voice_gateway_fault(
                "voice_clock_overflow",
                detail={
                    "queueDepthFrames": self._robot_audio_source_queue_depth_frames(),
                    "queueOverflowCount": self._robot_audio_publish_overflow_count,
                },
            )
        except Exception as exc:  # noqa: BLE001 - native RTC boundary
            self._set_voice_gateway_fault(
                "livekit_robot_audio_publish_failed",
                detail={"error": str(exc)},
            )
        return False

    def _robot_audio_source_queue_depth_frames(self) -> int:
        source = self._rtc_audio_source
        if source is None:
            return 0
        try:
            return max(
                0,
                math.ceil(
                    float(source.queued_duration)
                    * 1000
                    / ROBOT_AUDIO_FRAME_SIZE_MS
                ),
            )
        except Exception:
            return 0

    def _assemble_robot_audio_frames(
        self,
        pcm: bytes,
        *,
        discont: bool,
    ) -> list[bytes]:
        frames: list[bytes] = []
        with self._robot_audio_frame_lock:
            if discont:
                self._robot_audio_frame_buffer.clear()
            self._robot_audio_frame_buffer.extend(pcm)
            while len(self._robot_audio_frame_buffer) >= ROBOT_AUDIO_FRAME_BYTES:
                frames.append(
                    bytes(self._robot_audio_frame_buffer[:ROBOT_AUDIO_FRAME_BYTES])
                )
                del self._robot_audio_frame_buffer[:ROBOT_AUDIO_FRAME_BYTES]
        return frames

    def _measure_robot_audio_pcm(self, pcm: bytes) -> None:
        values = memoryview(pcm).cast("h")
        if not values:
            return
        peak_sample = max((abs(int(value)) for value in values), default=0)
        self._robot_audio_peak = max(self._robot_audio_peak, peak_sample / 32768.0)
        self._robot_audio_square_sum += sum(
            (int(value) / 32768.0) ** 2 for value in values
        )
        self._robot_audio_clipped_samples += sum(
            1 for value in values if abs(int(value)) >= 32767
        )
        self._robot_audio_total_samples += len(values)
        if self._echo_probe_active:
            # The daemon publishes 48 kHz stereo while the controlled far-end
            # reference is 16 kHz mono.  Take every third stereo frame and
            # average channels so both diagnostic streams share one clock.
            self._echo_probe_observed.extend(
                (int(values[index]) + int(values[index + 1])) / 65536.0
                for index in range(0, len(values) - 1, 6)
            )
        if self._ptt_active and len(self._ptt_robot_observed) < 15 * 16_000:
            remaining = 15 * 16_000 - len(self._ptt_robot_observed)
            for index in range(0, len(values) - 1, 6):
                if remaining <= 0:
                    break
                self._ptt_robot_observed.append(
                    (int(values[index]) + int(values[index + 1])) / 65536.0
                )
                remaining -= 1
        # Exact adjacent duplicates above the silence floor indicate a frame
        # was replayed in the transport path.  Silence is intentionally
        # excluded because identical zero frames are valid and common.
        if peak_sample >= 256:
            frame_hash = hashlib.blake2s(pcm, digest_size=8).hexdigest()
            if frame_hash == self._robot_audio_last_non_silent_hash:
                self._robot_audio_duplicate_frames += 1
                self._robot_audio_consecutive_duplicate_frames += 1
                self._robot_audio_max_consecutive_duplicate_frames = max(
                    self._robot_audio_max_consecutive_duplicate_frames,
                    self._robot_audio_consecutive_duplicate_frames,
                )
            else:
                self._robot_audio_consecutive_duplicate_frames = 0
            self._robot_audio_last_non_silent_hash = frame_hash

    def _clear_robot_audio_publish_queue(self) -> None:
        with self._robot_audio_frame_lock:
            self._robot_audio_frame_buffer.clear()

    def _set_voice_gateway_fault(
        self,
        code: str,
        *,
        detail: dict[str, object] | None = None,
    ) -> None:
        if self._rtc_audio_fault:
            return
        self._rtc_audio_fault = code
        self._robot_audio_publish_ready = False
        self._ptt_active = False
        self._clear_robot_audio_publish_queue()
        self._flush_operator_audio()
        self._emit_event(
            "bridge.voice",
            {
                "state": "faulted",
                "phase": "faulted",
                "reason": code,
                "transport": self._voice_transport,
                "operatorGateOpen": False,
                **(detail or {}),
            },
            stderr=True,
        )

    def _on_daemon_pad_added(self, _source: Gst.Element, pad: Gst.Pad) -> None:
        caps_text = _pad_caps_text(pad)
        self._emit_event(
            "bridge.pad",
            {"name": pad.get_name(), "caps": caps_text},
        )
        try:
            if _is_video_pad(pad):
                if self._video_linked:
                    self._link_fakesink(pad, "extra_daemon_video_drop")
                    return
                self._set_phase("daemon_h264_pad")
                self._link_daemon_h264_video_pad(pad)
                self._video_linked = True
                return
            if _is_audio_pad(pad):
                if self._robot_audio_linked:
                    self._link_fakesink(pad, "extra_daemon_audio_drop")
                    return
                self._link_daemon_audio_to_livekit(pad)
                self._robot_audio_linked = True
                self._set_phase("daemon_audio_pad")
                self._sync_audio_demands()
                return
            self._link_fakesink(pad, "daemon_non_video_drop")
        except Exception as exc:  # noqa: BLE001 - GObject callback boundary
            self.failed = True
            self._last_error = f"Failed to link daemon pad {pad.get_name()}: {exc}"
            self._emit_event(
                "bridge.error",
                {
                    "source": self.source,
                    "failureCode": "edge_daemon_pad_link_failed",
                    "pad": pad.get_name(),
                    "caps": caps_text,
                    "error": self._last_error,
                },
                stderr=True,
            )
            GLib.idle_add(self._stop_from_idle)

    def _link_daemon_h264_video_pad(self, pad: Gst.Pad) -> None:
        queue = _make("queue", None)
        encoded_caps = _make("capsfilter", "daemon_h264_caps")
        parser = _make("h264parse", "daemon_h264_parser")
        decoder = _make("avdec_h264", "daemon_h264_decoder")
        convert = _make("videoconvert", None)
        scale = _make("videoscale", None)
        rate = _make("videorate", None)
        caps = _make("capsfilter", None)
        tee = _make("tee", "video_tee")
        encoded_caps.set_property("caps", Gst.Caps.from_string("video/x-h264"))
        caps.set_property("caps", self._raw_caps())
        main_elements = [
            queue,
            encoded_caps,
            parser,
            decoder,
            convert,
            scale,
            rate,
            caps,
            tee,
        ]
        self._add_and_link(main_elements)
        _link_pad_to_element(pad, queue)
        input_src = encoded_caps.get_static_pad("src")
        if input_src is not None:
            input_src.add_probe(
                Gst.PadProbeType.EVENT_DOWNSTREAM,
                self._capture_caps_probe,
                "input",
            )
        parsed_src = parser.get_static_pad("src")
        if parsed_src is not None:
            parsed_src.add_probe(
                Gst.PadProbeType.EVENT_DOWNSTREAM,
                self._capture_caps_probe,
                "parsed_h264",
            )
        decoded_src = caps.get_static_pad("src")
        if decoded_src is not None:
            decoded_src.add_probe(
                Gst.PadProbeType.EVENT_DOWNSTREAM,
                self._capture_caps_probe,
                "output",
            )
            decoded_src.add_probe(
                Gst.PadProbeType.BUFFER,
                self._count_decoded_frame_probe,
            )
            decoded_src.add_probe(
                Gst.PadProbeType.BUFFER,
                self._validate_and_count_frame_probe,
            )
        self._link_latest_frame_branch(tee)
        self._link_recording_video_tap(tee)
        self._link_live_branch(tee)

    def _link_live_branch(self, tee: Gst.Element) -> None:
        live_queue = _make("queue", "native_video_queue")
        convert = _make("videoconvert", "native_video_convert")
        raw_caps = _make("capsfilter", "native_video_caps")
        sink = _make("appsink", "native_video_sink")
        raw_caps.set_property("caps", self._i420_caps())
        live_queue.set_property("leaky", 2)
        live_queue.set_property("max-size-buffers", 1)
        live_queue.set_property("max-size-bytes", 0)
        live_queue.set_property("max-size-time", 0)
        sink.set_property("emit-signals", True)
        sink.set_property("sync", False)
        sink.set_property("max-buffers", 1)
        sink.set_property("drop", True)
        sink.connect("new-sample", self._forward_native_video_sample)
        self._add_and_link([live_queue, convert, raw_caps, sink])
        if not tee.link(live_queue):
            raise RuntimeError("Failed to link video tee -> live branch")
        src_pad = raw_caps.get_static_pad("src")
        if src_pad is not None:
            src_pad.add_probe(
                Gst.PadProbeType.EVENT_DOWNSTREAM,
                self._capture_caps_probe,
                "output",
            )
            src_pad.add_probe(
                Gst.PadProbeType.BUFFER,
                self._validate_and_count_frame_probe,
            )
        self._publisher_encoder = "livekit-native-h264"

    def _forward_native_video_sample(self, sink: GstApp.AppSink) -> Gst.FlowReturn:
        sample = sink.emit("pull-sample")
        if sample is None:
            return Gst.FlowReturn.OK
        buffer = sample.get_buffer()
        if buffer is None:
            return Gst.FlowReturn.OK
        self._publisher_input_frames += 1
        mapped, map_info = buffer.map(Gst.MapFlags.READ)
        if not mapped:
            self._publisher_dropped_frames += 1
            return Gst.FlowReturn.OK
        try:
            payload = bytes(map_info.data)
        finally:
            buffer.unmap(map_info)
        expected = self.width * self.height * 3 // 2
        if len(payload) != expected:
            self._publisher_dropped_frames += 1
            self._last_error = (
                f"Native LiveKit I420 frame size mismatch: {len(payload)} != {expected}"
            )
            return Gst.FlowReturn.OK
        loop = self._rtc_loop
        if loop is None or loop.is_closed() or not self._rtc_connected:
            self._publisher_dropped_frames += 1
            return Gst.FlowReturn.OK
        timestamp_us = int(time.monotonic_ns() // 1_000)
        loop.call_soon_threadsafe(
            self._enqueue_native_video_frame,
            payload,
            timestamp_us,
        )
        return Gst.FlowReturn.OK

    def _link_latest_frame_branch(self, tee: Gst.Element) -> None:
        frame_queue = _make("queue", None)
        frame_rate = _make("videorate", None)
        frame_caps = _make("capsfilter", None)
        jpeg = _make("jpegenc", None)
        appsink = _make("appsink", "latest_frame_sink")
        frame_queue.set_property("leaky", 2)
        frame_queue.set_property("max-size-buffers", 1)
        frame_queue.set_property("max-size-bytes", 0)
        frame_queue.set_property("max-size-time", 0)
        frame_rate.set_property("drop-only", True)
        frame_caps.set_property("caps", Gst.Caps.from_string("video/x-raw,framerate=1/1"))
        jpeg.set_property("quality", 85)
        appsink.set_property("emit-signals", True)
        appsink.set_property("sync", False)
        appsink.set_property("max-buffers", 1)
        appsink.set_property("drop", True)
        appsink.connect("new-sample", self._write_latest_frame_sample)
        self._add_and_link([frame_queue, frame_rate, frame_caps, jpeg, appsink])
        if not tee.link(frame_queue):
            raise RuntimeError("Failed to link video tee -> latest-frame branch")

    def _link_recording_video_tap(self, tee: Gst.Element) -> None:
        queue = _make("queue", "recording_video_tap_queue")
        queue.set_property("leaky", 2)
        queue.set_property("max-size-buffers", 2)
        queue.set_property("max-size-bytes", 0)
        queue.set_property("max-size-time", 100_000_000)
        convert = _make("videoconvert", "recording_video_tap_convert")
        caps = _make("capsfilter", "recording_video_tap_caps")
        caps.set_property("caps", self._i420_caps())
        sink = _make("appsink", "recording_video_tap")
        sink.set_property("emit-signals", True)
        sink.set_property("sync", False)
        sink.set_property("max-buffers", 1)
        sink.set_property("drop", True)
        sink.connect("new-sample", self._forward_recording_video_sample)
        self._add_and_link([queue, convert, caps, sink])
        if not tee.link(queue):
            raise RuntimeError("Failed to link video tee -> recording tap")
        self._recording_video_sink = sink

    def _start_recording_pipeline(self, *, operation_id: str, output_path: Path) -> None:
        with self._recording_lock:
            if self._recording_pipeline is not None:
                raise RuntimeError("recording is already running")
            if not str(output_path):
                raise RuntimeError("recording output path is required")
            if not output_path.is_absolute():
                output_path = output_path.resolve()
            output_path.parent.mkdir(parents=True, exist_ok=True)
            output_path.unlink(missing_ok=True)
            pipeline = Gst.Pipeline.new(f"reachy-recording-{operation_id or os.getpid()}")
            video_src = _make("appsrc", "recording_video_src")
            video_src.set_property("format", Gst.Format.TIME)
            video_src.set_property("is-live", True)
            video_src.set_property("do-timestamp", True)
            video_src.set_property("block", False)
            video_src.set_property("caps", self._i420_caps())
            video_queue = _make("queue", None)
            video_queue.set_property("leaky", 2)
            video_queue.set_property("max-size-time", 250_000_000)
            encoder = _make("x264enc", "recording_h264_encoder")
            _set_if_present(encoder, "tune", 4)  # zerolatency
            _set_if_present(encoder, "speed-preset", 1)  # ultrafast
            _set_if_present(encoder, "bitrate", _int_env("REACHY_EDGE_RECORDING_BITRATE_KBPS", 4_000))
            _set_if_present(encoder, "key-int-max", max(1, self.fps))
            _set_if_present(encoder, "bframes", 0)
            video_parse = _make("h264parse", "recording_h264_parse")
            _set_if_present(video_parse, "config-interval", -1)

            audio_src = _make("appsrc", "recording_audio_src")
            audio_src.set_property("format", Gst.Format.TIME)
            audio_src.set_property("is-live", True)
            audio_src.set_property("do-timestamp", False)
            audio_src.set_property("block", False)
            audio_src.set_property("caps", self._voice_raw_caps())
            audio_queue = _make("queue", None)
            audio_queue.set_property("leaky", 2)
            audio_queue.set_property("max-size-time", 250_000_000)
            audio_convert = _make("audioconvert", None)
            audio_resample = _make("audioresample", None)
            audio_caps = _make("capsfilter", "recording_aac_caps")
            audio_caps.set_property(
                "caps",
                Gst.Caps.from_string("audio/x-raw,format=F32LE,rate=48000,channels=2"),
            )
            audio_encoder = _make("avenc_aac", "recording_aac_encoder")
            _set_if_present(audio_encoder, "bitrate", 128_000)
            audio_parse = _make("aacparse", "recording_aac_parse")

            mux = _make("splitmuxsink", "recording_mux")
            mux.set_property("location", str(output_path))
            _set_if_present(mux, "muxer-factory", "mp4mux")
            _set_if_present(mux, "async-finalize", False)
            _set_if_present(mux, "max-size-time", 0)
            _set_if_present(mux, "max-size-bytes", 0)

            elements = [
                video_src,
                video_queue,
                encoder,
                video_parse,
                audio_src,
                audio_queue,
                audio_convert,
                audio_resample,
                audio_caps,
                audio_encoder,
                audio_parse,
                mux,
            ]
            for element in elements:
                pipeline.add(element)
            for left, right in zip(
                [video_src, video_queue, encoder],
                [video_queue, encoder, video_parse],
            ):
                if not left.link(right):
                    raise RuntimeError(f"Failed to link recording video {left.get_name()} -> {right.get_name()}")
            for left, right in zip(
                [audio_src, audio_queue, audio_convert, audio_resample, audio_caps, audio_encoder],
                [audio_queue, audio_convert, audio_resample, audio_caps, audio_encoder, audio_parse],
            ):
                if not left.link(right):
                    raise RuntimeError(f"Failed to link recording audio {left.get_name()} -> {right.get_name()}")
            self._link_to_mux_request_pad(video_parse, mux, "video")
            self._link_to_mux_request_pad(audio_parse, mux, "audio_%u")
            encoded_video_pad = video_parse.get_static_pad("src")
            if encoded_video_pad is None:
                raise RuntimeError("recording H.264 parser has no source pad")
            encoded_video_pad.add_probe(
                Gst.PadProbeType.BUFFER,
                self._on_recording_encoded_video,
            )

            bus = pipeline.get_bus()
            bus.add_signal_watch()
            bus.connect("message", self._on_recording_bus_message)
            self._recording_pipeline = pipeline
            self._recording_video_appsrc = video_src
            self._recording_audio_appsrc = audio_src
            self._recording_operation_id = operation_id
            self._recording_path = str(output_path)
            self._recording_state = "starting"
            self._recording_started_monotonic = time.monotonic()
            self._recording_started_at = _utc_now()
            self._recording_first_sample_at = ""
            self._recording_start_latency_ms = 0
            self._recording_video_frames = 0
            self._recording_audio_packets = 0
            self._recording_audio_next_pts = None
            self._acquire_audio_demand("recording_robot_audio")
            result = pipeline.set_state(Gst.State.PLAYING)
            if result == Gst.StateChangeReturn.FAILURE:
                self._stop_recording_pipeline(emit_complete=False)
                raise RuntimeError("recording pipeline failed to enter PLAYING")
            self._emit_recording_event("starting")

    def _link_to_mux_request_pad(
        self,
        source: Gst.Element,
        mux: Gst.Element,
        template_name: str,
    ) -> None:
        template = mux.get_pad_template(template_name)
        if template is None:
            raise RuntimeError(f"splitmuxsink does not expose {template_name}")
        sink_pad = mux.request_pad(template, None, None)
        src_pad = source.get_static_pad("src")
        if sink_pad is None or src_pad is None or src_pad.link(sink_pad) != Gst.PadLinkReturn.OK:
            raise RuntimeError(f"Could not link recording source to {template_name}")

    def _forward_recording_video_sample(self, sink: GstApp.AppSink) -> Gst.FlowReturn:
        sample = sink.emit("pull-sample")
        if sample is None:
            return Gst.FlowReturn.OK
        buffer = sample.get_buffer()
        if buffer is None:
            return Gst.FlowReturn.OK
        appsrc = self._recording_video_appsrc
        if appsrc is not None and self._recording_state in {"starting", "recording"}:
            copied = buffer.copy_deep()
            copied.pts = Gst.CLOCK_TIME_NONE
            copied.dts = Gst.CLOCK_TIME_NONE
            appsrc.emit("push-buffer", copied)
            self._recording_video_frames += 1
        # Never propagate a separate publisher/recorder flow failure back into
        # the daemon receive pipeline.
        return Gst.FlowReturn.OK

    def _on_recording_encoded_video(
        self,
        _pad: Gst.Pad,
        _info: Gst.PadProbeInfo,
    ) -> Gst.PadProbeReturn:
        with self._recording_lock:
            if self._recording_state == "starting":
                self._recording_state = "recording"
                self._recording_first_sample_at = _utc_now()
                self._recording_start_latency_ms = int(
                    (time.monotonic() - self._recording_started_monotonic) * 1000
                )
                self._emit_recording_event("recording")
        return Gst.PadProbeReturn.OK

    def _forward_recording_audio_sample(self, sink: GstApp.AppSink) -> Gst.FlowReturn:
        sample = sink.emit("pull-sample")
        if sample is None:
            return Gst.FlowReturn.OK
        buffer = sample.get_buffer()
        if buffer is None:
            return Gst.FlowReturn.OK
        appsrc = self._recording_audio_appsrc
        if appsrc is not None and self._recording_state in {"starting", "recording"}:
            copied = buffer.copy_deep()
            duration = ROBOT_AUDIO_FRAME_SIZE_MS * Gst.MSECOND
            if self._recording_audio_next_pts is None:
                pipeline = self._recording_pipeline
                running_time = 0
                if pipeline is not None:
                    clock = pipeline.get_pipeline_clock()
                    base_time = pipeline.get_base_time()
                    if clock is not None and base_time != Gst.CLOCK_TIME_NONE:
                        running_time = max(0, int(clock.get_time() - base_time))
                self._recording_audio_next_pts = running_time
                copied.set_flags(Gst.BufferFlags.DISCONT)
            copied.pts = self._recording_audio_next_pts
            copied.dts = self._recording_audio_next_pts
            copied.duration = duration
            self._recording_audio_next_pts += duration
            appsrc.emit("push-buffer", copied)
            self._recording_audio_packets += 1
        return Gst.FlowReturn.OK

    def _begin_recording_finalize(self, *, operation_id: str) -> None:
        if self._recording_pipeline is None:
            self._emit_recording_event("idle", operation_id=operation_id)
            return
        self._recording_operation_id = operation_id or self._recording_operation_id
        self._recording_state = "finalizing"
        self._emit_recording_event("finalizing")
        if self._recording_video_appsrc is not None:
            self._recording_video_appsrc.emit("end-of-stream")
        if self._recording_audio_appsrc is not None:
            self._recording_audio_appsrc.emit("end-of-stream")

    def _on_recording_bus_message(self, _bus: Gst.Bus, message: Gst.Message) -> bool:
        if message.type == Gst.MessageType.ERROR:
            err, debug = message.parse_error()
            self._recording_state = "faulted"
            self._emit_recording_event(
                "faulted",
                error=f"{message.src.get_name()}: {err}",
                debug=debug or "",
            )
            self._stop_recording_pipeline(emit_complete=False)
        elif message.type == Gst.MessageType.EOS:
            self._stop_recording_pipeline(emit_complete=True)
        return True

    def _stop_recording_pipeline(self, *, emit_complete: bool) -> None:
        with self._recording_lock:
            pipeline = self._recording_pipeline
            if pipeline is None:
                return
            pipeline.set_state(Gst.State.NULL)
            self._recording_pipeline = None
            self._recording_video_appsrc = None
            self._recording_audio_appsrc = None
            self._recording_audio_next_pts = None
            if emit_complete:
                self._recording_state = "complete"
                self._emit_recording_event("complete", finalized_at=_utc_now())
            self._release_audio_demand("recording_robot_audio")

    def _emit_recording_event(
        self,
        state: str,
        *,
        operation_id: str | None = None,
        finalized_at: str = "",
        error: str = "",
        debug: str = "",
    ) -> None:
        path = Path(self._recording_path) if self._recording_path else None
        self._emit_event(
            "bridge.recording",
            {
                "state": state,
                "operationId": operation_id or self._recording_operation_id,
                "path": self._recording_path,
                "startedAt": self._recording_started_at,
                "firstSampleAt": self._recording_first_sample_at,
                "finalizedAt": finalized_at,
                "startLatencyMs": self._recording_start_latency_ms,
                "sizeBytes": path.stat().st_size if path is not None and path.exists() else 0,
                "videoFrames": self._recording_video_frames,
                "audioPackets": self._recording_audio_packets,
                "videoCodec": "h264",
                "audioCodec": "aac" if self._recording_audio_packets else "none",
                "error": error,
                "debug": debug,
            },
            stderr=bool(error),
        )

    def _write_latest_frame_sample(self, sink: GstApp.AppSink) -> Gst.FlowReturn:
        sample = sink.emit("pull-sample")
        if sample is None:
            return Gst.FlowReturn.OK
        buffer = sample.get_buffer()
        if buffer is None:
            return Gst.FlowReturn.OK
        mapped, map_info = buffer.map(Gst.MapFlags.READ)
        if not mapped:
            self._latest_frame_error = "edge_latest_frame_map_failed"
            return Gst.FlowReturn.OK
        try:
            payload = bytes(map_info.data)
        finally:
            buffer.unmap(map_info)

        try:
            self._latest_frame_temp_path.write_bytes(payload)
            for attempt in range(5):
                try:
                    os.replace(self._latest_frame_temp_path, self.latest_frame_path)
                    break
                except PermissionError:
                    if attempt == 4:
                        raise
                    time.sleep(0.02)
            self._latest_frame_write_at = _utc_now()
            self._latest_frame_error = ""
        except OSError as exc:
            self._latest_frame_error = f"edge_latest_frame_write_failed: {exc}"
        return Gst.FlowReturn.OK

    def _link_fakesink(self, pad: Gst.Pad, name: str) -> None:
        queue = _make("queue", None)
        fake = _make("fakesink", name)
        fake.set_property("sync", False)
        self._add_and_link([queue, fake])
        _link_pad_to_element(pad, queue)

    def _add_and_link(
        self,
        elements: list[Gst.Element],
        *,
        sync: bool = True,
    ) -> None:
        for element in elements:
            self.pipeline.add(element)
        for left, right in zip(elements, elements[1:]):
            if not left.link(right):
                raise RuntimeError(f"Failed to link {left.get_name()} -> {right.get_name()}")
        if sync:
            for element in elements:
                element.sync_state_with_parent()

    def _link_to_request_pad(
        self,
        source: Gst.Element,
        sink: Gst.Element,
        template_name: str,
    ) -> None:
        template = sink.get_pad_template(template_name)
        if template is None:
            raise RuntimeError(f"Missing sink pad template {template_name}")
        sink_pad = sink.request_pad(template, None, None)
        if sink_pad is None:
            raise RuntimeError(f"Could not request sink pad {template_name}")
        src_pad = source.get_static_pad("src")
        if src_pad is None or src_pad.link(sink_pad) != Gst.PadLinkReturn.OK:
            raise RuntimeError(f"Could not link {source.get_name()} to {template_name}")

    def _capture_caps_probe(
        self,
        _pad: Gst.Pad,
        info: Gst.PadProbeInfo,
        direction: str,
    ) -> Gst.PadProbeReturn:
        event = info.get_event()
        if event is None or event.type != Gst.EventType.CAPS:
            return Gst.PadProbeReturn.OK
        caps = event.parse_caps().to_string()
        if direction == "input":
            self._input_caps = caps
        elif direction == "parsed_h264":
            self._parsed_h264_caps = caps
        else:
            self._output_caps = caps
            self._set_phase("decoded_i420")
        return Gst.PadProbeReturn.OK

    def _validate_and_count_frame_probe(
        self,
        pad: Gst.Pad,
        info: Gst.PadProbeInfo,
    ) -> Gst.PadProbeReturn:
        if self._content_state != "healthy":
            if not self._validate_startup_content(pad, info):
                return Gst.PadProbeReturn.DROP
        self.frames += 1
        self._last_frame_at = _utc_now()
        return Gst.PadProbeReturn.OK

    def _count_decoded_frame_probe(
        self,
        _pad: Gst.Pad,
        _info: Gst.PadProbeInfo,
    ) -> Gst.PadProbeReturn:
        self._decoded_frames += 1
        if not self._first_decoded_frame_at:
            self._first_decoded_frame_at = _utc_now()
            GLib.idle_add(self._start_livekit_after_first_frame)
        return Gst.PadProbeReturn.OK

    def _start_livekit_after_first_frame(self) -> bool:
        if self._stopping or self.failed:
            return False
        try:
            self._start_livekit_rtc_audio_receiver()
        except Exception as exc:  # noqa: BLE001 - GLib callback boundary
            self.failed = True
            self._last_error = f"LiveKit publisher initialization failed: {exc}"
            self._emit_event(
                "bridge.error",
                {
                    "source": self.source,
                    "publisherTransport": "livekit_native",
                    "failureCode": "edge_native_video_publish_failed",
                    "error": self._last_error,
                },
                stderr=True,
            )
            GLib.idle_add(self._stop_from_idle)
        return False

    def _validate_startup_content(
        self,
        pad: Gst.Pad,
        info: Gst.PadProbeInfo,
    ) -> bool:
        if self._content_state == "invalid":
            return False
        if self.source != "daemon":
            self._content_state = "healthy"
            return True
        self._content_examined_frames += 1
        if self._content_examined_frames % 5 == 1:
            buffer = info.get_buffer()
            caps = pad.get_current_caps()
            if buffer is not None and caps is not None:
                self._luma_range = _sample_i420_luma_range(buffer, caps)
                if self._luma_range >= 8:
                    self._content_valid_samples += 1
                else:
                    self._content_valid_samples = 0
        if self._content_valid_samples >= 3:
            self._content_state = "healthy"
            self._set_phase("content_validated")
            self._emit_event(
                "bridge.content_ready",
                {
                    "source": self.source,
                    "decoder": self._decoder,
                    "lumaRange": self._luma_range,
                },
            )
            self._set_phase("publishing")
            return True
        if self._content_examined_frames >= 75:
            self.failed = True
            self._content_state = "invalid"
            self._last_error = (
                "edge_media_invalid_uniform_frame: decoded daemon video "
                "remained spatially uniform"
            )
            self._emit_event(
                "bridge.error",
                {
                    "source": self.source,
                    "error": self._last_error,
                    "decoder": self._decoder,
                    "lumaRange": self._luma_range,
                },
                stderr=True,
            )
            GLib.idle_add(self._stop_from_idle)
        return False

    def _stop_from_idle(self) -> bool:
        self.stop()
        return False

    def _emit_metrics(self) -> bool:
        now = time.monotonic()
        elapsed = max(0.001, now - self._last_metrics_time)
        fps = round((self.frames - self._last_frames) / elapsed, 2)
        decoded_fps = round(
            (self._decoded_frames - self._last_decoded_frames) / elapsed,
            2,
        )
        self._last_frames = self.frames
        self._last_decoded_frames = self._decoded_frames
        self._decoded_fps = decoded_fps
        self._last_metrics_time = now
        self._rtc_frames_per_second = round(
            (self._rtc_frames_received - self._rtc_last_frames_received) / elapsed,
            2,
        )
        self._rtc_last_frames_received = self._rtc_frames_received
        self._robot_audio_publish_fps = round(
            (
                self._robot_audio_frames_published
                - self._robot_audio_last_frames_published
            )
            / elapsed,
            2,
        )
        self._robot_audio_last_frames_published = self._robot_audio_frames_published
        voice_state = (
            "faulted"
            if self._rtc_audio_fault
            else "draining"
            if self._voice_phase == "draining"
            else "suspended"
            if self._voice_phase == "suspended"
            else "active"
            if self._ptt_active
            else "listening"
            if self._desktop_listen_desired and self._robot_audio_publish_ready
            else "diagnostic_ready"
            if self._voice_diagnostics_active and self._daemon_audio_send_ready
            else "idle"
        )
        robot_clipped_ratio = (
            self._robot_audio_clipped_samples / self._robot_audio_total_samples
            if self._robot_audio_total_samples
            else 0.0
        )
        robot_rms = (
            math.sqrt(self._robot_audio_square_sum / self._robot_audio_total_samples)
            if self._robot_audio_total_samples
            else 0.0
        )
        publisher_state = (
            "publishing"
            if self._rtc_connected and self._rtc_video_track_sid
            else "connecting"
            if self._rtc_thread is not None
            else "stopped"
        )
        publisher_pending_state = "none"
        self._emit_event(
            "bridge.voice",
            {
                "state": voice_state,
                "phase": (
                    self._voice_phase
                    if self._voice_phase in {"active", "draining", "suspended"}
                    else voice_state
                ),
                "pttOperationId": self._ptt_operation_id,
                "generation": self._ptt_generation,
                "owner": self._ptt_owner,
                "operatorIdentity": self.operator_identity,
                "transport": self._voice_transport,
                "robotAudioLive": (
                    self._daemon_audio_producer_present
                    and self._robot_audio_publish_ready
                ),
                "operatorAudioLive": self._operator_audio_linked,
                "returnAudioReady": self._daemon_audio_send_ready,
                "operatorGateOpen": self._ptt_active,
                "gateOpen": self._ptt_active,
                "robotAudioSuppressed": self._robot_audio_suppressed,
                "audioSuppressedReason": self._audio_suspend_reason,
                "receivePath": self._rtc_receive_path,
                "gatewayParticipantSid": self._gateway_participant_sid,
                "robotTrackSid": self._robot_audio_track_sid,
                "rtcConnected": self._rtc_connected,
                "operatorParticipantReady": self._rtc_participant_ready,
                "participantSid": self._rtc_participant_sid,
                "trackSid": self._rtc_track_sid,
                "operatorParticipantSid": self._rtc_participant_sid,
                "operatorTrackSid": self._rtc_track_sid,
                "microphoneMuted": self._rtc_operator_track_muted,
                "rtcFramesPerSecond": self._rtc_frames_per_second,
                "receiveFramesPerSecond": self._rtc_frames_per_second,
                "publishFramesPerSecond": self._robot_audio_publish_fps,
                "frameSizeMs": self._rtc_frame_size_ms,
                "queueDepthFrames": self._operator_audio_queue_depth_frames(),
                "queueOverflowCount": self._rtc_queue_overflow_count,
                "underrunCount": self._rtc_underrun_count,
                "captureProcessingRequested": self._voice_diagnostics_active,
                "desktopListenDesired": self._desktop_listen_desired,
                "desktopPlaybackEnabled": (
                    self._desktop_listen_desired
                    and self._robot_audio_publish_ready
                    and not self._robot_audio_suppressed
                ),
                "audioDemandReasons": sorted(self._audio_demand_reasons),
                "robotAudioProcessingActive": self._robot_audio_processing_active,
                "daemonAudioProducerPresent": self._daemon_audio_producer_present,
                "gatewayState": "connected" if self._rtc_connected else "stopped",
                "diagnosticsActive": self._voice_diagnostics_active,
                "utteranceId": self._operator_audio_utterance_id,
                "frameSequence": self._operator_audio_sequence,
                "lastFrameHash": self._operator_audio_last_hash,
                "duplicateFrames": self._operator_audio_duplicate_frames,
                "outOfOrderFrames": self._operator_audio_out_of_order_frames,
                "rtcFramesReceived": self._ptt_rtc_frames_received,
                "pushAttempts": self._ptt_push_attempts,
                "rtpPackets": self._ptt_rtp_packets,
                "consumerCount": len(self._rtc_audio_consumer_sids),
                "duplicateSubscriptionEvents": (
                    self._rtc_duplicate_subscription_events
                ),
                "pttEcho": dict(self._ptt_echo_report),
                "feedbackGuard": dict(self._operator_feedback_guard_report),
                "lastPacketAt": self._operator_audio_last_packet_at,
                "lastForwardedAt": self._operator_audio_last_packet_at,
                "forwardedFrames": self._operator_audio_forwarded_packets,
                "lastDiscontinuityAt": self._operator_audio_last_discontinuity_at,
                "fault": self._rtc_audio_fault,
            },
        )
        self._emit_event(
            "bridge.stats",
            {
                "source": self.source,
                "publisherTransport": "livekit_native",
                "frames": self.frames,
                "fps": fps,
                "decodedFrames": self._decoded_frames,
                "decodedFps": decoded_fps,
                "lastFrameAt": self._last_frame_at,
                "latestFramePath": str(self.latest_frame_path),
                "error": self._last_error,
                "decoder": self._decoder,
                "publisherEncoder": self._publisher_encoder,
                "publisherState": publisher_state,
                "publisherPendingState": publisher_pending_state,
                "publisherEncodedFrames": self._publisher_published_frames,
                "publisherRtpPackets": self._publisher_published_frames,
                "publisherInputFrames": self._publisher_input_frames,
                "publisherPublishedFrames": self._publisher_published_frames,
                "publisherDroppedFrames": self._publisher_dropped_frames,
                "publisherQueueDepth": (
                    self._rtc_video_queue.qsize()
                    if self._rtc_video_queue is not None
                    else 0
                ),
                "participantSid": self._gateway_participant_sid,
                "videoTrackSid": self._rtc_video_track_sid,
                "firstPublishedAt": self._livekit_track_published_at,
                "lastPublishedAt": self._publisher_last_published_at,
                "inputCaps": self._input_caps,
                "parsedH264Caps": self._parsed_h264_caps,
                "outputCaps": self._output_caps,
                "contentState": self._content_state,
                "lumaRange": self._luma_range,
                "latestFrameWriteAt": self._latest_frame_write_at,
                "latestFrameError": self._latest_frame_error,
                "firstDecodedFrameAt": self._first_decoded_frame_at,
                "liveKitTrackPublishedAt": self._livekit_track_published_at,
                "recording": {
                    "state": self._recording_state,
                    "operationId": self._recording_operation_id,
                    "path": self._recording_path,
                    "startedAt": self._recording_started_at,
                    "firstSampleAt": self._recording_first_sample_at,
                    "videoFrames": self._recording_video_frames,
                    "audioPackets": self._recording_audio_packets,
                },
                "ice": {
                    "policy": self.daemon_ice_policy,
                    "localAddress": self.daemon_ice_local_address,
                    "localCandidates": list(self._daemon_ice_local_candidates),
                    "gatheringState": self._daemon_ice_gathering_state,
                    "connectionState": self._daemon_ice_connection_state,
                    "selectedCandidatePair": self._daemon_ice_selected_candidate_pair,
                    "lastStateChangedAt": self._daemon_ice_last_state_changed_at,
                },
                "voice": {
                    "state": voice_state,
                    "phase": (
                        self._voice_phase
                        if self._voice_phase in {"active", "draining", "suspended"}
                        else voice_state
                    ),
                    "pttOperationId": self._ptt_operation_id,
                    "generation": self._ptt_generation,
                    "owner": self._ptt_owner,
                    "operatorGateOpen": self._ptt_active,
                    "gateOpen": self._ptt_active,
                    "robotAudioSuppressed": self._robot_audio_suppressed,
                    "audioSuppressedReason": self._audio_suspend_reason,
                    "transport": self._voice_transport,
                    "receivePath": self._rtc_receive_path,
                    "robotAudioLive": (
                        self._daemon_audio_producer_present
                        and self._robot_audio_publish_ready
                    ),
                    "desktopListenDesired": self._desktop_listen_desired,
                    "desktopPlaybackEnabled": (
                        self._desktop_listen_desired
                        and self._robot_audio_publish_ready
                        and not self._robot_audio_suppressed
                    ),
                    "audioDemandReasons": sorted(self._audio_demand_reasons),
                    "robotAudioProcessingActive": self._robot_audio_processing_active,
                    "daemonAudioProducerPresent": self._daemon_audio_producer_present,
                    "operatorAudioLive": self._operator_audio_linked,
                    "returnAudioReady": self._daemon_audio_send_ready,
                    "gatewayParticipantSid": self._gateway_participant_sid,
                    "robotTrackSid": self._robot_audio_track_sid,
                    "rtcConnected": self._rtc_connected,
                    "operatorParticipantReady": self._rtc_participant_ready,
                    "participantSid": self._rtc_participant_sid,
                    "trackSid": self._rtc_track_sid,
                    "operatorParticipantSid": self._rtc_participant_sid,
                    "operatorTrackSid": self._rtc_track_sid,
                    "microphoneMuted": self._rtc_operator_track_muted,
                    "rtcFramesPerSecond": self._rtc_frames_per_second,
                    "receiveFramesPerSecond": self._rtc_frames_per_second,
                    "publishFramesPerSecond": self._robot_audio_publish_fps,
                    "frameSizeMs": self._rtc_frame_size_ms,
                    "queueDepthFrames": max(
                        self._operator_audio_queue_depth_frames(),
                        self._robot_audio_source_queue_depth_frames(),
                    ),
                    "queueOverflowCount": (
                        self._rtc_queue_overflow_count
                        + self._robot_audio_publish_overflow_count
                    ),
                    "underrunCount": self._rtc_underrun_count,
                    "captureProcessingRequested": self._voice_diagnostics_active,
                    "xmosEchoEnabled": None,
                    "xmosConverged": None,
                    "xmosStatusSource": "not_exposed_by_daemon_api",
                    "fault": self._rtc_audio_fault,
                    "lastPacketAt": self._operator_audio_last_packet_at,
                    "lastForwardedAt": self._operator_audio_last_packet_at,
                    "lastDiscontinuityAt": self._operator_audio_last_discontinuity_at,
                    "clippedSampleRatio": round(
                        self._operator_audio_clipped_samples / self._operator_audio_total_samples,
                        6,
                    )
                    if self._operator_audio_total_samples
                    else 0.0,
                    "peak": round(self._operator_audio_peak, 4),
                    "forwardedPackets": self._operator_audio_forwarded_packets,
                    "forwardedFrames": self._operator_audio_forwarded_packets,
                    "rtcFramesReceived": self._ptt_rtc_frames_received,
                    "pushAttempts": self._ptt_push_attempts,
                    "rtpPackets": self._ptt_rtp_packets,
                    "duplicateFrames": self._operator_audio_duplicate_frames,
                    "outOfOrderFrames": self._operator_audio_out_of_order_frames,
                    "consumerCount": len(self._rtc_audio_consumer_sids),
                    "duplicateSubscriptionEvents": (
                        self._rtc_duplicate_subscription_events
                    ),
                    "pttEcho": dict(self._ptt_echo_report),
                    "feedbackGuard": dict(self._operator_feedback_guard_report),
                    "droppedPackets": self._operator_audio_dropped_packets,
                    "discontinuities": self._operator_audio_discontinuities,
                    "robotPeak": round(self._robot_audio_peak, 4),
                    "robotRms": round(robot_rms, 4),
                    "robotClippedSampleRatio": round(robot_clipped_ratio, 6),
                    "robotDuplicateFrames": self._robot_audio_duplicate_frames,
                    "robotConsecutiveDuplicateFrames": (
                        self._robot_audio_consecutive_duplicate_frames
                    ),
                    "robotMaxConsecutiveDuplicateFrames": (
                        self._robot_audio_max_consecutive_duplicate_frames
                    ),
                    "lastRobotFrameAt": self._robot_audio_last_published_at,
                },
            },
        )
        if self._daemon_ice_connection_state in {"connected", "completed"}:
            self._request_daemon_webrtc_stats()
        return True

    def _emit_event(self, event: str, payload: dict[str, object], *, stderr: bool = False) -> None:
        print(
            json.dumps({"event": event, **payload}, separators=(",", ":")),
            file=sys.stderr if stderr else sys.stdout,
            flush=True,
        )

    def _set_phase(self, phase: str) -> None:
        self._emit_event(
            "bridge.phase",
            {
                "phase": phase,
                "source": self.source,
                "decoder": self._decoder,
                "inputCaps": self._input_caps,
                "outputCaps": self._output_caps,
                "frames": self.frames,
            },
        )

    def _raw_caps(self) -> Gst.Caps:
        return Gst.Caps.from_string(
            f"video/x-raw,width={self.width},height={self.height},framerate={self.fps}/1"
        )

    def _i420_caps(self) -> Gst.Caps:
        return Gst.Caps.from_string(
            "video/x-raw,format=I420,"
            f"width={self.width},height={self.height},framerate={self.fps}/1"
        )

    def _voice_raw_caps(self) -> Gst.Caps:
        return Gst.Caps.from_string(
            "audio/x-raw,format=F32LE,rate=16000,channels=2,layout=interleaved"
        )

    def _on_bus_message(self, _bus: Gst.Bus, message: Gst.Message) -> bool:
        if message.type == Gst.MessageType.ERROR:
            err, debug = message.parse_error()
            source_factory = message.src.get_factory() if message.src is not None else None
            if (
                source_factory is not None
                and source_factory.get_name() == "appsrc"
                and (
                    "not-negotiated" in str(err)
                    or "not-negotiated" in (debug or "")
                    or "Internal data stream error" in str(err)
                )
            ):
                self._emit_event(
                    "bridge.warning",
                    {
                        "source": self.source,
                        "error": f"{message.src.get_name()}: {err}",
                        "debug": debug or "",
                        "ignored": True,
                    },
                    stderr=True,
                )
                return True
            self.failed = True
            self._last_error = f"{message.src.get_name()}: {err}"
            self._emit_event(
                "bridge.error",
                {
                    "source": self.source,
                    "error": self._last_error,
                    "debug": debug or "",
                },
                stderr=True,
            )
            self.stop()
        elif message.type == Gst.MessageType.EOS:
            self.stop()
        elif message.type == Gst.MessageType.WARNING:
            warning, debug = message.parse_warning()
            self._emit_event(
                "bridge.warning",
                {
                    "source": self.source,
                    "error": f"{message.src.get_name()}: {warning}",
                    "debug": debug or "",
                },
                stderr=True,
            )
        return True


def _emit_process_phase(phase: str) -> None:
    print(
        json.dumps({"event": "bridge.phase", "phase": phase}, separators=(",", ":")),
        flush=True,
    )


def _make(factory: str, name: str | None) -> Gst.Element:
    element = Gst.ElementFactory.make(factory, name)
    if element is None:
        raise RuntimeError(f"Failed to create GStreamer element {factory}")
    return element


def _link_pad_to_element(pad: Gst.Pad, element: Gst.Element) -> None:
    sink_pad = element.get_static_pad("sink")
    if sink_pad is None or pad.link(sink_pad) != Gst.PadLinkReturn.OK:
        raise RuntimeError(f"Failed to link dynamic pad {pad.get_name()} to {element.get_name()}")


def _is_video_pad(pad: Gst.Pad) -> bool:
    name = pad.get_name().lower()
    caps_text = _pad_caps_text(pad).lower()
    return name.startswith("video") or "video/" in caps_text or "h264" in caps_text


def _is_audio_pad(pad: Gst.Pad) -> bool:
    name = pad.get_name().lower()
    caps_text = _pad_caps_text(pad).lower()
    return name.startswith("audio") or "audio/" in caps_text or "opus" in caps_text


def _is_daemon_audio_transceiver_caps(caps: Gst.Caps | None) -> bool:
    if caps is None or caps.get_size() == 0:
        return True
    structure = caps.get_structure(0)
    media = str(structure.get_string("media") or "").lower()
    encoding = str(structure.get_string("encoding-name") or "").upper()
    caps_text = caps.to_string().lower()
    return media == "audio" or encoding == "OPUS" or "audio/" in caps_text


def _pad_caps_text(pad: Gst.Pad) -> str:
    caps = pad.get_current_caps() or pad.query_caps(None)
    return caps.to_string() if caps is not None else ""


def _set_if_present(target: object, name: str, value: object) -> None:
    prop = getattr(target, "find_property", lambda _name: None)(name)
    if prop is None:
        return
    try:
        target.set_property(name, value)
    except (TypeError, ValueError):
        return


def _missing_elements(names: list[str]) -> list[str]:
    return [name for name in names if Gst.ElementFactory.find(name) is None]


def _find_h264_encoder() -> str | None:
    for name in ("x264enc", "openh264enc", "vtenc_h264_hw", "vtenc_h264"):
        if Gst.ElementFactory.find(name) is not None:
            return name
    return None


def _check_daemon_h264_decode_contract() -> None:
    source = _make("webrtcsrc", None)
    template = source.get_pad_template("video_%u")
    h264_caps = Gst.Caps.from_string("video/x-h264")
    if template is None or not template.get_caps().can_intersect(h264_caps):
        raise RuntimeError("webrtcsrc video_%u does not expose encoded H.264")

    encoded = _make("capsfilter", None)
    parser = _make("h264parse", None)
    decoder = _make("avdec_h264", None)
    convert = _make("videoconvert", None)
    raw = _make("capsfilter", None)
    encoded.set_property("caps", h264_caps)
    fixed_raw_caps = Gst.Caps.from_string(
        "video/x-raw,format=I420,width=1280,height=720,framerate=25/1"
    )
    raw.set_property("caps", fixed_raw_caps)
    for left, right in zip(
        (encoded, parser, decoder, convert),
        (parser, decoder, convert, raw),
    ):
        if not left.link(right):
            raise RuntimeError(
                f"cannot link daemon decoder contract {left.get_name()} -> "
                f"{right.get_name()}"
            )
    video_info = GstVideo.VideoInfo.new_from_caps(fixed_raw_caps)
    if video_info.width != 1280 or video_info.stride[0] <= 0:
        raise RuntimeError("GstVideo cannot map the fixed I420 luma plane")


def _sample_i420_luma_range(buffer: Gst.Buffer, caps: Gst.Caps) -> int:
    try:
        video_info = GstVideo.VideoInfo.new_from_caps(caps)
        width = video_info.width
        height = video_info.height
        stride = video_info.stride[0]
        offset = video_info.offset[0]
        plane = buffer.extract_dup(offset, stride * height)
        samples = [
            plane[(row * (height - 1) // 17) * stride + (column * (width - 1) // 31)]
            for row in range(18)
            for column in range(32)
        ]
        return max(samples) - min(samples)
    except Exception:  # noqa: BLE001 - invalid/missing video mapping is unhealthy
        return 0


def _check_i420_content_sampling() -> None:
    caps = Gst.Caps.from_string(
        "video/x-raw,format=I420,width=1280,height=720,framerate=25/1"
    )
    video_info = GstVideo.VideoInfo.new_from_caps(caps)
    uniform = Gst.Buffer.new_allocate(None, video_info.size, None)
    uniform.fill(0, bytes([64]) * video_info.size)
    if _sample_i420_luma_range(uniform, caps) != 0:
        raise RuntimeError("uniform I420 frame was not detected")

    varied_bytes = bytearray([64]) * video_info.size
    for row in range(18):
        y = row * (video_info.height - 1) // 17
        for column in range(32):
            x = column * (video_info.width - 1) // 31
            varied_bytes[
                video_info.offset[0] + y * video_info.stride[0] + x
            ] = 32 + (column * 4)
    varied = Gst.Buffer.new_allocate(None, video_info.size, None)
    varied.fill(0, bytes(varied_bytes))
    if _sample_i420_luma_range(varied, caps) < 8:
        raise RuntimeError("non-uniform I420 frame was rejected")


def _daemon_ice_config_from_env() -> tuple[str, str]:
    policy = os.environ.get(
        "REACHY_EDGE_DAEMON_ICE_POLICY",
        "route_pinned",
    ).strip().lower()
    local_address = os.environ.get(
        "REACHY_EDGE_DAEMON_ICE_LOCAL_ADDRESS",
        "",
    ).strip()
    if policy not in ALLOWED_DAEMON_ICE_POLICIES:
        raise DaemonIceConfigurationError(
            "edge_daemon_ice_policy_invalid",
            f"Unsupported daemon ICE candidate policy: {policy or '<empty>'}",
        )
    if policy == "all":
        return policy, ""
    if not local_address:
        raise DaemonIceConfigurationError(
            "edge_daemon_ice_local_address_missing",
            "route_pinned daemon ICE requires a resolved local IPv4 address",
        )
    try:
        parsed = ip_address(local_address)
    except ValueError as exc:
        raise DaemonIceConfigurationError(
            "edge_daemon_ice_local_address_invalid",
            f"Invalid daemon ICE local address: {local_address}",
        ) from exc
    if not isinstance(parsed, IPv4Address) or parsed.is_unspecified or parsed.is_loopback:
        raise DaemonIceConfigurationError(
            "edge_daemon_ice_local_address_invalid",
            f"Daemon ICE local address is not a usable IPv4 address: {local_address}",
        )
    return policy, str(parsed)


def _configure_daemon_ice_agent(
    webrtcbin: object,
    *,
    policy: str,
    local_address: str,
) -> object | None:
    if policy == "all":
        return None
    gathering_state = _enum_nick(webrtcbin.get_property("ice-gathering-state"))
    if gathering_state != "new":
        raise DaemonIceConfigurationError(
            "edge_daemon_ice_configuration_late",
            "Daemon ICE local address was configured after candidate gathering began",
        )
    ice_agent = webrtcbin.get_property("ice-agent")
    if ice_agent is None:
        raise DaemonIceConfigurationError(
            "edge_daemon_ice_agent_unavailable",
            "The internal daemon WebRTC ICE agent is unavailable",
        )
    if not bool(ice_agent.emit("add-local-ip-address", local_address)):
        raise DaemonIceConfigurationError(
            "edge_daemon_ice_local_address_rejected",
            f"GStreamer rejected daemon ICE local address {local_address}",
        )
    return ice_agent


def _parse_ice_candidate(candidate: str) -> dict[str, object] | None:
    text = str(candidate or "").strip()
    if not text:
        return None
    parts = text.split()
    if len(parts) < 8 or not parts[0].startswith("candidate:"):
        return {"raw": text}
    parsed: dict[str, object] = {
        "foundation": parts[0].split(":", 1)[1],
        "component": _safe_int(parts[1]),
        "protocol": parts[2].lower(),
        "priority": _safe_int(parts[3]),
        "address": parts[4],
        "port": _safe_int(parts[5]),
        "type": parts[7].lower() if parts[6].lower() == "typ" else "",
    }
    for index in range(8, len(parts) - 1, 2):
        key = parts[index]
        value = parts[index + 1]
        if key == "tcptype":
            parsed["tcpType"] = value.lower()
        elif key == "raddr":
            parsed["relatedAddress"] = value
        elif key == "rport":
            parsed["relatedPort"] = _safe_int(value)
    return parsed


def _selected_candidate_pair_from_stats(
    reply: Gst.Structure | None,
) -> dict[str, object] | None:
    if reply is None:
        return None
    structures: list[tuple[str, Gst.Structure]] = []
    for index in range(reply.n_fields()):
        name = reply.nth_field_name(index)
        value = reply.get_value(name)
        if isinstance(value, Gst.Structure):
            structures.append((name, value))
    selected: tuple[str, Gst.Structure] | None = None
    for name, structure in structures:
        type_value = str(_structure_value(structure, "type") or "").lower()
        state = str(_structure_value(structure, "state") or "").lower()
        nominated = bool(_structure_value(structure, "nominated"))
        selected_flag = bool(_structure_value(structure, "selected"))
        if "candidate-pair" not in name.lower() and "candidate-pair" not in type_value:
            continue
        if nominated or selected_flag or "succeeded" in state:
            selected = (name, structure)
            if nominated or selected_flag:
                break
    if selected is None:
        return None
    name, structure = selected
    result: dict[str, object] = {"id": name}
    field_map = {
        "state": "state",
        "nominated": "nominated",
        "selected": "selected",
        "local-candidate-id": "localCandidateId",
        "remote-candidate-id": "remoteCandidateId",
        "current-round-trip-time": "currentRoundTripTime",
        "available-outgoing-bitrate": "availableOutgoingBitrate",
    }
    for source_name, output_name in field_map.items():
        value = _structure_value(structure, source_name)
        if value is not None:
            result[output_name] = _json_scalar(value)
    return result


def _structure_value(structure: Gst.Structure, name: str) -> object | None:
    return structure.get_value(name) if structure.has_field(name) else None


def _json_scalar(value: object) -> object:
    if isinstance(value, (bool, float, int, str)):
        return value
    return str(value)


def _safe_int(value: object) -> int | str:
    try:
        return int(value)
    except (TypeError, ValueError):
        return str(value)


def _enum_nick(value: object) -> str:
    nick = getattr(value, "value_nick", None)
    if nick:
        return str(nick).lower()
    text = str(value or "").lower()
    for candidate in (
        "completed",
        "connected",
        "disconnected",
        "checking",
        "connecting",
        "gathering",
        "failed",
        "closed",
        "complete",
        "new",
    ):
        if candidate in text:
            return candidate
    return text


def _required_env(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise SystemExit(f"{name} is required")
    return value


def _daemon_signaling_url() -> str:
    explicit = os.environ.get("REACHY_DAEMON_WEBRTC_SIGNALING_URL", "").strip()
    if explicit:
        return explicit
    daemon_url = os.environ.get("REACHY_EDGE_ROBOT_DAEMON_URL", "http://reachy-mini.local:8000")
    parsed = urlparse(daemon_url)
    host = parsed.hostname or "reachy-mini.local"
    return f"ws://{host}:8443"


def _int_env(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, str(default)))
    except ValueError:
        return default


def _utc_now() -> str:
    return datetime.now(UTC).isoformat(timespec="milliseconds")


if __name__ == "__main__":
    raise SystemExit(main())
