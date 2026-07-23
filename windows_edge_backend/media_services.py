from __future__ import annotations

import asyncio
import hashlib
import json
import os
import shlex
import shutil
import socket
import subprocess
import struct
import threading
import time
from collections import deque
from dataclasses import dataclass, field
from datetime import UTC, datetime
from ipaddress import IPv4Address, ip_address
from pathlib import Path
from typing import Any
from urllib.parse import urlparse
from uuid import uuid4

from .config import EdgeBackendConfig
from .process_containment import ProcessContainment, ProcessContainmentError


EDGE_MEDIA_PARTICIPANT_IDENTITY = "edge-media-gateway"
EDGE_MEDIA_PARTICIPANT_NAME = "Reachy Edge Media Gateway"
BRIDGE_METRIC_EVENTS = {
    "bridge.phase",
    "bridge.stats",
    "bridge.metrics",
    "bridge.error",
    "bridge.content_ready",
    "bridge.encoder",
    "bridge.producer",
    "bridge.voice",
    "bridge.recording",
    "bridge.control",
    "bridge.ice",
    "bridge.echo",
}


class MediaServiceError(Exception):
    def __init__(
        self,
        code: str,
        message: str,
        *,
        status_code: int = 400,
        detail: dict[str, Any] | None = None,
    ) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code
        self.detail = detail


@dataclass
class ProcessBridgeState:
    kind: str
    command: str
    process: subprocess.Popen[str] | None = None
    started_at: float | None = None
    last_exit_code: int | None = None
    stop_expected: bool = False
    last_error: str = ""
    source: str = ""
    latest_frame_path: str = ""
    frames: int = 0
    fps: float = 0.0
    decoded_frames: int = 0
    decoded_fps: float = 0.0
    last_frame_at: str = ""
    decoder: str = ""
    publisher_encoder: str = ""
    input_caps: str = ""
    parsed_h264_caps: str = ""
    output_caps: str = ""
    content_state: str = ""
    luma_range: int = 0
    latest_frame_write_at: str = ""
    latest_frame_error: str = ""
    producer_state: str = ""
    producer_peer_id: str = ""
    producer_discovered_at: str = ""
    first_decoded_frame_at: str = ""
    livekit_track_published_at: str = ""
    publisher_input_frames: int = 0
    publisher_published_frames: int = 0
    publisher_dropped_frames: int = 0
    publisher_queue_depth: int = 0
    publisher_participant_sid: str = ""
    publisher_video_track_sid: str = ""
    publisher_first_published_at: str = ""
    publisher_last_published_at: str = ""
    voice_state: str = ""
    voice_owner: str = ""
    robot_audio_live: bool = False
    operator_audio_live: bool = False
    return_audio_ready: bool = False
    voice_last_packet_at: str = ""
    voice_last_discontinuity_at: str = ""
    voice_operator_gate_open: bool = False
    voice_robot_audio_suppressed: bool = False
    voice_audio_suppressed_reason: str = ""
    voice_queue_depth_ms: int = 0
    voice_clipped_sample_ratio: float = 0.0
    voice_peak: float = 0.0
    voice_rms: float = 0.0
    voice_max_packet_interval_ms: float = 0.0
    voice_inserted_samples: int = 0
    voice_dropped_samples: int = 0
    voice_receive_path: str = ""
    voice_transport: str = ""
    voice_phase: str = ""
    voice_operation_id: str = ""
    voice_ptt_operation_id: str = ""
    voice_generation: int = 0
    voice_gateway_participant_sid: str = ""
    voice_robot_track_sid: str = ""
    voice_operator_participant_sid: str = ""
    voice_operator_track_sid: str = ""
    voice_microphone_muted: bool = True
    voice_fault: str = ""
    voice_last_forwarded_at: str = ""
    voice_forwarded_frames: int = 0
    voice_rtc_frames_received: int = 0
    voice_push_attempts: int = 0
    voice_rtp_packets: int = 0
    voice_duplicate_frames: int = 0
    voice_out_of_order_frames: int = 0
    voice_consumer_count: int = 0
    voice_duplicate_subscription_events: int = 0
    voice_ptt_echo: dict[str, object] = field(default_factory=dict)
    voice_feedback_guard: dict[str, object] = field(default_factory=dict)
    voice_publish_frames_per_second: float = 0.0
    voice_receive_frames_per_second: float = 0.0
    voice_xmos_echo_enabled: bool | None = None
    voice_xmos_converged: bool | None = None
    voice_xmos_status_source: str = ""
    voice_rtc_connected: bool = False
    voice_operator_participant_ready: bool = False
    voice_participant_sid: str = ""
    voice_track_sid: str = ""
    voice_rtc_frames_per_second: float = 0.0
    voice_frame_size_ms: int = 0
    voice_queue_depth_frames: int = 0
    voice_queue_overflow_count: int = 0
    voice_underrun_count: int = 0
    voice_capture_processing_requested: bool = False
    voice_desktop_listen_desired: bool = False
    voice_desktop_playback_enabled: bool = False
    voice_audio_demand_reasons: list[str] = field(default_factory=list)
    voice_robot_audio_processing_active: bool = False
    voice_daemon_audio_producer_present: bool = False
    voice_gateway_state: str = "stopped"
    voice_diagnostics_active: bool = False
    voice_duplicate_frames: int = 0
    voice_out_of_order_frames: int = 0
    echo_report: dict[str, Any] = field(default_factory=dict)
    recording: dict[str, Any] = field(default_factory=dict)
    ice_policy: str = ""
    ice_local_address: str = ""
    ice_local_candidates: list[dict[str, Any]] = field(default_factory=list)
    ice_gathering_state: str = ""
    ice_connection_state: str = ""
    ice_selected_candidate_pair: dict[str, Any] | None = None
    ice_last_state_changed_at: str = ""
    phase: str = ""
    failure_code: str = ""
    last_metrics: dict[str, Any] = field(default_factory=dict)
    stdout_tail: deque[str] = field(default_factory=lambda: deque(maxlen=200))
    stderr_tail: deque[str] = field(default_factory=lambda: deque(maxlen=200))
    max_frame_age_seconds: int = 2

    @property
    def running(self) -> bool:
        return self.process is not None and self.process.poll() is None

    @property
    def ready(self) -> bool:
        age_ms = _timestamp_age_ms(self.last_frame_at)
        return (
            self.running
            and self.frames > 0
            and self.content_state == "healthy"
            and age_ms is not None
            and age_ms <= self.max_frame_age_seconds * 1000
        )

    def ice_status(self) -> dict[str, Any]:
        return {
            "policy": self.ice_policy,
            "localAddress": self.ice_local_address,
            "localCandidates": [dict(item) for item in self.ice_local_candidates],
            "gatheringState": self.ice_gathering_state,
            "connectionState": self.ice_connection_state,
            "selectedCandidatePair": (
                dict(self.ice_selected_candidate_pair)
                if self.ice_selected_candidate_pair is not None
                else None
            ),
            "lastStateChangedAt": self.ice_last_state_changed_at,
        }

    def status(self) -> dict[str, Any]:
        if self.process is not None and self.process.poll() is not None:
            self.last_exit_code = self.process.returncode
            self.process = None
        uptime_ms = 0
        if self.started_at is not None:
            uptime_ms = max(0, int((time.time() - self.started_at) * 1000))
        pid = self.process.pid if self.process is not None else None
        running = self.running
        last_frame_age_ms = _timestamp_age_ms(self.last_frame_at)
        last_run = {
            "startedAt": self.started_at,
            "fps": self.fps,
            "frames": self.frames,
            "decodedFrames": self.decoded_frames,
            "decodedFps": self.decoded_fps,
            "lastFrameAt": self.last_frame_at,
            "lastFrameAgeMs": last_frame_age_ms,
            "latestFrameWriteAt": self.latest_frame_write_at,
            "decoder": self.decoder,
            "publisherEncoder": self.publisher_encoder,
            "inputCaps": self.input_caps,
            "parsedH264Caps": self.parsed_h264_caps,
            "outputCaps": self.output_caps,
            "contentState": self.content_state,
            "lumaRange": self.luma_range,
            "producer": {
                "state": self.producer_state,
                "peerId": self.producer_peer_id,
                "discoveredAt": self.producer_discovered_at,
            },
            "firstDecodedFrameAt": self.first_decoded_frame_at,
            "liveKitTrackPublishedAt": self.livekit_track_published_at,
            "voice": {
                "state": self.voice_state,
                "owner": self.voice_owner,
                "robotAudioLive": self.robot_audio_live,
                "operatorAudioLive": self.operator_audio_live,
                "returnAudioReady": self.return_audio_ready,
                "lastPacketAt": self.voice_last_packet_at,
                "lastDiscontinuityAt": self.voice_last_discontinuity_at,
                "operatorGateOpen": self.voice_operator_gate_open,
                "robotAudioSuppressed": self.voice_robot_audio_suppressed,
                "audioSuppressedReason": self.voice_audio_suppressed_reason,
                "queueDepthMs": self.voice_queue_depth_ms,
                "clippedSampleRatio": self.voice_clipped_sample_ratio,
                "peak": self.voice_peak,
                "rms": self.voice_rms,
                "maxPacketIntervalMs": self.voice_max_packet_interval_ms,
                "insertedSamples": self.voice_inserted_samples,
                "droppedSamples": self.voice_dropped_samples,
                "receivePath": self.voice_receive_path,
                "transport": self.voice_transport,
                "phase": self.voice_phase,
                "operationId": self.voice_operation_id,
                "pttOperationId": self.voice_ptt_operation_id,
                "generation": self.voice_generation,
                "gatewayParticipantSid": self.voice_gateway_participant_sid,
                "robotTrackSid": self.voice_robot_track_sid,
                "operatorParticipantSid": self.voice_operator_participant_sid,
                "operatorTrackSid": self.voice_operator_track_sid,
                "microphoneMuted": self.voice_microphone_muted,
                "fault": self.voice_fault,
                "lastForwardedAt": self.voice_last_forwarded_at,
                "forwardedFrames": self.voice_forwarded_frames,
                "rtcFramesReceived": self.voice_rtc_frames_received,
                "pushAttempts": self.voice_push_attempts,
                "rtpPackets": self.voice_rtp_packets,
                "duplicateFrames": self.voice_duplicate_frames,
                "outOfOrderFrames": self.voice_out_of_order_frames,
                "consumerCount": self.voice_consumer_count,
                "duplicateSubscriptionEvents": (
                    self.voice_duplicate_subscription_events
                ),
                "pttEcho": dict(self.voice_ptt_echo),
                "feedbackGuard": dict(self.voice_feedback_guard),
                "publishFramesPerSecond": self.voice_publish_frames_per_second,
                "receiveFramesPerSecond": self.voice_receive_frames_per_second,
                "xmosEchoEnabled": self.voice_xmos_echo_enabled,
                "xmosConverged": self.voice_xmos_converged,
                "xmosStatusSource": self.voice_xmos_status_source,
                "rtcConnected": self.voice_rtc_connected,
                "operatorParticipantReady": self.voice_operator_participant_ready,
                "participantSid": self.voice_participant_sid,
                "trackSid": self.voice_track_sid,
                "rtcFramesPerSecond": self.voice_rtc_frames_per_second,
                "frameSizeMs": self.voice_frame_size_ms,
                "queueDepthFrames": self.voice_queue_depth_frames,
                "queueOverflowCount": self.voice_queue_overflow_count,
                "underrunCount": self.voice_underrun_count,
                "captureProcessingRequested": self.voice_capture_processing_requested,
                "desktopListenDesired": self.voice_desktop_listen_desired,
                "desktopPlaybackEnabled": self.voice_desktop_playback_enabled,
                "audioDemandReasons": list(self.voice_audio_demand_reasons),
                "robotAudioProcessingActive": self.voice_robot_audio_processing_active,
                "daemonAudioProducerPresent": self.voice_daemon_audio_producer_present,
                "gatewayState": self.voice_gateway_state,
                "diagnosticsActive": self.voice_diagnostics_active,
                "duplicateFrames": self.voice_duplicate_frames,
                "outOfOrderFrames": self.voice_out_of_order_frames,
                "echoDiagnostics": dict(self.echo_report),
            },
            "recording": dict(self.recording),
            "ice": self.ice_status(),
            "phase": self.phase,
            "failureCode": self.failure_code,
            "metrics": self.last_metrics,
        }
        result = {
            "kind": self.kind,
            "configured": bool(self.command),
            "running": running,
            "pid": pid,
            "uptimeMs": uptime_ms if running else 0,
            "source": self.source,
            "latestFramePath": self.latest_frame_path,
            "fps": self.fps if running else 0.0,
            "frames": self.frames if running else 0,
            "decodedFrames": self.decoded_frames if running else 0,
            "decodedFps": self.decoded_fps if running else 0.0,
            "lastFrameAt": self.last_frame_at if running else "",
            "lastFrameAgeMs": last_frame_age_ms if running else None,
            "ready": self.ready,
            "decoder": self.decoder,
            "publisherEncoder": self.publisher_encoder,
            "inputCaps": self.input_caps,
            "parsedH264Caps": self.parsed_h264_caps,
            "outputCaps": self.output_caps,
            "contentState": self.content_state,
            "lumaRange": self.luma_range,
            "latestFrameWriteAt": self.latest_frame_write_at if running else "",
            "latestFrameError": self.latest_frame_error,
            "producer": {
                "state": self.producer_state,
                "peerId": self.producer_peer_id,
                "discoveredAt": self.producer_discovered_at,
            },
            "firstDecodedFrameAt": self.first_decoded_frame_at,
            "liveKitTrackPublishedAt": self.livekit_track_published_at,
            "publisherTransport": self.last_metrics.get(
                "publisherTransport", "livekit_native"
            ),
            "publisherInputFrames": self.publisher_input_frames,
            "publisherPublishedFrames": self.publisher_published_frames,
            "publisherDroppedFrames": self.publisher_dropped_frames,
            "publisherQueueDepth": self.publisher_queue_depth,
            "participantSid": self.publisher_participant_sid,
            "videoTrackSid": self.publisher_video_track_sid,
            "firstPublishedAt": self.publisher_first_published_at,
            "lastPublishedAt": self.publisher_last_published_at,
            "voice": {
                "state": self.voice_state,
                "owner": self.voice_owner,
                "robotAudioLive": self.robot_audio_live,
                "operatorAudioLive": self.operator_audio_live,
                "returnAudioReady": self.return_audio_ready,
                "lastPacketAt": self.voice_last_packet_at,
                "lastDiscontinuityAt": self.voice_last_discontinuity_at,
                "operatorGateOpen": self.voice_operator_gate_open,
                "robotAudioSuppressed": self.voice_robot_audio_suppressed,
                "audioSuppressedReason": self.voice_audio_suppressed_reason,
                "queueDepthMs": self.voice_queue_depth_ms,
                "clippedSampleRatio": self.voice_clipped_sample_ratio,
                "peak": self.voice_peak,
                "rms": self.voice_rms,
                "maxPacketIntervalMs": self.voice_max_packet_interval_ms,
                "insertedSamples": self.voice_inserted_samples,
                "droppedSamples": self.voice_dropped_samples,
                "receivePath": self.voice_receive_path,
                "transport": self.voice_transport,
                "phase": self.voice_phase,
                "operationId": self.voice_operation_id,
                "pttOperationId": self.voice_ptt_operation_id,
                "generation": self.voice_generation,
                "gatewayParticipantSid": self.voice_gateway_participant_sid,
                "robotTrackSid": self.voice_robot_track_sid,
                "operatorParticipantSid": self.voice_operator_participant_sid,
                "operatorTrackSid": self.voice_operator_track_sid,
                "microphoneMuted": self.voice_microphone_muted,
                "fault": self.voice_fault,
                "lastForwardedAt": self.voice_last_forwarded_at,
                "forwardedFrames": self.voice_forwarded_frames,
                "rtcFramesReceived": self.voice_rtc_frames_received,
                "pushAttempts": self.voice_push_attempts,
                "rtpPackets": self.voice_rtp_packets,
                "duplicateFrames": self.voice_duplicate_frames,
                "outOfOrderFrames": self.voice_out_of_order_frames,
                "consumerCount": self.voice_consumer_count,
                "duplicateSubscriptionEvents": (
                    self.voice_duplicate_subscription_events
                ),
                "pttEcho": dict(self.voice_ptt_echo),
                "feedbackGuard": dict(self.voice_feedback_guard),
                "publishFramesPerSecond": self.voice_publish_frames_per_second,
                "receiveFramesPerSecond": self.voice_receive_frames_per_second,
                "xmosEchoEnabled": self.voice_xmos_echo_enabled,
                "xmosConverged": self.voice_xmos_converged,
                "xmosStatusSource": self.voice_xmos_status_source,
                "rtcConnected": self.voice_rtc_connected,
                "operatorParticipantReady": self.voice_operator_participant_ready,
                "participantSid": self.voice_participant_sid,
                "trackSid": self.voice_track_sid,
                "rtcFramesPerSecond": self.voice_rtc_frames_per_second,
                "frameSizeMs": self.voice_frame_size_ms,
                "queueDepthFrames": self.voice_queue_depth_frames,
                "queueOverflowCount": self.voice_queue_overflow_count,
                "underrunCount": self.voice_underrun_count,
                "captureProcessingRequested": self.voice_capture_processing_requested,
                "desktopListenDesired": self.voice_desktop_listen_desired,
                "desktopPlaybackEnabled": self.voice_desktop_playback_enabled,
                "audioDemandReasons": list(self.voice_audio_demand_reasons),
                "robotAudioProcessingActive": self.voice_robot_audio_processing_active,
                "daemonAudioProducerPresent": self.voice_daemon_audio_producer_present,
                "gatewayState": self.voice_gateway_state,
                "diagnosticsActive": self.voice_diagnostics_active,
                "duplicateFrames": self.voice_duplicate_frames,
                "outOfOrderFrames": self.voice_out_of_order_frames,
                "echoDiagnostics": dict(self.echo_report),
            },
            "recording": dict(self.recording),
            "ice": self.ice_status(),
            "phase": self.phase,
            "failureCode": self.failure_code,
            "stdoutTail": list(self.stdout_tail),
            "stderrTail": list(self.stderr_tail),
            "metrics": self.last_metrics if running else {},
            "lastRun": last_run,
            "state": "running"
            if running
            else "stopped"
            if self.command and self.last_exit_code is not None and self.stop_expected
            else "exited"
            if self.command and self.last_exit_code is not None
            else "configured"
            if self.command
            else "blocked",
            "startedAt": self.started_at,
            "lastExitCode": self.last_exit_code,
            "stopExpected": self.stop_expected,
            "lastError": self.last_error,
            "blockedReason": ""
            if self.command
            else f"REACHY_EDGE_{self.kind.upper()}_COMMAND is not configured",
        }
        if not running:
            # Runtime voice facts belong to the bridge subprocess.  Keep the
            # completed session under ``lastRun.voice`` for diagnostics, but do
            # not expose a departed LiveKit participant, audio demand or track
            # as current state after the process exits.
            result["voice"].update(
                {
                    "state": "idle",
                    "owner": "",
                    "robotAudioLive": False,
                    "operatorAudioLive": False,
                    "returnAudioReady": False,
                    "operatorGateOpen": False,
                    "robotAudioSuppressed": False,
                    "audioSuppressedReason": "",
                    "gatewayParticipantSid": "",
                    "robotTrackSid": "",
                    "operatorParticipantSid": "",
                    "operatorTrackSid": "",
                    "microphoneMuted": True,
                    "publishFramesPerSecond": 0.0,
                    "receiveFramesPerSecond": 0.0,
                    "rtcConnected": False,
                    "operatorParticipantReady": False,
                    "participantSid": "",
                    "trackSid": "",
                    "rtcFramesPerSecond": 0.0,
                    "queueDepthFrames": 0,
                    "captureProcessingRequested": False,
                    "desktopListenDesired": False,
                    "desktopPlaybackEnabled": False,
                    "audioDemandReasons": [],
                    "robotAudioProcessingActive": False,
                    "daemonAudioProducerPresent": False,
                    "gatewayState": "stopped",
                    "diagnosticsActive": False,
                }
            )
        return result


