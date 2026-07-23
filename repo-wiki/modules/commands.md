# Module: Commands

## Responsibility

- Define reachable command IDs and request builders for safety/media/audio/bluetooth/motor control.

## Core command IDs

### Safety / lifecycle

- `safety.stop_all`
- `daemon.start`
- `daemon.restart`
- `agent.restart`
- `robot.deep_standby`
- `robot.resume`

### Motor controls

- `motors.enable`
- `motors.disable`
- `motors.self_test`

### Audio controls

- `audio.read_output_volume`
- `audio.set_output_volume`
- `audio.set_microphone_volume`
- `audio.route_default`
- `audio.repair_restart_user_audio`

### Bluetooth controls

- `bluetooth.pairing_start`
- `bluetooth.pairing_stop`
- `bluetooth.device_trust`
- `bluetooth.device_connect`
- `bluetooth.device_disconnect`
- `bluetooth.device_forget`

### Media controls

- `media.bluetooth_audio.start`
- `media.bluetooth_audio.stop`
- `media.bluetooth_audio.status`
- `media.webrtc_ptt.start`
- `media.webrtc_ptt.stop`
- `media.clear_incoming_audio`
- `media.audio_mixer.clear`

## Command request format

```dart
ReachyCommandRequest(commandId, params: {...})
```

### Example builders

- `buildSleepPolicyParams(config)` for deep standby.
- `buildMotorModeCommand(ReachyMotorMode.enabled|disabled)`
- `buildMotorSelfTestCommand()`; fixed empty params, 30-second Flutter timeout
- `buildAudioVolumeCommand(AudioVolumeTarget.output|microphone, volume)`
- `buildBluetoothDeviceCommand(action, address)`
- `buildWebRtcPttCommand(active: bool)`

## Command execution contract

- All command requests are sent to `/api/v2/commands` as POST body.
- `ReachyCommandClient` maps response payloads and exposes `ReachyCommandResult`.
