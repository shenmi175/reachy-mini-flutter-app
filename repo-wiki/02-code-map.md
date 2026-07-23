# Code Map

## Top-level areas

| Path | Focus |
|---|---|
| `lib/` | Flutter desktop/mobile client |
| `test/` | Flutter unit and widget tests |
| `windows_edge_backend/` | Edge API, status reconciliation and media orchestration |
| `agent/reachy-control-agent/` | Lightweight robot control and diagnostics Agent |
| `tools/` | Unified runtime, deployment and media bridge tools |
| `windows_native/` | Native LiveKit configuration and Windows service runtime assets |
| `docs/` | Architecture, contracts and audit evidence guidance |

## Flutter modules

| Module | Responsibility |
|---|---|
| `app/` | Shell, routes, copy and service ownership |
| `core/config/` | Edge URL and UI preferences only |
| `core/logging/` | Application and machine event presentation |
| `features/` | Overview, trends, diagnostics, controls, media and NAS pages |
| `services/endpoints/` | Edge and proxied Agent contracts |
| `services/livekit/` | Mature LiveKit client integration |
| `services/runtime/` | Windows Edge service control |

The Flutter app does not contain an Agent camera renderer, daemon WebRTC proxy,
Retired auxiliary-backend client or HTTP JPEG live-video loop.