@dataclass
class BridgeLease:
    lease_id: str
    owner_id: str
    room: str
    source: str
    expires_at: float
    ttl_seconds: int
    created_at: float = field(default_factory=time.time)
    last_renewed_at: float = 0.0

    def renew(self) -> None:
        self.last_renewed_at = time.time()
        self.expires_at = self.last_renewed_at + self.ttl_seconds

    def status(self) -> dict[str, Any]:
        return {
            "id": self.lease_id,
            "ownerId": self.owner_id,
            "room": self.room,
            "source": self.source,
            "expiresAt": self.expires_at,
            "ttlSeconds": self.ttl_seconds,
            "createdAt": self.created_at,
            "ageSeconds": max(0.0, time.time() - self.created_at),
            "lastRenewedAt": self.last_renewed_at,
        }


class ExternalProcessBridge:
    def __init__(self, *, kind: str) -> None:
        self._state = ProcessBridgeState(kind=kind, command="")
        self._containment = ProcessContainment(kind)
        self._stdout_thread: threading.Thread | None = None
        self._stderr_thread: threading.Thread | None = None
        self._leases: dict[str, BridgeLease] = {}
        self._lease_lock = asyncio.Lock()
        self._lease_managed = False
        self._room = ""
        self._capture_enabled = True
        self._preflight_error = ""
        self._control_write_lock = threading.Lock()
        self._control_condition = threading.Condition()
        self._control_events: dict[str, dict[str, Any]] = {}
        self._last_voice_tail_signature = ""
        self._last_voice_tail_at = 0.0
        self._suspended_for_bluetooth = False
        self._resume_context: dict[str, Any] | None = None

    @property
    def capture_enabled(self) -> bool:
        return self._capture_enabled

    def set_capture_enabled(self, enabled: bool) -> None:
        self._capture_enabled = bool(enabled)

    def configure(self, command: str) -> None:
        if command != self._state.command and self._state.running:
            raise MediaServiceError(
                "edge_media_bridge_running",
                "Cannot change bridge command while it is running",
                status_code=409,
            )
        self._state.command = command

    def status(self) -> dict[str, Any]:
        process = self._state.process
        status = self._state.status()
        if process is not None and not status["running"]:
            self._join_reader_threads(process)
        active_leases = [
            lease.status()
            for lease in self._leases.values()
            if lease.expires_at > time.time()
        ]
        status.update(
            {
                "room": self._room,
                "activeLeaseCount": self._active_lease_count(),
                "leaseManaged": self._lease_managed,
                "captureEnabled": self._capture_enabled,
                "preflightReady": not bool(self._preflight_error),
                "preflightError": self._preflight_error,
                "desiredState": "live" if active_leases else "idle",
                "actualBridgeState": status.get("state"),
                "leases": active_leases,
                "leaseOwner": active_leases[0]["ownerId"] if active_leases else "",
                "leaseAgeSeconds": active_leases[0]["ageSeconds"] if active_leases else 0.0,
                "lastLeaseRenewedAt": active_leases[0]["lastRenewedAt"] if active_leases else 0.0,
                "suspendedForBluetooth": self._suspended_for_bluetooth,
            }
        )
        return status

    def preflight(self, config: EdgeBackendConfig, *, timeout: float = 90.0) -> dict[str, Any]:
        self.configure(_command_for_kind(config, self._state.kind))
        if not self._state.command:
            self._preflight_error = "Media bridge command is not configured"
            return self.status()
        command_args = _command_args(self._state.command)
        checked_command: list[str] | str
        if isinstance(command_args, str):
            checked_command = f"{command_args} --check"
        else:
            checked_command = [*command_args, "--check"]
        try:
            completed = subprocess.run(
                checked_command,
                shell=isinstance(checked_command, str),
                cwd=config.bridge_working_directory,
                env={**os.environ, **_media_process_env(config, include_secret=False)},
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=timeout,
                check=False,
            )
        except (OSError, subprocess.SubprocessError) as exc:
            self._preflight_error = str(exc) or exc.__class__.__name__
            self._state.phase = "preflight"
            self._state.failure_code = "edge_media_bridge_preflight_failed"
            self._state.last_error = self._preflight_error
            return self.status()
        self._state.stdout_tail.extend(completed.stdout.splitlines()[-20:])
        self._state.stderr_tail.extend(completed.stderr.splitlines()[-20:])
        if completed.returncode != 0:
            self._preflight_error = (completed.stderr or completed.stdout).strip()[-2000:]
            self._state.phase = "preflight"
            self._state.failure_code = "edge_media_bridge_preflight_failed"
            self._state.last_error = self._preflight_error or f"preflight exited {completed.returncode}"
            return self.status()
        self._preflight_error = ""
        self._state.phase = "dependencies_ready"
        self._state.failure_code = ""
        self._state.last_error = ""
        return self.status()

    async def start(
        self,
        config: EdgeBackendConfig,
        *,
        extra_env: dict[str, str] | None = None,
        source: str | None = None,
        include_secret: bool = False,
    ) -> dict[str, Any]:
        self.status()
        if self._state.kind == "media_bridge" and not self._capture_enabled:
            raise MediaServiceError(
                "edge_media_capture_disabled",
                "Live capture is disabled by the Edge media master switch",
                status_code=409,
            )
        self.configure(_command_for_kind(config, self._state.kind))
        if not self._state.command:
            raise MediaServiceError(
                "edge_media_bridge_not_configured",
                f"{self._state.kind} command is not configured",
                status_code=501,
                detail={
                    "kind": self._state.kind,
                    "expectedEnv": f"REACHY_EDGE_{self._state.kind.upper()}_COMMAND",
                },
            )
        if self._preflight_error:
            raise MediaServiceError(
                "edge_media_bridge_preflight_failed",
                "GStreamer media bridge preflight failed under the Edge service account",
                status_code=503,
                detail={"error": self._preflight_error},
            )
        if self._state.running:
            return self.status()
        env = os.environ.copy()
        env.update(_media_process_env(config, include_secret=include_secret))
        if self._state.kind == "media_bridge":
            env.update(_daemon_ice_process_env(config))
        if extra_env:
            env.update({key: str(value) for key, value in extra_env.items() if value is not None})
        tail_lines = max(10, int(config.bridge_stdio_tail_lines))
        self._state.stdout_tail = deque(maxlen=tail_lines)
        self._state.stderr_tail = deque(maxlen=tail_lines)
        self._state.source = source or env.get("REACHY_EDGE_BRIDGE_SOURCE", config.bridge_source)
        self._state.latest_frame_path = env.get("REACHY_EDGE_LATEST_FRAME_PATH", config.latest_frame_path)
        self._state.frames = 0
        self._state.fps = 0.0
        self._state.decoded_frames = 0
        self._state.decoded_fps = 0.0
        self._state.last_frame_at = ""
        self._state.decoder = ""
        self._state.publisher_encoder = ""
        self._state.input_caps = ""
        self._state.parsed_h264_caps = ""
        self._state.output_caps = ""
        self._state.content_state = ""
        self._state.luma_range = 0
        self._state.latest_frame_write_at = ""
        self._state.latest_frame_error = ""
        self._state.producer_state = ""
        self._state.producer_peer_id = ""
        self._state.producer_discovered_at = ""
        self._state.first_decoded_frame_at = ""
        self._state.livekit_track_published_at = ""
        self._state.publisher_input_frames = 0
        self._state.publisher_published_frames = 0
        self._state.publisher_dropped_frames = 0
        self._state.publisher_queue_depth = 0
        self._state.publisher_participant_sid = ""
        self._state.publisher_video_track_sid = ""
        self._state.publisher_first_published_at = ""
        self._state.publisher_last_published_at = ""
        self._state.voice_state = ""
        self._state.voice_owner = ""
        self._state.robot_audio_live = False
        self._state.operator_audio_live = False
        self._state.return_audio_ready = False
        self._state.voice_last_packet_at = ""
        self._state.voice_last_discontinuity_at = ""
        self._state.voice_operator_gate_open = False
        self._state.voice_robot_audio_suppressed = False
        self._state.voice_audio_suppressed_reason = ""
        self._state.voice_queue_depth_ms = 0
        self._state.voice_clipped_sample_ratio = 0.0
        self._state.voice_peak = 0.0
        self._state.voice_rms = 0.0
        self._state.voice_max_packet_interval_ms = 0.0
        self._state.voice_inserted_samples = 0
        self._state.voice_dropped_samples = 0
        # Voice readiness and RTC counters belong to a single bridge process.
        # Reset them before every spawn so a clean video/PTT session cannot
        # inherit SIDs or underruns from the previous subprocess.
        self._state.voice_receive_path = ""
        self._state.voice_transport = ""
        self._state.voice_phase = ""
        self._state.voice_operation_id = ""
        self._state.voice_gateway_participant_sid = ""
        self._state.voice_robot_track_sid = ""
        self._state.voice_operator_participant_sid = ""
        self._state.voice_operator_track_sid = ""
        self._state.voice_microphone_muted = True
        self._state.voice_fault = ""
        self._state.voice_last_forwarded_at = ""
        self._state.voice_forwarded_frames = 0
        self._state.voice_rtc_frames_received = 0
        self._state.voice_push_attempts = 0
        self._state.voice_rtp_packets = 0
        self._state.voice_duplicate_frames = 0
        self._state.voice_out_of_order_frames = 0
        self._state.voice_consumer_count = 0
        self._state.voice_duplicate_subscription_events = 0
        self._state.voice_ptt_echo = {}
        self._state.voice_feedback_guard = {}
        self._state.voice_publish_frames_per_second = 0.0
        self._state.voice_receive_frames_per_second = 0.0
        self._state.voice_xmos_echo_enabled = None
        self._state.voice_xmos_converged = None
        self._state.voice_xmos_status_source = ""
        self._state.voice_rtc_connected = False
        self._state.voice_operator_participant_ready = False
        self._state.voice_participant_sid = ""
        self._state.voice_track_sid = ""
        self._state.voice_rtc_frames_per_second = 0.0
        self._state.voice_frame_size_ms = 0
        self._state.voice_queue_depth_frames = 0
        self._state.voice_queue_overflow_count = 0
        self._state.voice_underrun_count = 0
        self._state.voice_capture_processing_requested = False
        self._state.voice_desktop_listen_desired = False
        self._state.voice_desktop_playback_enabled = False
        self._state.voice_audio_demand_reasons = []
        self._state.voice_robot_audio_processing_active = False
        self._state.voice_daemon_audio_producer_present = False
        self._state.voice_gateway_state = "stopped"
        self._state.voice_diagnostics_active = False
        self._state.voice_duplicate_frames = 0
        self._state.voice_out_of_order_frames = 0
        self._state.recording = {}
        self._state.ice_policy = env.get("REACHY_EDGE_DAEMON_ICE_POLICY", "")
        self._state.ice_local_address = env.get(
            "REACHY_EDGE_DAEMON_ICE_LOCAL_ADDRESS", ""
        )
        self._state.ice_local_candidates = []
        self._state.ice_gathering_state = ""
        self._state.ice_connection_state = ""
        self._state.ice_selected_candidate_pair = None
        self._state.ice_last_state_changed_at = ""
        self._state.phase = "preflight"
        self._state.failure_code = ""
        self._state.last_metrics = {}
        self._state.max_frame_age_seconds = config.latest_frame_max_age_seconds
        try:
            command_args = _command_args(self._state.command)
            self._state.process = self._containment.spawn(
                command_args,
                shell=isinstance(command_args, str),
                env=env,
                cwd=config.bridge_working_directory,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                stdin=subprocess.PIPE,
                text=True,
                encoding="utf-8",
                errors="replace",
                bufsize=1,
            )
            self._state.started_at = time.time()
            self._state.last_error = ""
            self._state.last_exit_code = None
            self._state.stop_expected = False
            self._stdout_thread = threading.Thread(
                target=self._read_stream,
                args=(self._state.process.stdout, self._state.stdout_tail),
                name=f"{self._state.kind}-stdout",
                daemon=True,
            )
            self._stderr_thread = threading.Thread(
                target=self._read_stream,
                args=(self._state.process.stderr, self._state.stderr_tail),
                name=f"{self._state.kind}-stderr",
                daemon=True,
            )
            self._stdout_thread.start()
            self._stderr_thread.start()
        except (Exception, ProcessContainmentError) as exc:  # noqa: BLE001
            self._state.last_error = str(exc) or exc.__class__.__name__
            raise MediaServiceError(
                "edge_media_bridge_start_failed",
                f"Failed to start {self._state.kind} bridge",
                status_code=500,
                detail={"error": self._state.last_error},
            ) from exc
        return self.status()

    async def stop(self) -> dict[str, Any]:
        process = self._state.process
        if process is None:
            return self.status()
        self._state.stop_expected = True
        if process.poll() is None:
            try:
                await self.send_control(
                    "bridge.stop",
                    expected_states={"stopping"},
                    timeout=0.25,
                )
                await asyncio.to_thread(process.wait, 4.0)
            except (MediaServiceError, subprocess.TimeoutExpired):
                # Compatibility path for non-interactive diagnostic commands
                # and a hard safety bound if GStreamer cannot tear down.
                self._containment.terminate(process)
        if process.stdin is not None:
            try:
                process.stdin.close()
            except (OSError, ValueError):
                pass
        # Windows process-tree termination reports a synthetic non-zero code even
        # when shutdown was explicitly requested. Keep expected stops observable
        # as clean stops; genuine spontaneous exits are still preserved by status().
        self._state.last_exit_code = 0
        self._join_reader_threads(process)
        self._state.process = None
        return self.status()

    async def send_control(
        self,
        command: str,
        *,
        payload: dict[str, Any] | None = None,
        expected_states: set[str] | None = None,
        timeout: float = 5.0,
        operation_id: str | None = None,
    ) -> dict[str, Any]:
        process = self._state.process
        if process is None or process.poll() is not None or process.stdin is None:
            raise MediaServiceError(
                "edge_media_bridge_not_running",
                "The media bridge is not running",
                status_code=409,
            )
        operation_id = operation_id or uuid4().hex
        message = {
            "command": command,
            "operationId": operation_id,
            **(payload or {}),
        }
        with self._control_write_lock:
            try:
                process.stdin.write(json.dumps(message, separators=(",", ":")) + "\n")
                process.stdin.flush()
            except (BrokenPipeError, OSError) as exc:
                raise MediaServiceError(
                    "edge_media_bridge_control_write_failed",
                    "Could not send a control command to the media bridge",
                    status_code=502,
                    detail={"command": command, "error": str(exc)},
                ) from exc
        states = expected_states or {"complete", "active", "idle", "recording", "finalizing"}
        result = await asyncio.to_thread(
            self._wait_control_event,
            operation_id,
            states,
            timeout,
        )
        if result is None:
            raise MediaServiceError(
                "edge_media_bridge_control_timeout",
                f"Timed out waiting for media bridge command {command}",
                status_code=504,
                detail={"command": command, "operationId": operation_id, "timeoutSeconds": timeout},
            )
        if str(result.get("state") or "") == "faulted":
            raise MediaServiceError(
                "edge_media_bridge_control_failed",
                f"Media bridge command {command} failed",
                status_code=502,
                detail=result,
            )
        return result

    def _wait_control_event(
        self,
        operation_id: str,
        expected_states: set[str],
        timeout: float,
    ) -> dict[str, Any] | None:
        deadline = time.monotonic() + timeout
        with self._control_condition:
            while True:
                payload = self._control_events.get(operation_id)
                if payload is not None and str(payload.get("state") or "") in expected_states | {"faulted"}:
                    self._control_events.pop(operation_id, None)
                    return payload
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    self._control_events.pop(operation_id, None)
                    return None
                self._control_condition.wait(remaining)

    async def close(self) -> None:
        await self.force_stop()
        self._containment.close()

    async def start_leased(
        self,
        config: EdgeBackendConfig,
        *,
        extra_env: dict[str, str],
        source: str,
        room: str,
        owner_id: str,
        readiness_timeout: float = 10.0,
    ) -> dict[str, Any]:
        async with self._lease_lock:
            expired = self._prune_expired_leases_locked()
            if expired and not self._leases and self._lease_managed:
                await self.stop()
            active = list(self._leases.values())
            if active and any(
                lease.room != room or lease.source != source for lease in active
            ):
                raise MediaServiceError(
                    "edge_media_bridge_lease_conflict",
                    "The shared media bridge is leased for another room or source",
                    status_code=409,
                    detail={
                        "room": active[0].room,
                        "source": active[0].source,
                        "activeLeaseCount": len(active),
                    },
                )

            existing = next(
                (lease for lease in active if lease.owner_id == owner_id),
                None,
            )
            if not self._state.ready:
                await self.start(
                    config,
                    extra_env=extra_env,
                    source=source,
                    include_secret=False,
                )
                self._room = room
                try:
                    await self.wait_ready(source=source, timeout=readiness_timeout)
                except Exception:
                    await self.stop()
                    raise

            lease = existing or BridgeLease(
                lease_id=uuid4().hex,
                owner_id=owner_id,
                room=room,
                source=source,
                expires_at=0,
                ttl_seconds=config.bridge_lease_ttl_seconds,
            )
            lease.renew()
            self._leases[lease.lease_id] = lease
            self._lease_managed = True
            self._resume_context = {
                "config": config,
                "extra_env": dict(extra_env),
                "source": source,
                "room": room,
            }
            self._suspended_for_bluetooth = False
            return self._status_with_lease(lease)

    async def wait_ready(self, *, source: str, timeout: float) -> dict[str, Any]:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            status = self.status()
            if status["ready"]:
                if source == "daemon" and status["decoder"] != "avdec_h264":
                    await self.stop()
                    raise MediaServiceError(
                        "edge_media_bridge_decoder_invalid",
                        "Daemon video did not use the required avdec_h264 decoder",
                        status_code=502,
                        detail={"decoder": status["decoder"]},
                    )
                return status
            if not status["running"]:
                failure_code = str(
                    status.get("failureCode") or "edge_media_bridge_exited_before_ready"
                )
                raise MediaServiceError(
                    failure_code,
                    str(status.get("lastError") or "Media bridge exited before publishing a validated native LiveKit frame"),
                    status_code=502,
                    detail=self._failure_detail(status),
                )
            if status["lastError"]:
                await self.stop()
                failure_code = str(
                    status.get("failureCode") or "edge_media_bridge_failed_before_ready"
                )
                raise MediaServiceError(
                    failure_code,
                    str(status.get("lastError") or "Media bridge failed before publishing a validated native LiveKit frame"),
                    status_code=502,
                    detail=self._failure_detail(status),
                )
            await asyncio.sleep(0.1)
        status = self.status()
        failure_code, failure_message = _bridge_readiness_failure(status, source=source)
        self.mark_failure(failure_code, failure_message)
        detail = self._failure_detail(self.status())
        await self.stop()
        raise MediaServiceError(
            failure_code,
            failure_message,
            status_code=504,
            detail={**detail, "timeoutSeconds": timeout},
        )

    def mark_failure(self, code: str, message: str) -> None:
        self._state.failure_code = code
        self._state.last_error = message

    def mark_livekit_track_published(self) -> None:
        """Record publication only after the LiveKit room API verifies the track."""
        if not self._state.livekit_track_published_at:
            self._state.livekit_track_published_at = datetime.now(UTC).isoformat(
                timespec="milliseconds"
            )

    async def renew_lease(self, lease_id: str) -> dict[str, Any]:
        async with self._lease_lock:
            self._prune_expired_leases_locked()
            lease = self._leases.get(lease_id)
            if lease is None:
                raise MediaServiceError(
                    "edge_media_bridge_lease_not_found",
                    "Media bridge lease was not found or has expired",
                    status_code=404,
                )
            if not self._state.ready and not self._suspended_for_bluetooth:
                raise MediaServiceError(
                    "edge_media_bridge_not_ready",
                    "Media bridge is not ready for lease renewal",
                    status_code=409,
                    detail=self._failure_detail(self.status()),
                )
            lease.renew()
            return self._status_with_lease(lease)

    async def validate_lease(
        self,
        lease_id: str,
        *,
        owner_id: str,
    ) -> BridgeLease:
        async with self._lease_lock:
            self._prune_expired_leases_locked()
            lease = self._leases.get(lease_id)
            if lease is None:
                raise MediaServiceError(
                    "edge_media_bridge_lease_not_found",
                    "Media bridge lease was not found or has expired",
                    status_code=404,
                )
            if lease.owner_id != owner_id:
                raise MediaServiceError(
                    "edge_media_voice_identity_mismatch",
                    "The PTT identity does not own this media bridge lease",
                    status_code=403,
                    detail={"ownerId": lease.owner_id},
                )
            if not self._state.ready:
                raise MediaServiceError(
                    "edge_media_bridge_not_ready",
                    "Media bridge is not ready for PTT",
                    status_code=409,
                    detail=self._failure_detail(self.status()),
                )
            return lease

    async def release_lease(self, lease_id: str) -> dict[str, Any]:
        async with self._lease_lock:
            self._prune_expired_leases_locked()
            released = self._leases.pop(lease_id, None) is not None
            if not self._leases and self._lease_managed:
                await self.stop()
                self._lease_managed = False
                self._room = ""
                self._suspended_for_bluetooth = False
                self._resume_context = None
            return {**self.status(), "released": released}

    async def suspend_for_bluetooth(self) -> dict[str, Any]:
        async with self._lease_lock:
            had_video_intent = bool(self._leases and (self._state.running or self._state.ready))
            if had_video_intent:
                self._suspended_for_bluetooth = True
                for lease in self._leases.values():
                    lease.renew()
                await self.stop()
            return {**self.status(), "hadVideoIntent": had_video_intent}

    async def resume_from_bluetooth(self) -> dict[str, Any]:
        async with self._lease_lock:
            if not self._suspended_for_bluetooth or not self._leases:
                self._suspended_for_bluetooth = False
                return {**self.status(), "restored": False}
            context = self._resume_context
            if not context:
                self._suspended_for_bluetooth = False
                raise MediaServiceError(
                    "edge_media_video_restore_context_missing",
                    "Video restore context is unavailable after Bluetooth playback",
                    status_code=409,
                )
            await self.start(
                context["config"],
                extra_env=context["extra_env"],
                source=context["source"],
                include_secret=False,
            )
            self._room = context["room"]
            try:
                await self.wait_ready(source=context["source"], timeout=10.0)
            except Exception:
                self._suspended_for_bluetooth = False
                raise
            for lease in self._leases.values():
                lease.renew()
            self._suspended_for_bluetooth = False
            return {**self.status(), "restored": True}

    async def force_stop(self) -> dict[str, Any]:
        async with self._lease_lock:
            self._leases.clear()
            self._lease_managed = False
            self._room = ""
            self._suspended_for_bluetooth = False
            self._resume_context = None
            return await self.stop()

    async def reap_expired_leases(self) -> dict[str, Any]:
        async with self._lease_lock:
            expired = self._prune_expired_leases_locked()
            stopped = False
            if expired and not self._leases and self._lease_managed:
                await self.stop()
                self._lease_managed = False
                self._room = ""
                self._suspended_for_bluetooth = False
                self._resume_context = None
                stopped = True
            return {**self.status(), "expiredLeaseCount": expired, "stopped": stopped}

    def _active_lease_count(self) -> int:
        now = time.time()
        return sum(lease.expires_at > now for lease in self._leases.values())

    def _prune_expired_leases_locked(self) -> int:
        now = time.time()
        expired_ids = [
            lease_id
            for lease_id, lease in self._leases.items()
            if lease.expires_at <= now
        ]
        for lease_id in expired_ids:
            self._leases.pop(lease_id, None)
        return len(expired_ids)

    def _status_with_lease(self, lease: BridgeLease) -> dict[str, Any]:
        return {**self.status(), "lease": lease.status()}

    @staticmethod
    def _failure_detail(status: dict[str, Any]) -> dict[str, Any]:
        return {
            "source": status.get("source"),
            "decoder": status.get("decoder"),
            "contentState": status.get("contentState"),
            "lastError": status.get("lastError"),
            "failureCode": status.get("failureCode"),
            "phase": status.get("phase"),
            "lastExitCode": status.get("lastExitCode"),
            "frames": status.get("frames"),
            "inputCaps": status.get("inputCaps"),
            "outputCaps": status.get("outputCaps"),
            "ice": status.get("ice"),
            "stdoutTail": list(status.get("stdoutTail") or [])[-20:],
            "stderrTail": list(status.get("stderrTail") or [])[-20:],
        }

    def _read_stream(
        self,
        stream: Any,
        tail: deque[str],
    ) -> None:
        if stream is None:
            return
        try:
            for line in stream:
                text = str(line).rstrip()
                if not text:
                    continue
                if self._should_retain_bridge_line(text):
                    tail.append(text)
                self._parse_metrics_line(text)
        finally:
            stream.close()

    def _should_retain_bridge_line(self, text: str) -> bool:
        try:
            payload = json.loads(text)
        except (json.JSONDecodeError, TypeError):
            return True
        if not isinstance(payload, dict) or payload.get("event") != "bridge.voice":
            return True
        if payload.get("operationId"):
            return True
        signature = json.dumps(
            {
                "state": payload.get("state"),
                "phase": payload.get("phase"),
                "gate": payload.get("operatorGateOpen"),
                "suppressed": payload.get("robotAudioSuppressed"),
                "fault": payload.get("fault") or payload.get("reason"),
            },
            sort_keys=True,
            separators=(",", ":"),
        )
        now = time.monotonic()
        retain = (
            signature != self._last_voice_tail_signature
            or now - self._last_voice_tail_at >= 30.0
        )
        if retain:
            self._last_voice_tail_signature = signature
            self._last_voice_tail_at = now
        return retain

    def _join_reader_threads(
        self,
        process: subprocess.Popen[str] | None = None,
    ) -> None:
        threads = [thread for thread in (self._stdout_thread, self._stderr_thread) if thread is not None]
        self._stdout_thread = None
        self._stderr_thread = None
        for thread in threads:
            thread.join(timeout=0.5)
        owned_process = process or self._state.process
        if owned_process is not None:
            for stream in (owned_process.stdout, owned_process.stderr):
                if stream is not None and not stream.closed:
                    stream.close()
        for thread in threads:
            if thread.is_alive():
                thread.join(timeout=0.5)

    def _parse_metrics_line(self, text: str) -> None:
        try:
            payload = json.loads(text)
        except json.JSONDecodeError:
            return
        if not isinstance(payload, dict):
            return
        event = payload.get("event")
        if event not in BRIDGE_METRIC_EVENTS and "fps" not in payload and "frames" not in payload:
            return
        self._state.last_metrics = payload
        self._state.source = str(payload.get("source") or self._state.source)
        self._state.latest_frame_path = str(
            payload.get("latestFramePath") or self._state.latest_frame_path
        )
        self._state.last_frame_at = str(payload.get("lastFrameAt") or self._state.last_frame_at)
        self._state.frames = _coerce_int(payload.get("frames"), self._state.frames)
        self._state.fps = _coerce_float(payload.get("fps"), self._state.fps)
        self._state.decoded_frames = _coerce_int(
            payload.get("decodedFrames"), self._state.decoded_frames
        )
        self._state.decoded_fps = _coerce_float(
            payload.get("decodedFps"), self._state.decoded_fps
        )
        self._state.decoder = str(payload.get("decoder") or self._state.decoder)
        self._state.publisher_encoder = str(
            payload.get("publisherEncoder") or self._state.publisher_encoder
        )
        self._state.input_caps = str(payload.get("inputCaps") or self._state.input_caps)
        self._state.parsed_h264_caps = str(
            payload.get("parsedH264Caps") or self._state.parsed_h264_caps
        )
        self._state.output_caps = str(payload.get("outputCaps") or self._state.output_caps)
        self._state.content_state = str(
            payload.get("contentState") or self._state.content_state
        )
        self._state.luma_range = _coerce_int(
            payload.get("lumaRange"), self._state.luma_range
        )
        self._state.latest_frame_write_at = str(
            payload.get("latestFrameWriteAt") or self._state.latest_frame_write_at
        )
        self._state.latest_frame_error = str(payload.get("latestFrameError") or "")
        if "publisherInputFrames" in payload:
            self._state.publisher_input_frames = _coerce_int(
                payload.get("publisherInputFrames"),
                self._state.publisher_input_frames,
            )
        if "publisherPublishedFrames" in payload:
            self._state.publisher_published_frames = _coerce_int(
                payload.get("publisherPublishedFrames"),
                self._state.publisher_published_frames,
            )
        if "publisherDroppedFrames" in payload:
            self._state.publisher_dropped_frames = _coerce_int(
                payload.get("publisherDroppedFrames"),
                self._state.publisher_dropped_frames,
            )
        if "publisherQueueDepth" in payload:
            self._state.publisher_queue_depth = _coerce_int(
                payload.get("publisherQueueDepth"),
                self._state.publisher_queue_depth,
            )
        if "participantSid" in payload and payload.get("event") != "bridge.voice":
            self._state.publisher_participant_sid = str(
                payload.get("participantSid") or self._state.publisher_participant_sid
            )
        if "videoTrackSid" in payload:
            self._state.publisher_video_track_sid = str(
                payload.get("videoTrackSid") or self._state.publisher_video_track_sid
            )
        if "firstPublishedAt" in payload:
            self._state.publisher_first_published_at = str(
                payload.get("firstPublishedAt")
                or self._state.publisher_first_published_at
            )
        if "lastPublishedAt" in payload:
            self._state.publisher_last_published_at = str(
                payload.get("lastPublishedAt")
                or self._state.publisher_last_published_at
            )
        if payload.get("event") == "bridge.producer":
            self._state.producer_state = str(
                payload.get("state") or self._state.producer_state
            )
            self._state.producer_peer_id = str(
                payload.get("peerId") or self._state.producer_peer_id
            )
            self._state.producer_discovered_at = str(
                payload.get("discoveredAt") or self._state.producer_discovered_at
            )
        if payload.get("event") == "bridge.voice":
            state = str(payload.get("state") or self._state.voice_state)
            self._state.voice_state = state
            self._state.voice_owner = str(
                payload.get("owner")
                or payload.get("operatorIdentity")
                or self._state.voice_owner
            )
            if state == "robot_audio_live":
                self._state.robot_audio_live = True
            elif state == "operator_audio_live":
                self._state.operator_audio_live = True
            elif state == "return_audio_ready":
                self._state.return_audio_ready = True
            if "robotAudioLive" in payload:
                self._state.robot_audio_live = bool(payload.get("robotAudioLive"))
            if "operatorAudioLive" in payload:
                self._state.operator_audio_live = bool(payload.get("operatorAudioLive"))
            if "returnAudioReady" in payload:
                self._state.return_audio_ready = bool(payload.get("returnAudioReady"))
            self._state.voice_last_packet_at = str(
                payload.get("lastPacketAt") or self._state.voice_last_packet_at
            )
            self._state.voice_last_discontinuity_at = str(
                payload.get("lastDiscontinuityAt")
                or self._state.voice_last_discontinuity_at
            )
            if "operatorGateOpen" in payload:
                self._state.voice_operator_gate_open = bool(payload.get("operatorGateOpen"))
            if "robotAudioSuppressed" in payload:
                self._state.voice_robot_audio_suppressed = bool(
                    payload.get("robotAudioSuppressed")
                )
            if "audioSuppressedReason" in payload:
                self._state.voice_audio_suppressed_reason = str(
                    payload.get("audioSuppressedReason") or ""
                )
            self._state.voice_queue_depth_ms = _coerce_int(
                payload.get("queueDepthMs"), self._state.voice_queue_depth_ms
            )
            self._state.voice_clipped_sample_ratio = _coerce_float(
                payload.get("clippedSampleRatio"),
                self._state.voice_clipped_sample_ratio,
            )
            self._state.voice_peak = _coerce_float(
                payload.get("peak"), self._state.voice_peak
            )
            self._state.voice_rms = _coerce_float(
                payload.get("rms"), self._state.voice_rms
            )
            self._state.voice_max_packet_interval_ms = _coerce_float(
                payload.get("maxPacketIntervalMs"),
                self._state.voice_max_packet_interval_ms,
            )
            self._state.voice_inserted_samples = _coerce_int(
                payload.get("insertedSamples"), self._state.voice_inserted_samples
            )
            self._state.voice_dropped_samples = _coerce_int(
                payload.get("droppedSamples"), self._state.voice_dropped_samples
            )
            self._state.voice_receive_path = str(
                payload.get("receivePath") or self._state.voice_receive_path
            )
            self._state.voice_transport = str(
                payload.get("transport") or self._state.voice_transport
            )
            self._state.voice_phase = str(
                payload.get("phase") or state or self._state.voice_phase
            )
            self._state.voice_operation_id = str(
                payload.get("operationId") or self._state.voice_operation_id
            )
            if "pttOperationId" in payload:
                self._state.voice_ptt_operation_id = str(
                    payload.get("pttOperationId") or ""
                )
            self._state.voice_generation = _coerce_int(
                payload.get("generation"), self._state.voice_generation
            )
            if "gatewayParticipantSid" in payload:
                self._state.voice_gateway_participant_sid = str(
                    payload.get("gatewayParticipantSid") or ""
                )
            if "robotTrackSid" in payload:
                self._state.voice_robot_track_sid = str(
                    payload.get("robotTrackSid") or ""
                )
            if "operatorParticipantSid" in payload or "participantSid" in payload:
                self._state.voice_operator_participant_sid = str(
                    payload.get("operatorParticipantSid")
                    or payload.get("participantSid")
                    or ""
                )
            if "operatorTrackSid" in payload or "trackSid" in payload:
                self._state.voice_operator_track_sid = str(
                    payload.get("operatorTrackSid") or payload.get("trackSid") or ""
                )
            if "microphoneMuted" in payload:
                self._state.voice_microphone_muted = bool(
                    payload.get("microphoneMuted")
                )
            if "fault" in payload or "reason" in payload:
                self._state.voice_fault = str(
                    payload.get("fault") or payload.get("reason") or ""
                )
            self._state.voice_last_forwarded_at = str(
                payload.get("lastForwardedAt")
                or self._state.voice_last_forwarded_at
            )
            self._state.voice_forwarded_frames = _coerce_int(
                payload.get("forwardedFrames"), self._state.voice_forwarded_frames
            )
            self._state.voice_rtc_frames_received = _coerce_int(
                payload.get("rtcFramesReceived"),
                self._state.voice_rtc_frames_received,
            )
            self._state.voice_push_attempts = _coerce_int(
                payload.get("pushAttempts"), self._state.voice_push_attempts
            )
            self._state.voice_rtp_packets = _coerce_int(
                payload.get("rtpPackets"), self._state.voice_rtp_packets
            )
            self._state.voice_duplicate_frames = _coerce_int(
                payload.get("duplicateFrames"), self._state.voice_duplicate_frames
            )
            self._state.voice_out_of_order_frames = _coerce_int(
                payload.get("outOfOrderFrames"),
                self._state.voice_out_of_order_frames,
            )
            self._state.voice_consumer_count = _coerce_int(
                payload.get("consumerCount"), self._state.voice_consumer_count
            )
            self._state.voice_duplicate_subscription_events = _coerce_int(
                payload.get("duplicateSubscriptionEvents"),
                self._state.voice_duplicate_subscription_events,
            )
            if isinstance(payload.get("pttEcho"), dict):
                self._state.voice_ptt_echo = dict(payload["pttEcho"])
            if isinstance(payload.get("feedbackGuard"), dict):
                self._state.voice_feedback_guard = dict(payload["feedbackGuard"])
            self._state.voice_publish_frames_per_second = _coerce_float(
                payload.get("publishFramesPerSecond"),
                self._state.voice_publish_frames_per_second,
            )
            self._state.voice_receive_frames_per_second = _coerce_float(
                payload.get("receiveFramesPerSecond"),
                self._state.voice_receive_frames_per_second,
            )
            if "xmosEchoEnabled" in payload:
                value = payload.get("xmosEchoEnabled")
                self._state.voice_xmos_echo_enabled = (
                    bool(value) if value is not None else None
                )
            if "xmosConverged" in payload:
                value = payload.get("xmosConverged")
                self._state.voice_xmos_converged = (
                    bool(value) if value is not None else None
                )
            self._state.voice_xmos_status_source = str(
                payload.get("xmosStatusSource")
                or self._state.voice_xmos_status_source
            )
            if "rtcConnected" in payload:
                self._state.voice_rtc_connected = bool(payload.get("rtcConnected"))
            if "operatorParticipantReady" in payload:
                self._state.voice_operator_participant_ready = bool(
                    payload.get("operatorParticipantReady")
                )
            if "participantSid" in payload:
                self._state.voice_participant_sid = str(
                    payload.get("participantSid") or ""
                )
            if "trackSid" in payload:
                self._state.voice_track_sid = str(payload.get("trackSid") or "")
            self._state.voice_rtc_frames_per_second = _coerce_float(
                payload.get("rtcFramesPerSecond"),
                self._state.voice_rtc_frames_per_second,
            )
            self._state.voice_frame_size_ms = _coerce_int(
                payload.get("frameSizeMs"), self._state.voice_frame_size_ms
            )
            self._state.voice_queue_depth_frames = _coerce_int(
                payload.get("queueDepthFrames"), self._state.voice_queue_depth_frames
            )
            self._state.voice_queue_overflow_count = _coerce_int(
                payload.get("queueOverflowCount"), self._state.voice_queue_overflow_count
            )
            self._state.voice_underrun_count = _coerce_int(
                payload.get("underrunCount"), self._state.voice_underrun_count
            )
            if "captureProcessingRequested" in payload:
                self._state.voice_capture_processing_requested = bool(
                    payload.get("captureProcessingRequested")
                )
            if "desktopListenDesired" in payload:
                self._state.voice_desktop_listen_desired = bool(
                    payload.get("desktopListenDesired")
                )
            if "desktopPlaybackEnabled" in payload:
                self._state.voice_desktop_playback_enabled = bool(
                    payload.get("desktopPlaybackEnabled")
                )
            reasons = payload.get("audioDemandReasons")
            if isinstance(reasons, list):
                self._state.voice_audio_demand_reasons = [
                    str(reason) for reason in reasons if str(reason)
                ]
            if "robotAudioProcessingActive" in payload:
                self._state.voice_robot_audio_processing_active = bool(
                    payload.get("robotAudioProcessingActive")
                )
            if "daemonAudioProducerPresent" in payload:
                self._state.voice_daemon_audio_producer_present = bool(
                    payload.get("daemonAudioProducerPresent")
                )
            if "gatewayState" in payload:
                self._state.voice_gateway_state = str(payload.get("gatewayState") or "stopped")
            if "diagnosticsActive" in payload:
                self._state.voice_diagnostics_active = bool(payload.get("diagnosticsActive"))
            self._state.voice_duplicate_frames = _coerce_int(
                payload.get("duplicateFrames"), self._state.voice_duplicate_frames
            )
            self._state.voice_out_of_order_frames = _coerce_int(
                payload.get("outOfOrderFrames"), self._state.voice_out_of_order_frames
            )
        if payload.get("event") == "bridge.recording":
            self._state.recording = dict(payload)
        if payload.get("event") == "bridge.echo":
            self._state.echo_report = dict(payload)
        if payload.get("event") == "bridge.ice":
            self._state.ice_policy = str(
                payload.get("policy") or self._state.ice_policy
            )
            self._state.ice_local_address = str(
                payload.get("localAddress") or self._state.ice_local_address
            )
            candidates = payload.get("localCandidates")
            if isinstance(candidates, list):
                self._state.ice_local_candidates = [
                    dict(item) for item in candidates if isinstance(item, dict)
                ]
            self._state.ice_gathering_state = str(
                payload.get("gatheringState") or self._state.ice_gathering_state
            )
            self._state.ice_connection_state = str(
                payload.get("connectionState") or self._state.ice_connection_state
            )
            selected_pair = payload.get("selectedCandidatePair")
            if isinstance(selected_pair, dict):
                self._state.ice_selected_candidate_pair = dict(selected_pair)
            elif "selectedCandidatePair" in payload and selected_pair is None:
                self._state.ice_selected_candidate_pair = None
            self._state.ice_last_state_changed_at = str(
                payload.get("lastStateChangedAt")
                or self._state.ice_last_state_changed_at
            )
        operation_id = str(payload.get("operationId") or "")
        if operation_id and payload.get("event") in {
            "bridge.recording",
            "bridge.voice",
            "bridge.control",
            "bridge.echo",
        }:
            with self._control_condition:
                self._control_events[operation_id] = dict(payload)
                self._control_condition.notify_all()
        self._state.first_decoded_frame_at = str(
            payload.get("firstDecodedFrameAt") or self._state.first_decoded_frame_at
        )
        self._state.livekit_track_published_at = str(
            payload.get("liveKitTrackPublishedAt")
            or self._state.livekit_track_published_at
        )
        # Voice/recording commands have their own phase fields.  Treating
        # "listening" or "draining" as the global video bridge phase made the
        # next audio command fail the bridge-readiness check even while H.264
        # video was healthy.
        if payload.get("event") not in {
            "bridge.voice",
            "bridge.recording",
            "bridge.control",
        }:
            self._state.phase = str(payload.get("phase") or self._state.phase)
        self._state.failure_code = str(
            payload.get("failureCode") or self._state.failure_code
        )
        error = payload.get("error") or payload.get("lastError")
        if error:
            self._state.last_error = str(error)


