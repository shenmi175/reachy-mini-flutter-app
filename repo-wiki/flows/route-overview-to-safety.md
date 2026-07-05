# Flow: Overview → Safety Command → Recovery

## Trigger

- User opens Overview and selects a safety action (for example: `deep_standby`, `resume`, motor disable).

## Sequence

1. UI confirms command requirements.
2. Safety action dispatches to `CommandController` through `ReachyMiniApp`.
3. `OverviewController.beginServiceRecovery` is set for restart-sensitive commands.
4. Command sent via `ReachyCommandClient` to `/api/v2/commands`.
5. Response is parsed into `ReachyCommandResult` and shown in UI snackbar/log.
6. If recovery mode was active:
   - keep/clear service recovery panel based on command success.
7. Overview continues polling and live monitoring to show refreshed health.

## Failure handling

- Connection or timeout failure moves system into degraded state and surfaces:
  - event log entry,
  - recovery suggestion,
  - explicit retry flow in Overview.

