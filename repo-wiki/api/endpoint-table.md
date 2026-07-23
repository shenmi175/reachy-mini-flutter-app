# API Endpoint Table (Curated)

## Edge (Flutter boundary)

| Method | Path | Note |
|---|---|---|
| GET | `/api/v1/status` | Unified immutable status snapshot |
| GET | `/api/v1/media/status` | Media projection of the same revision |
| PUT | `/api/v1/media/runtime` | Capture master switch |
| POST | `/api/v1/media/bridge/start` | Acquire live-video lease |
| POST | `/api/v1/media/bridge/lease/renew` | Renew live-video lease |
| POST | `/api/v1/media/bridge/stop` | Release lease or force stop |
| POST | `/api/v1/media/screenshot` | Capture latest validated bridge frame |
| POST | `/api/v1/media/recordings/start` | Start local splitmux recording |
| POST | `/api/v1/media/recordings/stop` | Finalize local MP4 recording |
| GET | `/api/v1/media/library` | Edge/NAS media library |
| GET/POST | `/api/v1/robot/agent/*` | Control Agent proxy |

## Control Agent

| Method | Path | Note |
|---|---|---|
| GET | `/api/v2/health` | Health check |
| GET | `/api/v2/snapshot` | Primary robot snapshot |
| GET | `/api/v2/modules` | Module inventory |
| GET | `/api/v2/metrics/recent` | Netdata-backed metrics |
| GET | `/api/v2/logs/recent` | Machine and command logs |
| POST | `/api/v2/commands` | Command execution |
| GET | `/api/v2/bluetooth/status` | Bluetooth controller state |
| GET | `/api/v2/bluetooth/devices` | Bluetooth device list |

Camera, recording, media library and daemon WebRTC proxy endpoints are not
part of the Control Agent.