def _bridge_readiness_failure(
    status: dict[str, Any],
    *,
    source: str,
) -> tuple[str, str]:
    phase = str(status.get("phase") or "")
    if phase == "preflight":
        return (
            "edge_media_bridge_preflight_timeout",
            "GStreamer dependency preflight did not complete in time",
        )
    if phase in {"dependencies_ready", "native_publisher_connecting"}:
        return (
            "edge_native_video_publish_failed",
            "Native LiveKit publisher initialization did not complete in time",
        )
    if source == "daemon" and phase == "producer_discovery":
        return (
            "edge_daemon_producer_discovery_timeout",
            "Timed out waiting for the Reachy daemon WebRTC producer",
        )
    if source == "daemon" and phase in {
        "daemon_ice_configured",
        "daemon_ice_gathering",
        "daemon_ice_connecting",
        "daemon_ice_new",
    }:
        return (
            "edge_daemon_ice_connection_timeout",
            "Daemon WebRTC signaling completed but the ICE candidate pair did not connect",
        )
    if source == "daemon" and phase in {
        "producer_selected",
        "daemon_signaling",
        "daemon_ice_connected",
        "daemon_ice_completed",
    }:
        return (
            "edge_daemon_video_pad_timeout",
            "Connected to daemon signaling but no H.264 video pad was received",
        )
    if source == "daemon" and phase == "daemon_h264_pad":
        return (
            "edge_daemon_decode_timeout",
            "Daemon H.264 video did not produce decoded I420 frames",
        )
    if phase in {"decoded_i420"}:
        return (
            "edge_media_content_validation_timeout",
            "Decoded I420 video did not pass content validation in time",
        )
    if phase in {"content_validated", "publishing"}:
        return (
            "edge_native_video_publish_failed",
            "Validated robot frames were not published to LiveKit in time",
        )
    if status.get("contentState") == "invalid":
        return (
            "edge_media_invalid_uniform_frame",
            "Decoded daemon video remained spatially uniform",
        )
    return (
        "edge_media_bridge_readiness_timeout",
        "Media bridge did not publish a validated native LiveKit frame in time",
    )


