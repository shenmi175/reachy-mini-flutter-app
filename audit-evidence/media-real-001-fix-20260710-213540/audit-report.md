# MEDIA-REAL-001 Host Bridge Audit

Audit window: 2026-07-10 21:35-22:07 Asia/Shanghai

## Scope

Only `tools/edge_media_bridge_gst.py` was changed. Flutter, Edge API, recording,
screenshot, audio, and Bluetooth implementations were not changed. The media
architecture remains daemon WebRTC -> host GStreamer -> WHIP -> LiveKit Ingress
-> Flutter `livekit_client`, with no fallback.

## Implementation

- The live branch now submits fixed 1280x720/25 raw I420 video to
  `whipclientsink.video_%u`.
- `whipclientsink.video-caps` remains restricted to H.264; its internal mature
  pipeline owns H.264 encoding, parsing, RTP payloading, and WebRTC negotiation.
- The frame metrics probe is on the final raw pad submitted to `whipclientsink`.
- The prior Bridge-owned H.264 encoder/parser live branch is removed.
- Windows GStreamer wheel environment paths are normalized before importing
  GStreamer. This is required when the Anaconda Edge process launches the
  Anaconda Bridge process: otherwise singular variables such as
  `GST_PLUGIN_SCANNER_1_0` and `GST_REGISTRY_1_0` become `path;path`, the plugin
  scanner cannot start, and `whipclientsink` reports `No caps found`.
- `--check` verifies the raw I420 sink-pad contract, H.264 output restriction,
  an available H.264 encoder, `rtph264pay`, and the existing dependencies.

## Results

| Audit id | Evidence | Verdict |
| --- | --- | --- |
| MEDIA-REAL-001-CHECK | `bridge-check-normalized.txt`: existing `--check` command exits 0 | pass |
| MEDIA-REAL-001-TEST | Edge Supervisor test source reached 348 frames at 25.1 fps after 15 seconds with no current error | pass |
| MEDIA-REAL-001-WHIP | Ingress logged connected WHIP, `edge-media-gateway`, and `video/H264`; LiveKit published a 1280x720 H.264 camera track | pass |
| MEDIA-REAL-001-DAEMON | Edge reported `source=daemon`, about 25 fps, increasing frames and `lastFrameAt`, with no current Bridge error | pass |
| MEDIA-REAL-001-UI | Real Flutter Windows UI `Start live` click at 2026-07-10T14:01:43.157Z changed LiveKit to live, participant=1, video=yes | pass for subscription/control path |
| MEDIA-REAL-002-CONTENT | Flutter video and latest decoded frame remained solid RGB (0,135,0), not the robot camera image | fail |
| MEDIA-REAL-001-NO-POLL | Audit logs contain no `/api/v2/media/camera/frame` request | pass |

## Source Authenticity

- The accepted real run used `source=daemon`, not `source=test`.
- Bridge signaling was `ws://192.168.1.108:8443`.
- A read-only signaling probe listed exactly one daemon producer, named
  `reachymini`; there was no test producer to select.
- Three daemon frame samples taken one second apart had the same SHA-256 and
  were uniformly RGB (0,135,0). LiveKit bitrate was only about 10-12 kbps,
  consistent with the static solid-color content.
- Daemon status reported version 1.8.4, simulation and mockup simulation false,
  wireless camera specs 1280x720@30, and media acquired. These status claims do
  not prove valid camera pixels.

## Verdict

The original `Unsupported caps` / `No caps found` publication defect is fixed:
the unchanged Edge Supervisor can publish both test and daemon sources through
WHIP, LiveKit exposes `edge-media-gateway` with an H.264 track, and Flutter
subscribes to it.

The full real-camera acceptance is not passed because the only daemon producer
delivers or decodes to a static green frame. This is recorded as
`MEDIA-REAL-002` and was not hidden with test data, JPEG polling, another codec,
or another transport. Per scope, no fix for that separate defect was attempted.

The real UI `Stop live` click disconnected Flutter but did not stop the Bridge.
That existing orchestration defect was recorded without implementation changes;
the Bridge was stopped through the Edge API during audit cleanup.

## Evidence Index

- `test-source-normalized-15s.json`
- `daemon-source-30s-samples.json`
- `ui-postclick-60s-edge-samples.json`
- `ui-postclick-edge-status.json`
- `ui-postclick-livekit-ingress.log`
- `ui-postclick-flutter-tail.log`
- `ui-postclick-agent-snapshot.json`
- `daemon-webrtc-producer-list.json`
- `daemon-frame-hashes.json`
- `daemon-frame-pixel-analysis.json`
- `camera-frame-polling-search.txt`
- Real Flutter UI screenshots displayed by the Windows audit at start, live,
  more than 60 seconds live, and stop states.

## Fallback Audit

The intended daemon WebRTC -> raw I420 -> `whipclientsink` -> WHIP -> LiveKit
path was used. No HTTP JPEG realtime loop, test source for the real verdict,
direct LiveKit publisher, alternate codec, or Flutter fallback was used. The
invalid camera content remained visibly green and caused an explicit failure.
