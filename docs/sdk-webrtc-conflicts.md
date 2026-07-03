# SDK And WebRTC Conflict Register

This document tracks migration conflicts between the source React/Tauri app,
the official `pollen-robotics/reachy_mini` SDK/daemon model, and the Flutter
Windows target. Keep conflicts here instead of burying them in TODO comments.

## Current Official SDK Baseline

- Local official SDK reference: `external/reachy_mini`.
- Official agent guide: `external/reachy_mini/AGENTS.md`.
- REST API docs: `external/reachy_mini/docs/source/API/rest-api.mdx` and
  `external/reachy_mini/docs/source/API/daemon.mdx`.
- Media docs: `external/reachy_mini/docs/source/SDK/media-architecture.md`.
- JavaScript SDK docs: `external/reachy_mini/docs/source/SDK/javascript-sdk.md`.

Official architecture notes that matter for this migration:

- The daemon owns camera and audio hardware through `GstMediaServer`.
- Remote media is WebRTC from the daemon; local media uses daemon IPC/GStreamer.
- Browser JS apps use `@pollen-robotics/reachy-mini-sdk` with browser
  `RTCPeerConnection`, `MediaStream`, and `<video>` rendering.
- REST and the JS SDK WebRTC data channel are sibling transports into the same
  daemon command backend. Flutter should not invent a second command model.

## Conflict: Browser WebRTC Cannot Be Ported 1:1 To Flutter Windows

Status: resolved for the Windows Flutter implementation in Phase 6B; real
Reachy video smoke is still a manual validation item.

Source implementation:

- `F:\project\reachu-mini-app\desktop-control\src\features\media\useDaemonWebRtcSession.ts`
- `F:\project\reachu-mini-app\desktop-control\src\services\webrtc\daemonWebRtcClient.ts`
- `F:\project\reachu-mini-app\desktop-control\src\features\media\page.tsx`

Conflict:

- The source app relies on browser globals: `RTCPeerConnection`, `WebSocket`,
  `MediaStream`, and an HTML `<video>` element.
- Flutter Windows has no built-in WebRTC media renderer. It needs a native
  plugin such as `flutter_webrtc`, plus Windows packaging validation and a
  separate video widget lifecycle.
- Opening `/ws/v2/daemon-webrtc` without a real peer connection would create a
  misleading half-session and can disturb daemon media state.

Phase 6 handling:

- The Flutter Media page shows camera status, camera sources, the daemon WebRTC
  signal path, and explicit Start/Stop controls.
- Pressing Start records a clear deferred/runtime-unavailable state and event
  log entry. It does not auto-open the WebRTC socket or send fake SDP.
- The video surface remains an explicit Phase 6B gap, not a hidden placeholder.

Phase 6B handling:

- Added `flutter_webrtc 1.5.2` behind `services/webrtc`, with
  `FlutterWebRtcRuntime` and `FakeWebRtcRuntime` so UI code does not depend on
  plugin types directly.
- Added a non-Reachy runtime probe that initializes `RTCVideoRenderer`, creates
  a native `RTCPeerConnection`, adds a recv-only video transceiver, then closes
  and disposes both resources.
- Ported the source signalling state machine to Control Agent
  `/ws/v2/daemon-webrtc`: `welcome`, `list`, `sessionStarted`,
  `startSession`, `peer`, SDP answer, ICE forwarding, and `endSession`.
- Added lifecycle tests before enabling real video traffic. Initial Phase 6B
  stopped on route change; this was changed after real use showed operators
  need camera continuity while inspecting other pages. Current rule: Stop and
  app/controller dispose end the WebRTC session; route/tab changes keep the
  session alive.
- Windows validation passed `flutter build windows` and `flutter run -d
  windows` after the MSVC UTF-8 build fix below.

Remaining follow-up:

- Manual real-device video smoke: open Media > Camera, wait for runtime ready,
  click Start, confirm first frame or a clear WebRTC error, then Stop.
