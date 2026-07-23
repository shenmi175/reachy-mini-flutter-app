# Module: Agent / Backend communication

## Responsibility

- Provide control/telemetry plane communication with Reachy components.

## Backend clients

- Agent: `lib/src/services/http/reachy_http_client.dart` + endpoint specs in `lib/src/services/endpoints/agent_catalog.dart`
- Daemon: `lib/src/services/endpoints/daemon_catalog.dart`

## Protocol split

- Control/command and metadata: Control Agent
- Commands, logs, metrics and Bluetooth device state: Control Agent through Edge
- Camera transport and media storage are owned by Edge and LiveKit, not Agent.
- Optional fields and unsupported status values are handled per endpoint metadata.

## Polling and transport

- Core endpoints use GET polling with source-based intervals.
- Websocket endpoint `/ws/v2/live` for lightweight real-time updates.
- Health and summary states come from the Edge unified snapshot.
