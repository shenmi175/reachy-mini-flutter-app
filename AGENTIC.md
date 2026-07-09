# AGENTIC.md — Reachy Mini Flutter Project Agent Instructions

## Purpose

This file gives coding agents the stable rules for working in this repository.
It is not a migration roadmap, system architecture document, historical incident log, or feature inventory.
Keep this file short, current, and action-oriented.

When a task conflicts with this file, follow the user's latest explicit instruction and record the conflict in the handoff.
When the task is ambiguous or may affect robot safety, ask before changing behavior.

## Project Goal

Build a maintainable Flutter control application for Reachy Mini, with Windows as the active target first.
The codebase should remain clean enough to support Android/iOS later, but mobile-specific work is not the default unless the user asks for it.

The product must support reliable robot control, visible safety actions, live status, diagnostics/logging, media controls, file/media management, and future extensibility without locking UI code to one transport or one backend implementation.

## Active Scope Defaults

- Active app target: Flutter on Windows.
- Future targets: Android and iOS, only when explicitly requested or when a change naturally improves portability.
- Current real-device integration may use LAN devices and local backend services; do not assume public internet access to robot services.
- Functional requirements live outside this file. Use the current FRD/product requirement document as the source of feature behavior.
- Interface contracts, command IDs, endpoint schemas, and display semantics should be documented in the appropriate project docs when changed.

## Repository Boundaries

### Official Reachy Mini SDK / daemon

- `external/reachy_mini` is an upstream reference and must be treated as read-only for product work.
- Do not add custom daemon endpoints, custom daemon media pipelines, service overlays, or deployment requirements inside `external/reachy_mini`.
- Do not build, install, or restart a custom official daemon wheel unless the user explicitly asks for an upstream restore or comparison task.
- If official daemon behavior is insufficient, implement supported behavior in Flutter/backend/Agent, or document the upstream capability gap. Do not silently patch the daemon.

### Flutter application

- Feature UI must not call HTTP, WebSocket, WebRTC, storage, SSH, platform APIs, or process APIs directly.
- Feature UI talks to feature controllers/services.
- Services own external effects: HTTP, WebSocket, WebRTC, storage, discovery, local platform bridges, SSH, updates, and backend clients.
- Shared widgets must stay domain-neutral.
- Avoid duplicating an existing controller, service, model, endpoint catalog, command client, or logging interface. Extend or reuse existing boundaries first.

### Agent / backend services

- Agent/backend code may aggregate device state, isolate failures, proxy supported commands, and provide desktop/backend-specific orchestration.
- Keep robot-state-changing commands explicit and auditable.
- Keep Agent/backend changes independently testable.
- Do not rely on historical wheel/drop-in deployment paths unless the user explicitly asks for deployment maintenance.

## Media and Control Guardrails

- Camera, microphone, speaker, and WebRTC traffic must be explicit user actions, not automatic background traffic.
- Do not treat the legacy JPEG frame endpoint as the long-term product requirement. It may exist as compatibility or fallback only when the task says so.
- Media UI should depend on a media service/controller abstraction rather than directly binding to a frame URL, WebRTC implementation, or backend transport.
- Control commands must have clear request/ack/error handling. Include command IDs, timeout behavior, and user-visible failure states where applicable.
- Safety controls such as stop, standby, resume, and motor mode changes must remain visible wherever control actions are exposed.
- If a command changes robot state, obtain explicit user confirmation before running it on a real device unless the user has already authorized that exact action in the current task.

## State, Logging, and Diagnostics

- State surfaces should be stable during polling, refresh, reconnect, daemon restart, backend restart, transient network failure, and recovery windows.
- Do not make cards, rows, banners, or controls repeatedly appear/disappear during normal refresh. Keep layout slots stable and update inline state, tone, icons, timestamps, or copy.
- Feature code must write structured events through the shared logging/event-log mechanism already present in the app.
- Diagnostics is the centralized surface for filtering, search, copy/export, raw payloads, and details. Do not create parallel feature-specific log stores unless they consume the shared controller.
- When a real-device UI action fails, collect same-window evidence before patching: Flutter/app log, backend/Agent response, daemon/service log if relevant, robot state, resource state, and visible UI state.

