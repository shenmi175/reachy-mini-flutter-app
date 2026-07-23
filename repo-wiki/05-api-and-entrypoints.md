# API and Entrypoints

## Runtime boundary

- Flutter stores only the Edge base URL, default `http://127.0.0.1:8050`.
- Agent and daemon addresses are dynamically discovered runtime state; native LiveKit is loopback-only.
- Flutter never receives the LiveKit API secret.

## Edge API

The Windows Edge Gateway is the only Flutter backend. Its stable public surface
contains the unified status, media status, bridge lease, LiveKit token,
screenshot, local splitmux recording, media library and robot proxy endpoints.

## Control Agent API

The Control Agent is reached through the Edge robot proxy. It owns commands,
logs, Netdata metrics, NAS control and Bluetooth device management.

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/v2/health` | Agent and daemon reachability |
| GET | `/api/v2/snapshot` | Robot control snapshot |
| GET | `/api/v2/modules` | Agent module inventory |
| GET | `/api/v2/metrics/recent` | Real Netdata samples |
| GET | `/api/v2/logs/recent` | Machine journal and command events |
| POST | `/api/v2/commands` | Allowlisted control commands |
| GET | `/api/v2/moves` | Move catalog |
| GET | `/api/v2/audio/routes` | Audio route inventory |
| GET | `/api/v2/audio/diagnostics` | Audio diagnostics |
| GET | `/api/v2/bluetooth/status` | Bluetooth state |
| GET | `/api/v2/bluetooth/devices` | Bluetooth devices |
| GET/POST | `/api/v2/nas/*` | NAS status and operations |

The Agent does not process camera frames, record media, proxy daemon WebRTC or
run a Bluetooth speaker bridge.

## Official daemon API

Edge and the Control Agent use the official daemon REST/WebRTC contracts for
robot state, commands and H.264 camera transport. Flutter does not call daemon
endpoints directly.

## Media path

`official daemon H.264 -> host GStreamer I420 appsink -> LiveKit Python RTC VideoSource -> native LiveKit -> Flutter livekit_client`
