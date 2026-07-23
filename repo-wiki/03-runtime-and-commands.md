# Runtime and Commands

## Runtime loops

### 1) Application lifecycle

- `main.dart` sets desktop window size (`1440x980`) and min size (`1080x720`) on Windows.
- `ReachyMiniApp` is launched and creates runtime controllers and transport objects.
- Config load -> start `OverviewController` + websocket controller + machine logs.

### 2) Polling model

- **Core loop**: 2000ms (default) for main state (`agent.snapshot`, health, status).
- **Daemon loop**: 2000ms (default).
- **Inventory loop**: 30000ms (default) for catalog-like payloads (modules, routes, versions, NAS data).
- Polling kind is centrally controlled by endpoint specs and controller config.

### 3) Live and recovery

- `LiveMonitoringController` subscribes topics over websocket (`/ws/v2/live`) and updates live state.
- Fallback and topic-level partial recovery are supported when websocket or payloads degrade.
- `OverviewController` exposes recovery windows for control operations like `daemonRestart` and `agentRestart`.

## Command path

### Base path
- All control actions are sent through `ReachyCommandClient.execute`.
- Transport endpoint: **POST `edgeBaseUrl + /api/v1/robot/agent/api/v2/commands`**.

### Commands enum (`ReachyCommandId`)

- Safety/生命周期: `safety.stop_all`, `robot.deep_standby`, `robot.resume`, `daemon.restart`, `daemon.start`, `agent.restart`.
- Motor controls: `motors.enable`, `motors.disable`, `motors.self_test` (fixed Agent-owned sequence through official daemon `POST /api/move/goto`).
- Audio controls: `audio.read_output_volume`, `audio.set_output_volume`, `audio.set_microphone_volume`, `audio.route_default`, `audio.repair_restart_user_audio`.
- Bluetooth controls: `bluetooth.pairing_start`, `bluetooth.pairing_stop`, `bluetooth.device_trust/connect/disconnect/forget`.
- Bluetooth device management remains in the Control Agent. Bluetooth speaker
  playback is explicitly unavailable until the official daemon exposes a
  maintained audio-only input contract.

### Command envelope

`ReachyCommandRequest` format:

```json
{
  "id": "<command-id-string>",
  "params": { ... }
}
```

### Key recovery rule

- `daemonRestart` and `agentRestart` require temporary recovery window behavior.
- Long timeout case for daemon restart defaults to 210s for command socket handling.

## Command-timeout policy

- Base timeout: 15s.
- `daemonRestart`: 210s (special case).
