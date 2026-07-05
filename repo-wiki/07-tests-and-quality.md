# Tests and Quality

## Test inventory

- Total Dart test files: **28** (`test/`).
- Broad areas:
  - core (`app_config`, runtime mode, HTTP/url builders, logging)
  - services (command client/models, monitoring adapters, URL builders, websocket/webrtc/runtime operations)
  - features (overview/diagnostics/media/motors/nas/trends controllers and page checks)
  - integration-level behaviors via controller tests

### Representative test files

- `test/core/app_config_test.dart`
- `test/services/commands/reachy_command_client_test.dart`
- `test/services/commands/reachy_command_models_test.dart`
- `test/features/overview/overview_controller_test.dart`
- `test/features/diagnostics/diagnostics_controller_test.dart`
- `test/features/media/media_controller_test.dart`
- `test/features/media/media_models_test.dart`
- `test/features/monitoring/live_monitoring_controller_test.dart`
- `test/features/nas/nas_controller_test.dart`
- `test/services/webrtc/flutter_webrtc_runtime_test.dart`

## Quality model

- Data quality depends on backend payload compatibility.
- Endpoints may return optional/degraded data and should degrade to safe empty UI states.
- Event logs are centralized and searchable; logs are key evidence for command outcomes.
- Route-level quality gate: meaningful UI is required instead of generic placeholders.

## Open quality items

- Real-device payload QA for `trends/processes`, NAS/media-root interpretation, and move preview/control completeness.
- Some manual raw-endpoint coverage still pending for Diagnostics.
- `Placeholder` routes require migration completion and regression coverage before parity completion.

