# Reachy Phase 1 Real Media Audit

Audit window: 2026-07-10 20:48-21:09 Asia/Shanghai

UI surface: Flutter Windows `Reachy Mini Control`, Media page, controlled through the real application window. Docker and robot evidence were captured in the same audit directory. No media fallback or alternate robot playback path was used.

## Result summary

| Audit id | Target | Verdict | Evidence summary |
| --- | --- | --- | --- |
| MEDIA-INFRA | Redis, LiveKit, Ingress, Egress and Edge API | pass | Four Docker services remained up; Edge health returned OK. |
| MEDIA-LIVE-START | Flutter Start live with `source=daemon` | fail | UI joined the room but stayed at `participants=0 / video=no`. Bridge received two frames, then WHIP rejected `video/x-h264` AVC/high-profile caps as unsupported. |
| MEDIA-NO-JPEG-POLL | No legacy frame polling | pass | No `/api/v2/media/camera/frame` request was found in the audit-window evidence. |
| MEDIA-SCREENSHOT | Flutter Screenshot | fail | UI click created a 1280x720 JPEG, but the file is a uniform green frame rather than the robot camera image. |
| MEDIA-RECORDING | Flutter RoomComposite recording | unavailable | `Start recording` remained disabled because no LiveKit video was visible. A real click attempt dispatched no Egress request; status stayed `room_composite / idle`. |
| MEDIA-LIVE-STOP | Flutter Stop live | fail | Flutter disconnected and returned to LiveKit idle, but the host media bridge remained running until an explicit cleanup API call. |
| AUDIO-LIVEKIT-UI | Flutter Phone audio without bridge | fail | UI changed to `mic=on`, while Edge reported `audioBridge.running=false`; the button does not orchestrate the bridge. |
| AUDIO-LIVEKIT-BRIDGE | Flutter Phone audio with Edge bridge | fail | Daemon WebRTC returned `Peer with ID '' not found`; LiveKit subscription also returned `401 Unauthorized`. No speaker send chain became ready. |
| AUDIO-BT-A2DP | Mate 60 direct Bluetooth A2DP | fail, physical observation missing | 21/21 samples showed A2DP `Running=true`, SBC 44.1 kHz, with no xrun/gap logs. Agent nevertheless reported `audiblePathReady=false`, `machinePathReady=false`, and `audio_stream_not_audible`. No human audible response was supplied. |

## Control evidence

| Audit id | UI action and time | Expected effect | Actual effect |
| --- | --- | --- | --- |
| MEDIA-LIVE-START | Clicked `Start live` at 20:54:02 | Robot H.264 track appears in Flutter | Flutter connected to LiveKit but no participant/video appeared. Bridge stopped producing after two frames with a caps discovery error. |
| MEDIA-SCREENSHOT | Clicked `Screenshot` at 20:59:12 | Current robot frame saved | `reachy-screenshot-20260710-205912.jpg` was written, but signal statistics are constant across the frame and visual inspection shows solid green. |
| AUDIO-LIVEKIT-UI | Clicked `Phone audio` at 20:59:55 | Audio reaches robot speaker | Flutter published its microphone; Edge audio bridge remained stopped. |
| AUDIO-LIVEKIT-BRIDGE | Started bridge as explicit infrastructure, clicked `Phone audio` at 21:01:48 | LiveKit audio reaches daemon speaker | Bridge remained process-alive but its daemon and LiveKit signaling paths failed. |
| MEDIA-RECORDING | Attempted disabled `Start recording` at 21:02:27 | Start RoomComposite Egress | No request was dispatched; Egress remained idle. |
| MEDIA-LIVE-STOP | Clicked `Stop live` at 21:02:58 | Flutter and host bridge stop | Flutter stopped; host bridge did not stop and required cleanup through Edge API. |

## State-source matrix

