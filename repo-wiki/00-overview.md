# Project Overview

## Core purpose

- **Reachy Mini Control** is a Flutter desktop control client for Reachy Mini.
- It consolidates monitoring, telemetry, media, audio/bluetooth control, and safety command actions into one UI shell.
- Data is collected from three backends:
  - **Control Agent** (`192.168.1.108:8044`)
  - **Daemon REST** (`192.168.1.108:8000`)
  - **Testbench REST** (`192.168.1.108:8042`)

## Runtime shape

- Application entry is `lib/main.dart`, which initializes desktop window options on Windows then runs `ReachyMiniApp`.
- `ReachyMiniApp` wires:
  - Config repository and command controller
  - Overview controller (snapshot + recovery mode)
  - Live monitoring controller (WebSocket + fallback)
  - Domain feature controllers: diagnostics, media, NAS, trends, machine logs
  - Shared event log bus
- All user-facing page actions flow through feature controllers and shared services, not scattered network calls inside widgets.

## Route availability status

From `docs/migration-feature-inventory.md`:

| Route | Status |
|---|---|
| `overview` | Partial |
| `trends` | Partial |
| `diagnostics` | Partial |
| `motors` | Partial |
| `media` | Partial (with production-critical runtime decisions stabilized) |
| `moves` | Placeholder |
| `files` | Placeholder |
| `apps` | Placeholder |
| `nas` | Placeholder |
| `settings` | Placeholder |

## What this wiki covers

- Core architecture (app startup → controllers → services → endpoints).
- API surface and polling strategy.
- Command model and safety/recovery behavior.
- Data/config persistence.
- Known implementation gaps and follow-up work.