- Capture still remains disabled until live frame capture is validated.

2026-06-27 Flutter Windows SDP probe:

- A one-shot Windows Flutter probe fetched a real Control Agent
  `/ws/v2/daemon-webrtc` offer from `192.168.1.108`, created a native
  `RTCPeerConnection`, set the remote offer, created an answer, and set the
  local description successfully.
- The same probe reproduced the app screenshot failure exactly when the SDP
  string was passed through generic `trim()` first:
  `Unable to RTCPeerConnection::setRemoteDescription: Invalid type or sdp`.
- Root cause: SDP payloads are protocol text and must preserve the terminal
  CRLF from daemon/GStreamer. Normal UI string normalization must not be reused
  for SDP fields.
- Flutter fix: `DaemonWebRtcSignalMessage` preserves raw SDP strings, and
  `normalizeReachyDaemonOfferSdp(...)` restores terminal CRLF before calling
  `flutter_webrtc`. The normalizer also removes `a=rtcp-mux-only` as a harmless
  compatibility guard while keeping `a=rtcp-mux`, H264, Opus, and datachannel
  lines intact.

2026-06-27 device signal probe:

- `ws://127.0.0.1:8443` on the robot returns `welcome`, `list`, a producer
  named `reachymini`, `sessionStarted`, and a `peer` message with an SDP offer.
- Control Agent `/ws/v2/daemon-webrtc` forwards the same message flow.
- Control Agent `/ws/v2/live?topics=robot,system,media` returns an initial
  snapshot plus `robot` and `system` frames. Phase 6C extends the Media route
  subscription to lightweight `media,audio,bluetooth` status topics only.
- The earlier 404 screenshots were from an older running Flutter process that
  was still connecting with the previous media topic set; current Flutter code
  keeps video on `/ws/v2/daemon-webrtc` and does not use `/ws/v2/live` for
  camera or audio sample transport.

Current transport decision:

- Keep telemetry and WebRTC separate. `/ws/v2/live` carries lightweight
  monitoring/status topics; camera video and audio media samples use daemon
  WebRTC through `/ws/v2/daemon-webrtc` only after an explicit Start action.
- The Media route may subscribe to lightweight `audio` and `bluetooth` status
  topics now that Agent topic-level isolation exists. These topics must remain
  status/control diagnostics only and must not become a second audio stream
  path.
- If audio/Bluetooth status collectors degrade, they must surface as topic or
  snapshot diagnostics without closing WebRTC video or global live monitoring.

## Conflict: Phone Bluetooth Music Vs Daemon-Owned Media Hardware

Status: active boundary; not solved by adding another direct ALSA route.

Observed on `192.168.1.108`:

- Phone `Mate 60 RS | ULTIMATE DESIGN` connects successfully and exposes a
  BlueALSA A2DP stream.
- `bluealsa-aplay.service` is active, but its journal repeatedly reports
  `Couldn't open ALSA playback PCM: Open PCM: Device or resource busy`.
- `fuser /dev/snd/*` shows the official daemon process holding
  `/dev/snd/pcmC0D0p` and `/dev/snd/pcmC0D0c`.
- Daemon `/api/media/status` reports media available and not released.

Conflict:

- The official SDK model says daemon `GstMediaServer` owns camera and audio
  hardware while media is active.
- BlueALSA direct playback to `plughw:CARD=Audio,DEV=0` competes for the same
  speaker PCM as daemon media.
- Releasing daemon media would let an external BlueALSA/ALSA path open the
  speaker, but it would also stop daemon-owned camera/audio WebRTC and conflicts
  with the requirement that video keeps streaming across app pages.

Current handling:

- Agent diagnostics now inspect local `/proc/*/fd` usage of the Reachy speaker
  PCM and return `reachy_speaker_output_busy` plus `outputUsers` instead of
  reporting the Bluetooth route as audible just because BlueALSA is active.
