# Settings volume stability and motor self-test audit — 2026-07-18

## Scope

- Keep a user-selected speaker or microphone volume visible while its Agent command and authoritative Overview refresh are pending.
- Add the fixed-parameter `motors.self_test` command and Settings-only UI.
- Execute body, head yaw/pitch, and both antenna checks through the official daemon `POST /api/move/goto` route.
- Restore the original pose and motor mode after normal completion; stop the active move and force motors disabled on cancellation or execution failure.

## Automated and build evidence

| Check | Result |
| --- | --- |
| `flutter analyze` | pass, no issues |
| Flutter full test suite | pass, 208 tests |
| Windows Release build | pass, `build/windows/x64/runner/Release/reachy_mini_flutter.exe` |
| Control Agent full test suite | pass, 310 tests |
| Windows Edge full test suite | pass, 63 tests |

## Contract evidence

| Item | Evidence | Verdict |
| --- | --- | --- |
| Volume pending target | Widget test holds the dragged value across the command-start rebuild and a stale snapshot; completion applies the refreshed authoritative value | machine-evidence-only |
| Volume failure | Widget test returns the slider to the snapshot value and exposes the command failure | machine-evidence-only |
| Single submit | Speaker and microphone widget tests each emit one Agent command on slider release | machine-evidence-only |
| Self-test command | Agent tests assert empty external params, fixed target sequence, `interpolation=minjerk`, official goto UUID polling, safe clipping, and original disabled/enabled mode restoration | machine-evidence-only |
| Blocking | Agent tests reject active official App ownership before enabling motors; implementation also rejects deep standby, unavailable state, managed-app lock, existing moves, and a second self-test | machine-evidence-only |
| Cancellation | Agent test cancels during the first move, sends no later targets, and finishes with motors disabled; Flutter widget test exposes Stop All while self-test is pending | machine-evidence-only |

## Live acceptance matrix

| Audit item | UI control action | Flutter evidence | Edge evidence | Agent/daemon evidence | Robot reaction | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| Speaker slider stability | Not executed on this build | Not collected | Not collected | Not collected | Audible change not yet observed | awaiting-user-acceptance |
| Microphone slider stability | Not executed on this build | Not collected | Not collected | Not collected | No physical reaction expected | awaiting-user-acceptance |
| Gentle motor self-test | Deliberately not clicked without an explicit clear-workspace confirmation | Not collected | Not collected | Not collected | Body/head/antenna movement requires an observer | awaiting-user-acceptance |
| Immediate stop | Deliberately not clicked because no live self-test was started | Not collected | Not collected | Not collected | Later movements must stop and motors must become limp | awaiting-user-acceptance |

## Safety and remaining acceptance

1. Deploy/restart the updated Agent and run the newly built Windows Flutter app.
2. Save the official speaker/microphone values. Change each from the Settings UI, verify the slider does not jump, read back through official daemon status, then restore the original values.
3. Confirm the robot is stable, its surrounding workspace is clear, cables cannot snag, and a person can immediately remove power.
4. From Settings > Motors, confirm **Run gentle self-test**. Observe small smooth motion of body, head yaw/pitch, right antenna, and left antenna; collect Flutter, Edge, Agent, and daemon logs plus before/after pose and motor mode.
5. Repeat and press **Stop now and disable motors** during a step. Verify no later targets are sent and official motor mode is `disabled`.
6. Until the human observer confirms both runs, the motor result remains `machine-evidence-only` / `awaiting-user-acceptance` and must not be reported as passed.
