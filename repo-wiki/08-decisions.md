# Decisions and Conflicts

## 2026-06-27 WebRTC runtime migration decision

- Browser SDK-only implementation cannot be used in Flutter 1:1.
- Decision:
  - Use `flutter_webrtc` with a dedicated abstraction (`FlutterWebRtcRuntime` / `FakeWebRtcRuntime`).
  - Keep `/ws/v2/daemon-webrtc` as the single signaling path for media.
  - Keep monitoring `/ws/v2/live` separate from video/audio sample transport.
- Rationale:
  - Avoid false sessions and phantom states when no peer connection exists.
  - Align with existing daemon ownership model.

## 2026-06-27 SDP normalization decision

- SDP strings must preserve terminal CRLF and cannot be generic-trimmed.
- Decision: add dedicated SDP normalizers and do not use general UI text normalization.
- Rationale:
  - Windows probe showed `setRemoteDescription` failures when CRLF was stripped.
  - This is critical for reliable peer creation.

## 2026-06-28 Daemon-first media architecture

- Decide not to route media through a parallel bridge path.
- Keep daemon as primary media owner and operate only via:
  - Control Agent command model,
  - Daemon-native media mixer.
- Remove alternate bridge worker path and PipeWire/BuleALSA command path in app control.
- Rationale:
  - Prevent speaker ownership conflicts.
  - Keep WebRTC video and media continuity while audio control remains explicit and safe.

## 2026-06-28 WebRTC PTT + gate policy

- WebRTC incoming audio is gated by daemon `media.webrtc_ptt.start/stop`.
- Default camera session keeps incoming remote audio muted; headset/listen modes can unmute.
- PTT status is lifecycle-managed by command/session transitions.
- Rationale:
  - Prevent lingering mic backflow and reduce host echo/ducking issues.

## 2026-06-27 MSVC encoding decision

- Windows C++ toolchain failed with CP936 warning-as-error for plugin source.
- Decision: add `/utf-8` compile flag in project-level Windows CMake before plugin includes.
- Rationale:
  - One boundary fix avoids modifying plugin or pub cache code and stabilizes `flutter build windows`.

## 2026-06-28 Deployment model decision

- Daemon is expected from wheel-based deployment path under `/venvs/mini_daemon`.
- Control Agent uses wheel/service drop-in to avoid source shadowing stale checkout code.
- Rationale:
  - Stable runtime updates and explicit release path for local desktop testing.

## Open conflict tracker

- Media library list/download remains tied to NAS/media-root readiness.
- NAS setup, file browser, app manager, and settings proxy/deployment sections remain desktop-only and incomplete.
- Some route-level parity remains at `Partial` until raw-tab and deferred behaviors are formally completed.