class NativeLiveKitRoomOrchestrator:
    async def ensure_room(self, config: EdgeBackendConfig, *, room: str | None = None) -> dict[str, Any]:
        target_room = room or config.livekit_room
        api = _livekit_api_module()
        lkapi = _new_livekit_api(api, config)
        created = False
        raw: Any = None
        try:
            rooms = await lkapi.room.list_rooms(api.ListRoomsRequest(names=[target_room]))
            if not _room_exists(rooms, target_room):
                raw = await lkapi.room.create_room(
                    api.CreateRoomRequest(
                        name=target_room,
                        empty_timeout=300,
                        max_participants=16,
                    )
                )
                created = True
        except Exception as exc:  # noqa: BLE001
            error = str(exc) or exc.__class__.__name__
            raise MediaServiceError(
                "edge_livekit_room_prepare_failed",
                "LiveKit room could not be created or reused",
                status_code=502,
                detail={"room": target_room, "error": error},
            ) from exc
        finally:
            await _close_livekit_api(lkapi)
        return {
            "room": target_room,
            "created": created,
            "raw": _safe_object_dict(raw),
        }

async def probe_livekit_room(
    config: EdgeBackendConfig,
    *,
    room: str | None = None,
) -> dict[str, Any]:
    target_room = room or config.livekit_room
    api = _livekit_api_module()
    lkapi = _new_livekit_api(api, config, timeout_ms=config.status_probe_timeout_ms)
    try:
        response = await lkapi.room.list_participants(
            api.ListParticipantsRequest(room=target_room),
        )
        participants: list[dict[str, Any]] = []
        edge_participant: dict[str, Any] | None = None
        for participant in getattr(response, "participants", []) or []:
            identity = _read_attr(participant, "identity", default="")
            tracks = []
            for track in getattr(participant, "tracks", []) or []:
                track_value = {
                    "sid": _read_attr(track, "sid", default=""),
                    "name": _read_attr(track, "name", default=""),
                    "mimeType": _read_attr(track, "mime_type", "mimeType", default=""),
                    "muted": bool(getattr(track, "muted", False)),
                    "width": _coerce_int(getattr(track, "width", 0), 0),
                    "height": _coerce_int(getattr(track, "height", 0), 0),
                }
                tracks.append(track_value)
            value = {"identity": identity, "tracks": tracks}
            participants.append(value)
            if identity == EDGE_MEDIA_PARTICIPANT_IDENTITY:
                edge_participant = value
        video_tracks = [
            track
            for track in (edge_participant or {}).get("tracks", [])
            if str(track.get("mimeType") or "").lower().startswith("video/")
            and not track.get("muted")
        ]
        return {
            "state": "online",
            "room": target_room,
            "participantCount": len(participants),
            "edgeParticipantPresent": edge_participant is not None,
            "edgeParticipant": edge_participant,
            "videoTrackPresent": bool(video_tracks),
            "videoTracks": video_tracks,
        }
    finally:
        await _close_livekit_api(lkapi)