## Product Copy and UX Rules

- New visible UI copy must be localized in both Chinese and English in the same change.
- Technical command IDs, endpoint paths, log keys, and protocol fields may remain in English.
- Prefer clear user-facing states over silent failures: loading, degraded, stale, reconnecting, unsupported, failed, and retryable should be distinguishable.
- Optional subsystem failures must not make the whole robot appear offline when core control/daemon state is still reachable.
- Preserve private-network safety warnings where relevant.

## Security and Network Rules

- Do not expose robot LAN services such as daemon REST/WebSocket/WebRTC, Testbench, or local Agent ports directly to the public internet.
- Do not commit secrets, daemon credentials, cloud tokens, SSH private key contents, proxy credentials, NAS credentials, or signing materials.
- Keep remote-access changes behind explicit user scope and documented security assumptions.
- Treat screenshots, logs, media files, and diagnostics as potentially sensitive.

## Development Workflow

Before changing code:

1. Read this file.
2. Read the user's latest task carefully; it overrides stale project notes.
3. Read the current functional requirement or task document relevant to the feature.
4. Inspect the existing code paths before adding new ones.
5. For daemon/SDK/media/control behavior, check the official upstream docs or `external/reachy_mini` reference before assuming behavior.
6. Identify the smallest coherent change that satisfies the task.

During implementation:

- Make small, reviewable changes.
- Prefer clear interfaces and adapters over hard-coded one-off calls from UI widgets.
- Keep legacy compatibility only when it is explicitly useful and clearly labeled as fallback/deprecated/partial.
- Do not leave runnable experimental paths that contradict the active product direction.
- Update interface docs or requirement notes when command IDs, endpoint paths, state contracts, or visible behavior change.

Handoff must include:

- What changed.
- Files changed.
- Commands/tests run.
- What was not tested and why.
- Known limitations or deferred items.
- Any behavior that requires real-device verification.

## Testing Policy

- Do not run full test suites after every small edit unless the task requires it.
- Run focused checks for the changed area.
- Changes touching safety actions, command payloads, URL building, WebSocket lifecycle, WebRTC/media, platform bridges, logging, connection summaries, or recovery behavior require focused tests and a clear manual verification note.
- Before a release candidate, run full Flutter analysis, unit/widget tests, Windows build, and manual smoke checks.

Windows Flutter network defaults for this development environment:

```powershell
$env:PUB_HOSTED_URL="https://pub.flutter-io.cn"
$env:FLUTTER_STORAGE_BASE_URL="https://storage.flutter-io.cn"
$env:HTTP_PROXY="http://127.0.0.1:10808"
$env:HTTPS_PROXY="http://127.0.0.1:10808"
$env:NO_PROXY="localhost,127.0.0.1,::1"
$env:no_proxy="localhost,127.0.0.1,::1"
```

For `flutter test`, do not let the local proxy intercept the local flutter_tester VM Service WebSocket. Keep `NO_PROXY/no_proxy` for localhost.

## Real-Device Safety Rules

- Never trigger movement, motor mode changes, daemon restart, standby/resume, app launch/stop, audio output, camera/mic start, or network changes on a real robot without explicit user permission for that action.
- If the user reports physical behavior that contradicts logs or counters, treat the physical observation as authoritative and investigate with synchronized logs/diagnostics.
- Do not infer audibility, motion success, or camera usability from counters alone; request or record physical confirmation when needed.

## What Not To Put In This File

Do not add:

- Phase-by-phase migration plans.
- Historical incident timelines.
- One-off smoke-test logs.
- Detailed system architecture diagrams.
- Full feature inventories.
- Long endpoint catalogs.
- Temporary experiments.
- Dated implementation narratives.

Put those in separate requirement, architecture, interface, decision, or handoff documents.

## Information To Ask The User For

Ask only when it changes implementation or safety:

- Permission before real-device state-changing actions.
- Which backend or runtime mode to target when multiple options exist.
- Whether a behavior is required now or deferred.
- Branding, signing, installer, and release identity before release hardening.
- Android/iOS priority once Windows behavior is stable enough to share code safely.
