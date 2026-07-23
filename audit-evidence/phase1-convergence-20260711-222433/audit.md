# Phase 1 convergence audit

## Scope

Target question: does the Windows Edge runtime keep media strictly on demand,
provide one canonical Media status source, and expose usable real-video,
screenshot, RoomComposite recording, and Bluetooth controls?

This run opened the real Windows Flutter application `Reachy Mini Control` and
navigated to Media. The robot was not reachable through the bound WLAN route,
so robot-effect controls were unavailable and were not replaced by direct API,
test-source, JPEG, PipeWire, or `bluealsa-aplay` fallbacks.

## State-source matrix

| Surface | Authority | Result |
| --- | --- | --- |
| Video lifecycle and capabilities | Edge `GET /api/v1/media/status` | One source; daemon availability is explicit |
| Audio routes, mixer and volume | Edge `media.audio` | One source; Overview snapshot removed from Media page |
| Bluetooth controller/device/worker | Edge `media.bluetooth` | One source; start/stop capability reason is server-computed |
| Recording | Edge reconciliation with LiveKit Egress/filesystem | RoomComposite retained |
| Rendered remote frame | Local `livekit_client` room handle | Client-local state only |
| Global shell robot connectivity | Existing connection authority | Kept separate from Media runtime |

`status-projection-check.json` proves `/api/v1/status` and
`/api/v1/media/status` returned revision 30 and the same `observedAt`.

## Real UI evidence

- Window: `Reachy Mini Control`, Flutter Windows debug build.
- Control method: Windows UI Automation/real input through the opened app.
- Camera capture: Media page displayed `摄像头源 0`, `实时视频空闲`,
  `Reachy daemon 摄像头当前离线`, and disabled Start/Screenshot/Recording.
- Audio capture: Audio page displayed zero routes, unreported volume, and Agent
  commands unavailable from the Edge audio snapshot.
- Bluetooth capture: Bluetooth page displayed controller unavailable,
  connected devices 0, state disconnected, and disabled playback/pairing.
- No raw `SocketException`, stale Agent WebSocket fallback event, test image,
  or green frame was shown on the Media page.
- The recovered test-source MP4 is now visibly labelled
  `已恢复录像 · 来源未验证`; it is no longer presented as a verified recent
  robot recording.

The screenshots are the Computer Use captures in this task at approximately
22:08-22:12 Asia/Shanghai. They are conversation evidence rather than files in
this directory.

## Control audit

| Audit id | Control | UI state | API/command | Robot evidence | Verdict |
| --- | --- | --- | --- | --- | --- |
| MEDIA-LIVE-START | 启动实时画面 | Disabled; daemon camera offline | `POST /api/v1/media/bridge/start` | WLAN-bound daemon and Agent probes timed out | unavailable |
| MEDIA-LIVE-STOP | 停止实时画面 | Disabled; bridge idle | lease-aware bridge stop | Bridge process 0, lease 0, participant absent | machine-evidence-only |
| MEDIA-SCREENSHOT | 截图 | Disabled; validated live frame required | `POST /api/v1/media/screenshots` | Latest frame stale and unchanged while idle | unavailable |
| MEDIA-RECORDING-START | 开始录制 | Disabled; validated live frame required | RoomComposite Egress start | Robot video unavailable | unavailable |
| MEDIA-BLUETOOTH-START | 启动蓝牙音频源 | Disabled; Agent/device unavailable | `POST /api/v1/media/bluetooth/start` | No bound-LAN Agent response or physical audio | unavailable |
| MEDIA-CAPTURE-SWITCH | 实时视频主开关 | Clicked off at 22:31:08 and on at 22:31:37 | `PUT /api/v1/media/runtime` | `disabled -> idle`, no process/track created | machine-evidence-only |

No disabled robot-effect control was counted as clicked or passed. Navigation
to Media and tab selection were setup actions only. The master switch was the
only real content control executed in this offline run; visible Recent events
contained `Edge live capture disabled` and `Edge live capture enabled`.

## Idle lifecycle evidence

`host-idle-state.json` and `edge-media-status.json` show:

- `captureEnabled=true`, video `idle`, active leases 0.
- Media Bridge process count 0 and `bridge.running=false`.
- LiveKit edge participant and video track absent.
- `latest-frame.jpg` modification time remained unchanged during the five-second
  idle sample.
- One logical Edge service is running. Its WinSW tree contains the venv Python
  launcher plus the real Python interpreter; these are not two Edge backends.
- Docker container memory at this sample was about 60 MiB total; no Flutter app
  or GStreamer Bridge was left running.

## Static and infrastructure results

- Flutter analyze: pass, no issues.
- Flutter tests: 207 passed.
- Flutter Windows Release build: pass.
- Edge tests: 27 passed.
- Agent tests: 397 passed.
- GStreamer bridge `--check`: pass.
- Docker Compose config: pass.
- Edge hash-locked dependency dry-run: pass on Python 3.13.14.
- Agent 0.3.2 wheel dry-run: pass; SHA-256
  `6D525B62A4304372AEC07E119D07485EB97617D1E18295CB23CBF56CB38EA76D`.
- Bluetooth worker readiness is fail-closed: a GStreamer error cannot satisfy
  the startup-ready signal, and the regression is covered by the full Agent
  suite.
- A failed one-shot Bluetooth WebRTC recovery now immediately releases the
  failed pipeline while preserving its structured fault; it cannot retain a
  daemon media session after entering `faulted`.
- Canonical `media.overall` now derives from video, recording, Bluetooth and
  audio substate; a Bluetooth fault or degradation cannot coexist with a
  misleading `ready` aggregate.
- No `/api/v2/media/camera/frame` reference remains in Flutter/Edge/tools.
- Previous test-source infrastructure evidence remains in
  `audit-evidence/phase1-convergence-20260711-210321`; it is not a real-robot
  acceptance result.

## Defects and blockers

| Defect id | Finding | Next action |
| --- | --- | --- |
| PHASE1-REAL-ROBOT-OFFLINE | `192.168.1.108` is `Unreachable` on WLAN; direct bound HTTP probes time out. | Restore robot WLAN, deploy Agent 0.3.2, then rerun all physical controls. |
| PHASE1-REAL-MEDIA-PENDING | Real camera, current-frame screenshot, and real RoomComposite recording cannot be observed. | Run the exact Flutter UI sequence after daemon/Agent recover. |
| PHASE1-BLUETOOTH-PENDING | Ten-minute Mate 60 playback and human audible confirmation are missing. | Run 0/30s/5m/10m samples after Agent 0.3.2 deployment. |

## Fallback audit

- No HTTP JPEG realtime polling.
- No test source used as a real-camera pass.
- No hardware decoder fallback; daemon video contract remains H.264 to
  `h264parse -> avdec_h264`.
- No direct ALSA speaker, PipeWire, `bluealsa-aplay`, or NumPy PCM fallback.
- Recording remains LiveKit RoomComposite Egress.

## Current verdict

`awaiting-user-acceptance` for local runtime convergence.

Real video/screenshot/recording/Bluetooth acceptance is `unavailable` until the
robot is reachable and the user physically confirms image and sound quality.