@dataclass
class BridgeRecordingState:
    state: str = "idle"
    operation_id: str = ""
    room: str = ""
    path: str = ""
    started_at: str = ""
    first_sample_at: str = ""
    finalized_at: str = ""
    start_latency_ms: int = 0
    size_bytes: int = 0
    video_frames: int = 0
    audio_packets: int = 0
    video_codec: str = "h264"
    audio_codec: str = "none"
    last_error: str = ""
    media_probe: dict[str, Any] = field(default_factory=dict)
    media_probe_error: str = ""

    @property
    def running(self) -> bool:
        return self.state in {"starting", "recording", "finalizing"}

    def apply_event(self, payload: dict[str, Any]) -> None:
        self.state = str(payload.get("state") or self.state)
        self.operation_id = str(payload.get("operationId") or self.operation_id)
        self.path = str(payload.get("path") or self.path)
        self.started_at = str(payload.get("startedAt") or self.started_at)
        self.first_sample_at = str(payload.get("firstSampleAt") or self.first_sample_at)
        self.finalized_at = str(payload.get("finalizedAt") or self.finalized_at)
        self.start_latency_ms = _coerce_int(
            payload.get("startLatencyMs"), self.start_latency_ms
        )
        self.size_bytes = _coerce_int(payload.get("sizeBytes"), self.size_bytes)
        self.video_frames = _coerce_int(
            payload.get("videoFrames"), self.video_frames
        )
        self.audio_packets = _coerce_int(
            payload.get("audioPackets"), self.audio_packets
        )
        self.video_codec = str(payload.get("videoCodec") or self.video_codec)
        self.audio_codec = str(payload.get("audioCodec") or self.audio_codec)
        if payload.get("error"):
            self.last_error = str(payload["error"])
        elif self.state != "faulted":
            self.last_error = ""

    def status(self) -> dict[str, Any]:
        output = Path(self.path) if self.path else None
        size_bytes = (
            output.stat().st_size
            if output is not None and output.exists()
            else self.size_bytes
        )
        probe = self.media_probe
        return {
            "ok": self.state != "faulted" and not self.last_error,
            "running": self.running,
            "state": self.state,
            "operationId": self.operation_id,
            "room": self.room,
            "path": self.path or "--",
            "recorderTransport": "gstreamer_splitmuxsink",
            "startedAt": self.started_at,
            "firstSampleAt": self.first_sample_at,
            "finalizedAt": self.finalized_at,
            "startLatencyMs": self.start_latency_ms,
            "durationMs": int(probe.get("durationMs") or 0),
            "sizeBytes": int(probe.get("sizeBytes") or size_bytes),
            "mediaType": "video/mp4",
            "videoCodec": str(probe.get("videoCodec") or self.video_codec),
            "audioCodec": str(probe.get("audioCodec") or self.audio_codec),
            "hasAudio": bool(probe.get("hasAudio") or self.audio_packets > 0),
            "videoWidth": int(probe.get("videoWidth") or 0),
            "videoHeight": int(probe.get("videoHeight") or 0),
            "videoFrameRate": float(probe.get("videoFrameRate") or 0),
            "audioRequired": False,
            "audioReady": bool(probe.get("hasAudio") or self.audio_packets > 0),
            "audioEncoder": str(probe.get("audioCodec") or self.audio_codec),
            "videoFrames": self.video_frames,
            "audioPackets": self.audio_packets,
            "mediaProbeError": self.media_probe_error,
            "recoveredFromMediaRoot": False,
            "blockedReason": self.last_error,
            "detail": self.last_error or self.state,
            "raw": None,
        }


