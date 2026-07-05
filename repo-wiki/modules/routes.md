# Module: Routes

## Responsibility

- Route registry and navigation grouping for the shell UI.

## Route definitions (`DesktopRouteId`)

| Route ID | Group | Label (EN) | Label (ZH source) |
|---|---|---|---|
| `overview` | monitor | Overview | 概览 |
| `trends` | monitor | Trends | 趋势 |
| `diagnostics` | monitor | Diagnostics | 诊断 |
| `motors` | control | Motors | 电机 |
| `moves` | control | Moves | 动作 |
| `media` | control | Media | 媒体 |
| `files` | resources | Files | 文件 |
| `apps` | resources | Apps | 应用 |
| `nas` | resources | NAS | NAS |
| `settings` | system | Settings | 设置 |

## Completion state

- Partially implemented: `overview`, `trends`, `diagnostics`, `motors`, `media`.
- Placeholder: `moves`, `files`, `apps`, `nas`, `settings`.
- `DesktopRouteId` selection influences which controllers auto-start.

