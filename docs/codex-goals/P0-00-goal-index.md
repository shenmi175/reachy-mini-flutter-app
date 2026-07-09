# P0 Goal Index

This folder breaks the current P0 work into small Codex goals that can be run,
validated, and handed off independently.

## Source Of Truth

- `AGENTIC.md` defines repository boundaries and safety rules.
- `ReachyMini_功能需求文档_FRD_v0.1_正式版.md` defines product requirements.
- `docs/interface-contracts.md` records active endpoint and state contracts.
- The user's latest explicit instruction overrides older P0 drafts where they
  mention runnable fallback behavior.

## Current P0 Rules

- Windows is the active client and local backend target.
- `external/reachy_mini` is read-only.
- Robot-state-changing actions require explicit user permission.
- No public exposure of daemon, Testbench, local Agent, or Edge Backend ports.
- Do not add media pipeline changes unless the active goal explicitly requires
  them.
- Do not keep runnable fallback implementations. When a feature fails or is not
  supported, surface a structured status and log entry instead of silently
  switching to an older path.

## Goal Order

| Goal | Status | Purpose |
|---|---|---|
| `P0-01-windows-edge-backend-foundation.goal.md` | active | Create a small Windows Edge Backend foundation with health, status, config, logs, request IDs, and structured errors. |

## Not In P0-01

- Flutter backend switching.
- Realtime video or media gateway work.
- JPEG, local frame worker, or other fallback paths.
- Docker, WSL2, LiveKit, remote access, token service, or mobile clients.
- Real robot movement, daemon restart, standby/resume, microphone/camera start,
  audio output, or network changes.

## Validation Discipline

Each goal must list focused validation commands. Passing validation must prove
the active goal only; it must not be treated as proof that later P0 goals are
complete.
