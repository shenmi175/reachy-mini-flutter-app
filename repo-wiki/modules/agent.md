# Module: Agent / Backend communication

## Responsibility

- Provide control/telemetry plane communication with Reachy components.

## Backend clients

- Agent: `lib/src/services/http/reachy_http_client.dart` + endpoint specs in `lib/src/services/endpoints/agent_catalog.dart`
- Daemon: `lib/src/services/endpoints/daemon_catalog.dart`
- Testbench: `lib/src/services/endpoints/testbench_catalog.dart`

## Protocol split

- Control/command and metadata: Control Agent
- Runtime telemetry/media/device state: Daemon + Testbench
- Optional fields and unsupported status values are handled per endpoint metadata.

## Polling and transport

- Core endpoints use GET polling with source-based intervals.
- Websocket endpoint `/ws/v2/live` for lightweight real-time updates.
- WebRTC signaling endpoint `/ws/v2/daemon-webrtc` for media sessions.
- Health and summary states are merged into connection summary view for shell-level diagnosis.