class EdgeBridgeRecorder:
    def __init__(self, bridge: ExternalProcessBridge) -> None:
        self.bridge = bridge
        self.state = BridgeRecordingState()

    async def start(
        self,
        config: EdgeBackendConfig,
        *,
        room: str | None = None,
    ) -> dict[str, Any]:
        if self.state.running:
            raise MediaServiceError(
                "edge_recording_already_running",
                "A recording is already running",
                status_code=409,
                detail=self.state.status(),
            )
        target_room = room or config.livekit_room
        output = (_media_root(config) / _recording_relative_path(target_room)).resolve()
        output.parent.mkdir(parents=True, exist_ok=True)
        self.state = BridgeRecordingState(
            state="starting",
            room=target_room,
            path=str(output),
        )
        try:
            result = await self.bridge.send_control(
                "record.start",
                payload={"path": str(output)},
                expected_states={"recording"},
                timeout=1.0,
            )
        except Exception as exc:
            self.state.state = "faulted"
            self.state.last_error = str(exc) or exc.__class__.__name__
            try:
                await self.bridge.send_control(
                    "record.stop",
                    expected_states={"finalizing", "complete", "idle"},
                    timeout=1.0,
                )
            except Exception:  # noqa: BLE001 - preserve the original start failure
                pass
            raise
        self.state.apply_event(result)
        self.state.room = target_room
        return self.state.status()

    async def stop(self, config: EdgeBackendConfig) -> dict[str, Any]:
        del config
        if not self.state.running:
            return self.state.status()
        result = await self.bridge.send_control(
            "record.stop",
            expected_states={"finalizing", "complete", "idle"},
            timeout=1.0,
        )
        self.state.apply_event(result)
        return self.state.status()

    async def reconcile(
        self,
        config: EdgeBackendConfig,
        *,
        room: str | None = None,
    ) -> dict[str, Any]:
        del room
        bridge_recording = self.bridge.status().get("recording")
        if isinstance(bridge_recording, dict) and bridge_recording:
            self.state.apply_event(bridge_recording)
        if self.state.state == "complete" and self.state.path:
            output = Path(self.state.path)
            if output.exists() and output.stat().st_size > 0 and not self.state.media_probe:
                probe, error = _probe_media_file(output)
                self.state.media_probe = probe
                self.state.media_probe_error = error
        if not self.bridge.status().get("running") and self.state.running:
            self.state.state = "faulted"
            self.state.last_error = "Media bridge exited while recording"
        return self.state.status()


