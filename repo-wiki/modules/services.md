# Module: Services

## Responsibility

- Encapsulate network, persistence, runtime session, and utility operations for features.

## Service groups

| Service | Path | Responsibility |
|---|---|---|
| HTTP client | `lib/src/services/http/` | Request/response, timeout, parse, metadata |
| Commands | `lib/src/services/commands/` | Command enum/builders/execute client |
| Endpoints | `lib/src/services/endpoints/` | Endpoint catalog and polling strategy metadata |
| Monitoring | `lib/src/services/monitoring/` | Snapshot collection and live state models |
| Storage | `lib/src/services/storage/` | Config persistence (`SharedPreferences`) |
| Websocket | `lib/src/services/websocket/` | Transport abstraction for `/ws/v2/live` |
| WebRTC | `lib/src/services/webrtc/` | Native media session runtime abstraction and SDP handling |
| Operations | `lib/src/services/operations/` | Long-running operation coordination |

## Core service flows

- Poll loop reads endpoint catalog entries and writes normalized controller state.
- Websocket transport emits deltas for live telemetry and fallback coverage.
- Command service sends safe command envelopes and interprets command response payload.
- Config repository serializes config with validation and fallback rules.