| Claim | Flutter | Edge/LiveKit | Robot authority |
| --- | --- | --- | --- |
| Live video | `participants=0 / video=no` | Bridge error on unsupported H.264 caps; no published track | Daemon 8443 reachable and camera available; two decoded frame callbacks occurred |
| Screenshot | UI operation completed | Timestamped file created | Saved content is not a valid observable camera scene |
| Recording | Disabled until visible video | `RoomComposite`, idle, no Egress request | Not exercised because upstream video failed |
| LiveKit phone audio | `mic=on` | Bridge stopped or signaling-failed | Daemon speaker send chain not ready |
| Bluetooth audio | Bluetooth tab not used as proof | Agent detected active A2DP PCM but declared path not audible | `bluetoothctl` connected; BlueALSA running; daemon owns `/dev/snd/pcmC0D0p` |

## Defects

| Defect id | Severity | Description |
| --- | --- | --- |
| MEDIA-REAL-001 | P0 | WHIP bridge publishes AVC/high-profile H.264 caps that `whipclientsink` stream discovery rejects. Normalize to a WHIP-compatible RTP/H.264 format/profile before the sink. |
| MEDIA-REAL-002 | P0 | Screenshot branch can persist a uniform green decoded frame and report success. Screenshot readiness must require a valid, changing frame after successful source decode. |
| MEDIA-REAL-003 | P1 | Flutter `Stop live` does not stop the host media bridge, leaving a failed bridge process running. |
| MEDIA-REAL-004 | P0 | Edge Audio Bridge cannot connect to daemon WebRTC when producer peer id is empty and later receives LiveKit `401 Unauthorized`. |
| MEDIA-REAL-005 | P1 | Flutter Phone audio only toggles microphone publication and does not orchestrate or validate Edge Audio Bridge readiness. |
| MEDIA-REAL-006 | P0 | Bluetooth A2DP stream is active, but the official-daemon speaker path is not ready; Agent reports `audio_stream_not_audible`. |
| MEDIA-REAL-007 | P2 | Flutter terminal/device logging did not expose click-window logs through `flutter logs`; only the in-app event log recorded enable/disable and preview-stop events. |
| MEDIA-REAL-008 | P1 | Recording could not be physically tested because realtime video never became visible. The suspected Windows-host versus `/data/reachy-media` Egress path mismatch remains unverified. |

## Evidence index

- `edge-bridge-24s.json`: bridge frames, fps, stdout/stderr and H.264 caps failure.
- `edge-media-phone-audio-ui-only.json`: Flutter microphone enabled while Audio Bridge is stopped.
- `edge-audio-bridge-5s.json` and `edge-audio-bridge-after-ui-mic.json`: daemon peer and LiveKit authorization failures.
- `recording-status-after-disabled-click.json` and `egress-after-disabled-click.log`: no recording dispatch.
- `bluetooth-10min-monitor.log`, `bluetooth-10min-summary.json`, and `agent-audio-diagnostics-mid-a2dp.json`: 10-minute Bluetooth machine evidence.
- `screenshot-ffprobe.json` and `screenshot-signalstats.txt`: screenshot format and uniform-frame evidence.
- `docker-audit-window.log`, `robot-live-start.log`, `robot-livekit-audio.log`, and `robot-after.log`: infrastructure and robot log windows.
- Computer Use screenshots in the task transcript: Media idle, live waiting, firewall prompt, phone audio on, stop-live result, and Overview event log.

## Fallback audit

- Intended video path remained daemon WebRTC -> host GStreamer -> WHIP Ingress -> LiveKit -> Flutter.
- Intended audio paths remained direct A2DP and LiveKit -> Edge Audio Bridge -> official daemon speaker.
- No JPEG polling, `bluealsa-aplay`, PipeWire bypass, direct Flutter Bluetooth playback, alternate SFU, TrackComposite, Participant Egress, or custom recording pipeline was used.
- Failures remained visible as disabled controls, missing tracks, explicit bridge errors, and Agent audio diagnostics.
- Human audible confirmation was requested but not received during this audit, so Bluetooth is not eligible for a pass verdict even though transport continuity was measured.