- Flutter should treat Bluetooth phone music as connected/streaming but not
  audible when daemon media holds the speaker.
- Do not auto-call `/api/media/release` from Bluetooth repair actions while a
  camera/WebRTC session is expected to remain available.
- Phase 6E removes the Phase 6D SDK bridge entirely. `bluetooth_audio_bridge_worker`,
  Agent `BluetoothAudioBridgeService`, `bluetooth.audio_bridge_*` commands, and
  Flutter bridge UI are deleted.
- Normal mode is daemon-native mixer only:
  `bluealsasrc -> audioconvert/audioresample -> audiomixer -> Reachy speaker`.
  WebRTC incoming voice and daemon sound playback feed the same mixer. Agent
  only proxies daemon REST and does not start a media worker.
- Phase 6F keeps the single daemon mixer route and removes latency buildup
  rather than adding another fallback. Realtime source branches use short/leaky
  queues and fixed caps; mixer status exposes latency, queue level, dropped
  buffers, active source count, overload state, and source priority.
- WebRTC incoming audio is gated by daemon PTT state. Flutter sends
  `media.webrtc_ptt.start` only while the operator is actively speaking and
  `media.webrtc_ptt.stop` on release/Stop/dispose. Daemon drops incoming audio
  frames while PTT is inactive, preventing a persistent video session from
  accumulating a hidden microphone backlog.
- The robot deployment path is now wheel-based. Daemon runs from
  `/venvs/mini_daemon`; the old daemon overlay drop-in must stay disabled.
  Agent runs from its venv wheel and uses a service working-directory drop-in
  so stale `/opt/reachy-control-agent/reachy_control_agent` source cannot
  shadow new command code.
- 2026-06-28 strict cleanup: runnable alternate media paths are removed rather
  than kept as fallback. Local `GStreamerAudio` now raises an explicit error;
  Agent does not expose PipeWire routes or `wpctl`/`pw-cli` allowlisted commands;
  BlueALSA PCM presence is diagnostics only and does not mark a Bluetooth device
  connected. A missing daemon mixer, missing BlueALSA PCM, missing Reachy ALSA
  sink, or failed WebRTC mic capture must surface as an error.
- 2026-06-28 API smoke on the real robot: after connecting phone
  `C8:68:DE:49:E8:08`, `media.bluetooth_audio.start` reported daemon mixer
  `running=true`, `bluetooth.active=true`, `audiblePathReady=true`,
  `outputBusy=false`, and speaker ownership by the daemon process only.
  `media.webrtc_ptt.start` changed the Bluetooth source to
  `ducked=true/dropReason=ptt`; `media.webrtc_ptt.stop` plus
  `media.audio_mixer.clear` restored `ducked=false`.

Follow-up direction:

- The accepted long-term direction is this single daemon GStreamer graph.
  Do not reintroduce SDK media push workers, direct `bluealsa-aplay` speaker
  mode, or an alternate speaker owner as fallback.
- PTT priority is daemon-side. If Bluetooth and PTT conflict, prefer duck/drop
  and low latency over mixing all queued audio. Remaining work is subjective
  output level, distortion, duck/drop, and latency tuning after real-device
  smoke.

## Conflict: Local PC Echo When WebRTC Audio Is Played

Status: mitigated in Phase 6D; subjective PC-speaker echo smoke remains manual.

Observed:

- Camera video can start successfully, but enabling or receiving WebRTC audio
  may create noise/echo on the Windows PC.
- The robot media stack includes echo handling for the robot audio path, but
  that does not automatically cancel a user's PC speaker -> PC microphone loop.

Conflict:

- Official media design streams camera plus audio over WebRTC.
- The Flutter Windows app currently needs operator-style camera monitoring more
  than automatic remote audio playback.
- Playing robot microphone audio through PC speakers by default is risky,
  especially before two-way audio and local capture policy are explicit.

Phase 6D handling:

