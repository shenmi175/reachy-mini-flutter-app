# P0-01: Windows Edge Backend Foundation

## Goal

Create a small, locally runnable Windows Edge Backend foundation with
health/status/config/logs endpoints, a request ID and structured error model,
focused validation, and no media pipeline changes.

## Why This Goal Exists

The FRD requires an Edge Gateway direction for state, logs, monitoring, and
future media orchestration. Before any media gateway, Docker, LiveKit, or
Flutter switching work, the backend needs a stable foundation that can report
its own health, expose sanitized configuration, and make failures observable.

## Required Reading Before Editing

- `AGENTIC.md`
- `ReachyMini_功能需求文档_FRD_v0.1_正式版.md`
- `docs/codex-goals/P0-00-goal-index.md`
- `docs/interface-contracts.md`
- Existing backend/Agent code only as a reference, not as a place to add media
  pipeline behavior.

## Current Assumptions

- Windows is the active local development target.
- The backend may run on Windows directly, WSL2, or later a Mac mini/Linux host,
  but this goal only requires a small local Python service.
- The service does not connect to the real robot by default.
- Machine daemon and Control Agent URLs are configuration values only in this
  goal; their connectivity is reported as `not_probed`.
- No runnable fallback implementation is allowed. If a feature is unavailable,
  return a structured status or structured error and record a log event.

## Allowed Changes

- Add `windows_edge_backend/` Python package files.
- Add focused backend tests for P0-01.
- Add `docs/codex-goals/` goal files.
- Update `docs/interface-contracts.md` for the new P0-01 endpoints.

## Forbidden Changes

- Do not modify `external/reachy_mini`.
- Do not change Flutter media behavior.
- Do not add a media gateway, realtime video forwarding, recording, screenshot,
  LiveKit, Docker, WSL2 service management, or public remote access.
- Do not run real robot actions.
- Do not add secrets, tokens, credentials, SSH keys, certificates, or public
  firewall/port exposure.
- Do not add runnable JPEG, local frame worker, or legacy fallback paths.

## Checkpoints

- [x] C1: Create the P0 goal index, status file, and this P0-01 goal card.
- [x] C2: Add a small Windows Edge Backend package with app factory and startup
  entry point.
- [x] C3: Implement health/status/config/logs endpoints under `/api/v1`.
- [x] C4: Implement request ID propagation, structured success envelopes, and
  structured error envelopes.
- [x] C5: Add focused validation covering endpoints, request IDs, sanitized
  config, logs, and errors.
- [x] C6: Update interface contracts and P0 status with validation evidence.

## Endpoint Scope

Required endpoints:

- `GET /api/v1/health`
- `GET /api/v1/status`
- `GET /api/v1/config`
- `PUT /api/v1/config`
- `GET /api/v1/logs`

The service may also expose `GET /` as a lightweight pointer to the API, but it
must not be required by Flutter or tests.

## Validation

Run focused backend checks:

```powershell
python -m compileall windows_edge_backend
python -m unittest discover -s windows_edge_backend/tests -p "test*.py"
```

Do not run real robot actions or media sessions for this goal.

## Done When

- The three required goal docs exist.
- The Windows Edge Backend package can be imported and compiled.
- The app exposes the required `/api/v1` endpoints.
- Every endpoint response includes a request ID.
- Invalid config updates return a structured error envelope and log event.
- Logs endpoint returns structured recent events.
- Status endpoint makes clear that robot daemon/Agent connectivity is configured
  but not probed in P0-01.
- Focused validation commands pass.
- `external/reachy_mini` is unchanged.
- No media pipeline files or behavior are changed by this goal.

## Stop And Ask User When

- A required step needs a real robot action.
- A required step needs public networking, certificates, tokens, or credentials.
- A required step needs a production dependency installation or system service
  installation.
- A required step needs modification of `external/reachy_mini`.
- The backend foundation cannot be implemented without touching media pipeline
  behavior.

## Final Handoff Format

Report:

- Changed files.
- Endpoint behavior.
- Validation results.
- Known gaps.
- Next recommended goal.
