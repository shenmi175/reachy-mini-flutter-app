# API and Entrypoints

## Backend URLs

- Agent base URL from config: default `http://192.168.1.108:8044`
- Daemon base URL from config: default `http://192.168.1.108:8000`
- Testbench base URL from config: default `http://192.168.1.108:8042`

## Agent API (primary control/control-plane)

### Main paths

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/v2/health` | Health check |
| GET | `/api/v2/snapshot` | Snapshot feed for overview/diagnostics |
| GET | `/api/v2/modules` | Agent module inventory |
| GET | `/api/v2/metrics/catalog` | Metric schema |
| GET | `/api/v2/metrics/summary` | Metrics summary |
| GET | `/api/v2/metrics/recent` | Metrics recent samples |
| POST | `/api/v2/commands` | All control commands (common command envelope) |
| GET | `/api/v2/cameras` | Camera catalog |
| GET | `/api/v2/moves` | Move catalog |
| GET | `/api/v2/audio/routes` | Audio route inventory |
| GET | `/api/v2/audio/diagnostics` | Audio diagnostics |
| GET | `/api/v2/bluetooth/status` | Bluetooth state |
| GET | `/api/v2/bluetooth/devices` | Bluetooth devices |
| GET | `/api/v2/media/library/status` | Media library status |
| GET | `/api/v2/media/library/files?limit=100` | Media library files |
| POST | `/api/v2/media/library` endpoints | Media operations via specialized handlers |
| POST | `/api/v2/media/camera/captures` | Camera capture |
| POST | `/api/v2/media/recordings/start` | Start media recording |
| POST | `/api/v2/media/recordings/stop` | Stop media recording |
| GET | `/api/v2/media/recordings/status` | Recording status |
| GET | `/api/v2/media/stream-quality` | Stream quality stats |
| GET | `/api/v2/nas/config` | NAS config |
| GET | `/api/v2/nas/status` | NAS status |
| POST | `/api/v2/nas/discover` | NAS discovery |
| POST | `/api/v2/nas/mount` | NAS mount |
| POST | `/api/v2/nas/unmount` | NAS unmount |
| POST | `/api/v2/nas/test` | NAS read/write test |
| GET | `/api/v2/operations/{operation_id}` | Long-running operation status |

### Agent websocket

- `/ws/v2/live` — main topic stream (robot/system/media/audi/audio/bt optional selection by route).
- `/ws/v2/daemon-webrtc` — daemon WebRTC signalling for media stream control.

## Daemon API (runtime telemetry and media)

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/daemon/status` | Daemon process/service health |
| GET | `/api/media/status` | Daemon media status |
| GET | `/api/camera/specs` | Camera capabilities/spec |
| GET | `/api/state/full` | Full robot state snapshot |
| GET | `/api/move/running` | Running move state |
| GET | `/api/motors/status` | Motor status |
| GET | `/api/daemon/robot-app-lock-status` | App lock state |
| GET | `/api/apps/current-app-status` | Current app state |
| GET | `/api/apps/list-available/installed` | Installed app list |
| GET | `/api/volume/current` | Output volume |
| GET | `/api/volume/microphone/current` | Mic volume |

## Testbench API (telemetry and low-level state)

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/connection_status` | Testbench connection status |
| GET | `/api/system_stats` | CPU/RAM/Disk overview |
| GET | `/api/system/metrics` | Detailed system metrics |
| GET | `/api/system_processes` | Process snapshot (`v1` style) |
| GET | `/api/system/processes` | Process snapshot (`v2`) |
| GET | `/api/daemon_status` | Testbench daemon status |
| GET | `/api/status` | Robot status |
| GET | `/api/motor_status` | Motor status |
| GET | `/api/continuous_move/status` | Continuous movement status |
| GET | `/api/robot_info` | Robot metadata |
| GET | `/api/camera/list` | Camera list |
| GET | `/api/cameras` | Camera sources |
| GET | `/api/moves/library` | Move library |
| GET | `/api/audio/list` | Audio list |
| GET | `/api/test/last_rotation_result` | Rotation benchmark result |
| GET | `/api/motors/serial_info` | Serial info |
| GET | `/api/motors/presets` | Motor presets |

## Notes

- Some daemon/testbench endpoints are optional and marked with unsupported statuses in catalog config (`404/501` fallback behavior).
- `repo-wiki/meta/repo-scan.md` contains full endpoint inventory with code references.