def media_root_status(config: EdgeBackendConfig) -> dict[str, Any]:
    root = _media_root(config)
    exists = root.exists()
    is_dir = root.is_dir()
    writable = _is_writable_dir(root) if exists and is_dir else False
    return {
        "ok": exists and is_dir and writable,
        "mediaRoot": {
            "path": str(root),
            "exists": exists,
            "isDirectory": is_dir,
            "readable": os.access(root, os.R_OK) if exists else False,
            "writable": writable,
            "ready": exists and is_dir and writable,
        },
        "errors": []
        if exists and is_dir and writable
        else [
            {
                "code": "edge_media_root_not_ready",
                "message": "Edge media root does not exist or is not writable",
            }
        ],
    }


def media_library_files(config: EdgeBackendConfig, *, limit: int = 100) -> dict[str, Any]:
    root = _media_root(config)
    status = media_root_status(config)
    if not status["ok"]:
        return {"ok": False, "root": str(root), "count": 0, "items": [], "errors": status["errors"]}
    files: list[dict[str, Any]] = []
    for path in sorted(root.rglob("*"), key=lambda item: item.stat().st_mtime if item.exists() else 0, reverse=True):
        if len(files) >= limit:
            break
        if not path.is_file():
            continue
        relative = path.relative_to(root).as_posix()
        if not _is_user_media_file(relative, path):
            continue
        files.append(
            {
                "id": _file_id(relative),
                "name": path.name,
                "category": _media_category(relative),
                "relativePath": relative,
                "sizeBytes": path.stat().st_size,
                "modified": int(path.stat().st_mtime),
                "mediaType": _media_type(path),
                "archived": "/archive/" in f"/{relative}",
            }
        )
    return {"ok": True, "root": str(root), "count": len(files), "items": files, "errors": []}


def _is_user_media_file(relative: str, path: Path) -> bool:
    normalized = relative.replace("\\", "/")
    if normalized == "latest-frame.jpg" or path.name.startswith(".latest-frame"):
        return False
    if path.suffix.lower() in {".json", ".tmp", ".part"}:
        return False
    return normalized.startswith(("captures/", "recordings/", "archive/"))


def archive_media_file(config: EdgeBackendConfig, file_id: str) -> dict[str, Any]:
    root = _media_root(config)
    source = _path_from_file_id(root, file_id)
    archive_dir = root / "archive"
    archive_dir.mkdir(parents=True, exist_ok=True)
    target = archive_dir / source.name
    if target.exists():
        target = archive_dir / f"{source.stem}-{uuid4().hex[:8]}{source.suffix}"
    shutil.move(str(source), str(target))
    relative = target.relative_to(root).as_posix()
    return {"ok": True, "archived": True, "fileId": _file_id(relative), "relativePath": relative}


def delete_media_file(config: EdgeBackendConfig, file_id: str) -> dict[str, Any]:
    root = _media_root(config)
    source = _path_from_file_id(root, file_id)
    relative = source.relative_to(root).as_posix()
    source.unlink()
    return {"ok": True, "deleted": True, "id": file_id, "relativePath": relative}


def capture_screenshot(
    config: EdgeBackendConfig,
    *,
    bridge_status: dict[str, Any] | None = None,
) -> dict[str, Any]:
    started = time.perf_counter()
    if bridge_status is not None and not bridge_status.get("ready"):
        raise MediaServiceError(
            "edge_media_bridge_not_ready_for_screenshot",
            "A validated live video frame is required before taking a screenshot",
            status_code=409,
            detail={
                "running": bool(bridge_status.get("running")),
                "ready": bool(bridge_status.get("ready")),
                "contentState": bridge_status.get("contentState"),
            },
        )
    if bridge_status is not None and bridge_status.get("latestFrameError"):
        raise MediaServiceError(
            "edge_latest_frame_write_failed",
            "The latest decoded frame cache is unavailable",
            status_code=409,
            detail={"error": bridge_status.get("latestFrameError")},
        )
    latest = Path(config.latest_frame_path).expanduser() if config.latest_frame_path else None
    if latest is None or not latest.exists() or not latest.is_file():
        raise MediaServiceError(
            "edge_latest_frame_unavailable",
            "No latest decoded frame is available for screenshot",
            status_code=409,
            detail={
                "latestFramePathConfigured": bool(config.latest_frame_path),
                "expectedProducer": "media bridge latest-frame writer",
            },
        )
    now = time.time()
    file_age_ms = max(0, int((now - latest.stat().st_mtime) * 1000))
    metric_age_ms = (
        _timestamp_age_ms(str(bridge_status.get("latestFrameWriteAt") or ""))
        if bridge_status is not None
        else None
    )
    max_age_ms = config.latest_frame_max_age_seconds * 1000
    # The file mtime is the authoritative write completion time. Bridge metrics
    # are sampled once per second and can legitimately lag a freshly written file.
    effective_age_ms = file_age_ms
    if effective_age_ms > max_age_ms:
        raise MediaServiceError(
            "edge_latest_frame_stale",
            "The latest decoded frame is stale",
            status_code=409,
            detail={
                "ageMs": effective_age_ms,
                "maximumAgeMs": max_age_ms,
                "latestFramePath": str(latest),
                "metricAgeMs": metric_age_ms,
            },
        )
    payload = latest.read_bytes()
    width, height = _image_dimensions(payload)
    digest = hashlib.sha256(payload).hexdigest()
    root = _media_root(config)
    target_dir = root / "captures" / time.strftime("%Y-%m-%d")
    target_dir.mkdir(parents=True, exist_ok=True)
    suffix = latest.suffix if latest.suffix.lower() in {".jpg", ".jpeg", ".png"} else ".jpg"
    target = target_dir / f"reachy-screenshot-{time.strftime('%Y%m%d-%H%M%S')}{suffix}"
    target.write_bytes(payload)
    relative = target.relative_to(root).as_posix()
    captured_at = (
        str(bridge_status.get("latestFrameWriteAt") or "")
        if bridge_status is not None
        else ""
    ) or datetime.fromtimestamp(latest.stat().st_mtime, UTC).isoformat(timespec="milliseconds")
    return {
        "ok": True,
        "id": _file_id(relative),
        "name": target.name,
        "relativePath": relative,
        "mediaType": _media_type(target),
        "capturedAt": captured_at,
        "frameAgeMs": effective_age_ms,
        "ageMs": effective_age_ms,
        "durationMs": max(0, int((time.perf_counter() - started) * 1000)),
        "metricAgeMs": metric_age_ms,
        "width": width,
        "height": height,
        "sha256": digest,
        "capture": {
            "source": str(latest),
            "path": str(target),
            "sourceFrameAt": captured_at,
        },
    }