- Default camera start is PTT mode: PC mic disabled and remote audio muted.
- Listen-only and headset modes explicitly unmute remote audio; remote audio
  can also be muted without stopping video.
- PC microphone capture is explicit through PTT press/hold or headset mode.
- Local mic capture requests `echoCancellation`, `noiseSuppression`, and
  `autoGainControl` through `flutter_webrtc`. Do not assume robot-side AEC fixes
  local PC acoustic echo; headset mode remains the recommended full-duplex
  strategy.

Phase 6F handling:

- PTT release now sends a daemon stop gate and flushes incoming audio; it should
  not leave a long-running WebRTC incoming audio branch while video continues.
- Flutter must add a disabled local audio track before answering the daemon
  offer. A session negotiated with audio `recvonly` cannot later become PTT by
  simply enabling a track; it needs a new negotiation/session. The current
  Flutter controller therefore keeps the negotiated sender across listen-only
  mode changes and releases it only on Stop/dispose.
- Headset continuous mode remains explicit and higher load. If PC speakers are
  used instead of a headset, WebRTC AEC/NS/AGC can reduce but not guarantee
  removal of the local speaker-to-microphone echo loop.
- Future remote access and AI inference should consume daemon WebRTC/video or a
  dedicated inference stream derived from daemon media ownership. Do not add a
  second Flutter-to-robot raw audio path for echo workarounds.

2026-06-28 real-device finding:

- Daemon logs showed a Windows client answer with audio `a=recvonly`; that
  explains PTT being visible in the UI but not producing robot-side incoming
  audio. The fix is negotiation lifecycle, not a second audio transport.
- During Bluetooth music plus live video, daemon mixer status reported
  Bluetooth active with `queueLevel=0` and `droppedBuffers=0`; BlueALSA used
  about 1-2% of one core. Agent live polling was lowered and deployed through
  the wheel path after an initial source-copy deploy did not affect the running
  wheel package.

Current non-WebRTC media blocker:

- Media Library is degraded because `/mnt/reachy-media` is a systemd autofs
  placeholder for `192.168.2.2:/volume3/reachy-media` and is not mounted.
- Agent Media Library status/files now detect the autofs placeholder without
  triggering NFS and return `media_root_automount_not_ready` quickly.
- This does not block Camera WebRTC, Audio, Bluetooth, or live monitoring. NAS
  configuration and media download/export stay in later desktop-only phases.

## Conflict: MSVC CP936 Treats Plugin UTF-8 Source Warning As Error

Status: resolved in project CMake for Windows x64.

Conflict:

- On this Chinese Windows environment, `flutter build windows` initially failed
  in the generated `flutter_webrtc_plugin.vcxproj`.
- MSVC emitted C4819 for plugin C++ files containing characters not
  representable in code page 936, and the generated project treats warnings as
  errors (`/WX`).

Phase 6B handling:

- `windows/CMakeLists.txt` now adds `/utf-8` for MSVC before Flutter/plugin
  subdirectories are included.
- This keeps the fix at the project build boundary and avoids editing generated
  plugin symlinks or pub cache contents.

## Conflict: Official SDK Host Shell Vs Local Desktop Control App

Status: architectural difference; not blocking Phase 6.

Official JS apps use the host shell, Hugging Face OAuth, robot picker, central
signalling, and an iframe app contract. The Flutter Windows app is a LAN/VPN
desktop control surface that talks to a local Control Agent and daemon.

Phase 6 handling:

- Keep the desktop path local: Control Agent `/api/v2/*` and daemon-owned
  media/REST semantics.
- Do not add Hugging Face OAuth or central signalling to the Windows desktop
  app in this phase.
- Keep ports `8000`, `8042`, `8044`, and `8443` private to LAN/VPN.

Follow-up direction:

- Revisit central signalling only when Android/iOS or remote user sharing is
  active scope.
- Keep Flutter command payloads aligned with daemon REST/SDK command names.
