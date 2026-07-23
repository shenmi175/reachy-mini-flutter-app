# Official settings phase 1 audit — 2026-07-18

## Scope

- Device and connection status from the Edge unified status endpoint.
- Official daemon speaker and microphone volume controls through existing Agent commands.
- Official daemon test sound through Edge media ownership coordination.
- Official daemon motor mode through existing Agent commands.

## Automated verification

| Suite | Result |
| --- | --- |
| `flutter analyze` | pass, no issues |
| Flutter full test suite | pass, 201 tests |
| Settings-focused Flutter tests | pass, 36 tests |
| Windows Edge tests | pass, 63 tests |
| Control Agent tests | pass, 305 tests |

## Real runtime evidence

| Audit item | UI action | App/Edge evidence | Agent/daemon evidence | Robot evidence | Verdict |
| --- | --- | --- | --- | --- | --- |
| Device status | Opened Settings > Device and connection in the real Windows Flutter app | UI displayed robot name, hardware ID, WLAN IP, Edge/Agent/daemon versions, independent states and latency from `/api/v1/status` | Edge reported daemon and Agent online | Read-only status; physical reaction not applicable | pass |
| Speaker volume | Activated the real speaker slider at the displayed value | UI entered command-busy state, returned to authoritative 62% | Agent log recorded `Command completed: audio.set_output_volume` with `volume: 62`; official GET returned 62 | No audible reaction expected because the value was unchanged | machine-evidence-only |
| Test sound | Not yet clicked after deployment | Edge OpenAPI now contains `POST /api/v1/audio/test-sound` | Automated Edge tests prove acquire, official call and finally-release order, including busy/error paths | Human audible confirmation required | awaiting-user-acceptance |
| Motor enable/disable | Not executed | UI correctly shows motor mode `disabled`; enable requires confirmation and unsafe states disable the control | Official GET `/api/motors/status` returned `disabled` | Requires user physically present and a clear robot workspace | awaiting-user-acceptance |

## Baseline and cleanup

- Robot: Reachy Mini Wireless at `192.168.1.108`.
- Official daemon: `1.8.4`; Agent: `0.3.45`; Edge: `0.1.0`.
- Original speaker volume: `62`; microphone volume: `100`; motor mode: `disabled`.
- Current official readback after safe UI audit: speaker `62`, microphone `100`, motors `disabled`.
- No motor enable command was sent, and no robot state cleanup is pending.

## Remaining acceptance

1. From the real Flutter UI, change the speaker volume away from 62, verify it with the official GET endpoint, and restore it to 62.
2. From the real Flutter UI, click **Play test sound** and have the user confirm the sound was heard.
3. With the user physically present and the robot workspace clear, execute **enable motors**, confirm daemon/Agent/Edge/Flutter evidence and normal robot behavior, then immediately execute **disable motors**.
4. Restore the baseline values above and attach the final human acceptance outcome.
