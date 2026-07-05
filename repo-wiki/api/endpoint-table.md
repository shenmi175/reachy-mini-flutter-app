# API Endpoint Table (Curated)

## Agent (primary control plane)

| Method | Path | Note |
|---|---|---|
| GET | `/api/v2/health` | Health check |
| GET | `/api/v2/snapshot` | Primary snapshot feed |
| GET | `/api/v2/modules` | Module inventory |
| GET | `/api/v2/commands` | Control-plane endpoint for commands |
| POST | `/api/v2/commands` | Command execution |
| GET | `/api/v2/cameras` | Camera catalog |
| GET | `/api/v2/media/library/status` | Media library status |
| GET | `/api/v2/media/library/files?limit=100` | Media files list |
| POST | `/api/v2/media/camera/captures` | Camera capture |
| POST | `/api/v2/media/recordings/start` | Start recording |
| POST | `/api/v2/media/recordings/stop` | Stop recording |
| GET | `/api/v2/media/recordings/status` | Recording status |
| GET | `/api/v2/media/stream-quality` | Stream quality metrics |
| GET | `/api/v2/nas/config` | NAS config |
| GET | `/api/v2/nas/status` | NAS status |
| POST | `/api/v2/nas/discover` | NAS discover |
| POST | `/api/v2/nas/mount` | NAS mount |
| POST | `/api/v2/nas/unmount` | NAS unmount |
| POST | `/api/v2/nas/test` | NAS test |
| GET | `/api/v2/operations/{operation_id}` | Long operation status |
| GET | `/ws/v2/live` | Live monitoring websocket |
| GET | `/ws/v2/daemon-webrtc` | WebRTC signaling websocket |

## Daemon

| Method | Path | Note |
|---|---|---|
| GET | `/api/daemon/status` | Runtime status |
| GET | `/api/media/status` | Daemon media status |
| GET | `/api/camera/specs` | Camera specs |
| GET | `/api/state/full` | Full robot state |
| GET | `/api/move/running` | Running move |
| GET | `/api/motors/status` | Daemon motor status |
| GET | `/api/apps/current-app-status` | App status |
| GET | `/api/daemon/robot-app-lock-status` | App lock state |
| GET | `/api/volume/current` | Output volume |
| GET | `/api/volume/microphone/current` | Microphone volume |

## Testbench

| Method | Path | Note |
|---|---|---|
| GET | `/api/connection_status` | Connection |
| GET | `/api/system_stats` | System telemetry |
| GET | `/api/system/metrics` | Detailed metrics |
| GET | `/api/system_processes` | Processes (legacy) |
| GET | `/api/system/processes` | Processes (v2) |
| GET | `/api/daemon_status` | Daemon status |
| GET | `/api/motor_status` | Motor status |
| GET | `/api/continuous_move/status` | Continuous movement |