def _terminate_process_tree(process: subprocess.Popen[str]) -> None:
    if os.name == "nt" and process.pid:
        subprocess.run(
            ["taskkill", "/PID", str(process.pid), "/T", "/F"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)
        return
    process.terminate()
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait(timeout=5)


def _command_args(command: str) -> list[str] | str:
    if any(token in command for token in ("|", "&", "<", ">")):
        return command
    try:
        parts = shlex.split(command, posix=False)
    except ValueError:
        return command
    cleaned = [part.strip('"') for part in parts if part.strip()]
    return cleaned or command


def _livekit_api_module() -> Any:
    try:
        from livekit import api  # type: ignore
    except Exception as exc:  # noqa: BLE001
        raise MediaServiceError(
            "edge_livekit_api_missing",
            "livekit-api is not installed in the verified native backend runtime",
            status_code=501,
            detail={"dependency": "livekit-api", "error": str(exc)},
        ) from exc
    return api


def _new_livekit_api(
    api: Any,
    config: EdgeBackendConfig,
    *,
    timeout_ms: int | None = None,
) -> Any:
    timeout = None
    if timeout_ms is not None:
        import aiohttp

        timeout = aiohttp.ClientTimeout(total=max(0.25, timeout_ms / 1000))
    return api.LiveKitAPI(
        config.livekit_api_url,
        config.livekit_api_key,
        config.livekit_api_secret,
        timeout=timeout,
    )


async def _close_livekit_api(lkapi: Any) -> None:
    close = getattr(lkapi, "aclose", None)
    if close is not None:
        await close()


def _room_exists(response: Any, room: str) -> bool:
    for item in getattr(response, "rooms", []) or []:
        if _read_attr(item, "name", default="") == room:
            return True
    return False


def _media_process_env(config: EdgeBackendConfig, *, include_secret: bool = False) -> dict[str, str]:
    env = {
        "REACHY_EDGE_ROBOT_DAEMON_URL": config.robot_daemon_url,
        "REACHY_EDGE_LIVEKIT_API_URL": config.livekit_api_url,
        "REACHY_EDGE_LIVEKIT_WS_URL": config.livekit_ws_url,
        "REACHY_EDGE_LIVEKIT_API_KEY": config.livekit_api_key,
        "REACHY_EDGE_LIVEKIT_ROOM": config.livekit_room,
        "REACHY_EDGE_MEDIA_ROOT": config.media_root,
        "REACHY_EDGE_LATEST_FRAME_PATH": config.latest_frame_path,
        "REACHY_EDGE_BRIDGE_SOURCE": config.bridge_source,
        "REACHY_EDGE_DAEMON_ICE_POLICY": config.daemon_ice_policy,
        "REACHY_EDGE_DAEMON_ICE_LOCAL_ADDRESS": "",
    }
    if include_secret:
        env["REACHY_EDGE_LIVEKIT_API_SECRET"] = config.livekit_api_secret
    return env


def _daemon_ice_process_env(config: EdgeBackendConfig) -> dict[str, str]:
    policy = config.daemon_ice_policy
    if policy == "all":
        return {
            "REACHY_EDGE_DAEMON_ICE_POLICY": policy,
            "REACHY_EDGE_DAEMON_ICE_LOCAL_ADDRESS": "",
        }
    if policy != "route_pinned":
        raise MediaServiceError(
            "edge_daemon_ice_policy_invalid",
            "The configured daemon ICE candidate policy is unsupported",
            status_code=500,
            detail={"policy": policy},
        )

    routed_address = _route_local_ipv4(config.robot_daemon_url)
    # The legacy fixed ICE address is diagnostic-only.  Route selection is the
    # sole runtime authority so DHCP changes cannot keep the bridge on a stale
    # local interface.
    local_address = routed_address
    try:
        parsed = ip_address(local_address)
    except ValueError as exc:
        raise MediaServiceError(
            "edge_daemon_ice_local_address_invalid",
            "The daemon ICE local address is not a valid IPv4 address",
            status_code=503,
            detail={"localAddress": local_address},
        ) from exc
    if not isinstance(parsed, IPv4Address) or parsed.is_unspecified or parsed.is_loopback:
        raise MediaServiceError(
            "edge_daemon_ice_local_address_invalid",
            "The daemon ICE local address must be a usable non-loopback IPv4 address",
            status_code=503,
            detail={"localAddress": local_address},
        )
    return {
        "REACHY_EDGE_DAEMON_ICE_POLICY": policy,
        "REACHY_EDGE_DAEMON_ICE_LOCAL_ADDRESS": str(parsed),
    }


def _route_local_ipv4(robot_daemon_url: str) -> str:
    parsed = urlparse(robot_daemon_url)
    host = parsed.hostname or ""
    if not host:
        raise MediaServiceError(
            "edge_daemon_ice_route_unavailable",
            "The robot daemon URL does not contain a routable host",
            status_code=503,
            detail={"robotDaemonUrl": robot_daemon_url},
        )
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.connect((host, 8443))
            address = str(probe.getsockname()[0] or "")
    except OSError as exc:
        raise MediaServiceError(
            "edge_daemon_ice_route_unavailable",
            "Windows could not select an IPv4 route to the robot daemon",
            status_code=503,
            detail={"robotDaemonUrl": robot_daemon_url, "error": str(exc)},
        ) from exc
    return address


def _command_for_kind(config: EdgeBackendConfig, kind: str) -> str:
    if kind == "media_bridge":
        return config.media_bridge_command
    return ""


def _recording_relative_path(room: str) -> Path:
    safe_room = "".join(ch if ch.isalnum() or ch in {"-", "_"} else "-" for ch in room).strip("-")
    return Path("recordings") / time.strftime("%Y-%m-%d") / f"{safe_room}-{time.strftime('%Y%m%d-%H%M%S')}.mp4"


def _is_writable_dir(path: Path) -> bool:
    probe = path / f".reachy-write-test-{uuid4().hex}"
    try:
        probe.write_text("ok", encoding="utf-8")
        probe.unlink()
        return True
    except OSError:
        return False


def _file_id(relative_path: str) -> str:
    import base64

    return base64.urlsafe_b64encode(relative_path.encode("utf-8")).decode("ascii").rstrip("=")


def _media_root(config: EdgeBackendConfig) -> Path:
    return Path(config.media_root).expanduser().resolve()


def _path_from_file_id(root: Path, file_id: str) -> Path:
    import base64

    padded = file_id + ("=" * ((4 - len(file_id) % 4) % 4))
    try:
        relative = base64.urlsafe_b64decode(padded.encode("ascii")).decode("utf-8")
    except Exception as exc:  # noqa: BLE001
        raise MediaServiceError(
            "edge_media_file_id_invalid",
            "Media file id is invalid",
            status_code=400,
        ) from exc
    source = (root / relative).resolve()
    root_resolved = root.resolve()
    if root_resolved not in source.parents:
        raise MediaServiceError(
            "edge_media_file_outside_root",
            "Media file must stay inside the configured media root",
            status_code=400,
        )
    if not source.exists() or not source.is_file():
        raise MediaServiceError(
            "edge_media_file_not_found",
            "Media file was not found",
            status_code=404,
        )
    return source


def _media_category(relative_path: str) -> str:
    first = relative_path.split("/", 1)[0].lower()
    if first in {"recordings", "captures", "archive"}:
        return "recording" if first == "recordings" else "capture" if first == "captures" else "archive"
    return "media"


def _media_type(path: Path) -> str:
    suffix = path.suffix.lower()
    if suffix == ".mp4":
        return "video/mp4"
    if suffix in {".jpg", ".jpeg"}:
        return "image/jpeg"
    if suffix == ".png":
        return "image/png"
    return "application/octet-stream"


def _probe_media_file(path: Path) -> tuple[dict[str, Any], str]:
    ffprobe = shutil.which("ffprobe")
    if not ffprobe:
        return {}, "ffprobe_not_found"
    try:
        completed = subprocess.run(
            [
                ffprobe,
                "-v",
                "error",
                "-show_entries",
                "format=duration,size:stream=codec_name,codec_type,width,height,avg_frame_rate",
                "-of",
                "json",
                str(path),
            ],
            check=True,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=15,
        )
        payload = json.loads(completed.stdout)
    except (OSError, subprocess.SubprocessError, ValueError, json.JSONDecodeError) as exc:
        return {}, str(exc) or exc.__class__.__name__
    streams = payload.get("streams") if isinstance(payload, dict) else None
    streams = streams if isinstance(streams, list) else []
    video = next(
        (stream for stream in streams if stream.get("codec_type") == "video"),
        {},
    )
    audio = next(
        (stream for stream in streams if stream.get("codec_type") == "audio"),
        {},
    )
    format_data = payload.get("format") if isinstance(payload, dict) else {}
    format_data = format_data if isinstance(format_data, dict) else {}
    duration_seconds = _coerce_float(format_data.get("duration"), 0.0)
    size_bytes = _coerce_int(format_data.get("size"), 0)
    return {
        "durationMs": max(0, round(duration_seconds * 1000)),
        "sizeBytes": max(0, size_bytes),
        "videoCodec": str(video.get("codec_name") or "none"),
        "videoWidth": _coerce_int(video.get("width"), 0),
        "videoHeight": _coerce_int(video.get("height"), 0),
        "videoFrameRate": _fraction_value(video.get("avg_frame_rate")),
        "audioCodec": str(audio.get("codec_name") or "none"),
        "hasAudio": bool(audio),
    }, ""


def _fraction_value(value: Any) -> float:
    text = str(value or "")
    if "/" not in text:
        return _coerce_float(text, 0.0)
    numerator, denominator = text.split("/", 1)
    divisor = _coerce_float(denominator, 0.0)
    if divisor == 0:
        return 0.0
    return round(_coerce_float(numerator, 0.0) / divisor, 3)


def _read_attr(value: Any, *names: str, default: str = "") -> str:
    for name in names:
        found = getattr(value, name, None)
        if found:
            return str(found)
    return default


def _mask_secret(value: str) -> str:
    if not value:
        return ""
    if len(value) <= 8:
        return "***"
    return f"{value[:4]}...{value[-4:]}"


def _coerce_int(value: Any, default: int) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def _coerce_float(value: Any, default: float) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def _timestamp_age_ms(value: str) -> int | None:
    if not value:
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=UTC)
        return max(0, int((datetime.now(UTC) - parsed.astimezone(UTC)).total_seconds() * 1000))
    except ValueError:
        return None


def _image_dimensions(payload: bytes) -> tuple[int | None, int | None]:
    if payload.startswith(b"\x89PNG\r\n\x1a\n") and len(payload) >= 24:
        return struct.unpack(">II", payload[16:24])
    if not payload.startswith(b"\xff\xd8"):
        return None, None
    offset = 2
    while offset + 9 < len(payload):
        if payload[offset] != 0xFF:
            offset += 1
            continue
        marker = payload[offset + 1]
        offset += 2
        if marker in {0xD8, 0xD9}:
            continue
        if offset + 2 > len(payload):
            break
        segment_length = struct.unpack(">H", payload[offset : offset + 2])[0]
        if segment_length < 2 or offset + segment_length > len(payload):
            break
        if marker in {
            0xC0,
            0xC1,
            0xC2,
            0xC3,
            0xC5,
            0xC6,
            0xC7,
            0xC9,
            0xCA,
            0xCB,
            0xCD,
            0xCE,
            0xCF,
        }:
            height, width = struct.unpack(">HH", payload[offset + 3 : offset + 7])
            return width, height
        offset += segment_length
    return None, None


def _safe_object_dict(value: Any) -> Any:
    if value is None:
        return None
    to_dict = getattr(value, "to_dict", None)
    if callable(to_dict):
        try:
            return to_dict()
        except Exception:  # noqa: BLE001
            pass
    return str(value)
