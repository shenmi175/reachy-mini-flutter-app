# Business Flows

## 1) Overview initial load

1. App startup loads config.
2. OverviewController starts polling with current config.
3. SnapshotCollector fetches Agent snapshot and core endpoints.
4. Health summary merges Agent/Daemon/Testbench status.
5. UI renders:
   - connection summary
   - quick actions
   - log panel

## 2) Command execution flow (common)

1. UI invokes command controller with `ReachyCommandRequest`.
2. Command controller checks allowlist/retry semantics.
3. `ReachyCommandClient.execute` sends `POST /api/v2/commands`.
4. API result is normalized into `ReachyCommandResult`.
5. Event log and overview state update based on result.
6. If command has recovery mode, the controller updates UI prompts and retry guidance.

## 3) Media camera stream startup (WebRTC)

1. User opens `media` route, selects camera source.
2. User taps **Start**.
3. Media controller:
   - fetches daemon/media status if needed,
   - opens Control Agent websocket `/ws/v2/daemon-webrtc`,
   - performs offer/answer state machine.
4. `flutter_webrtc` is initialized and render surface is attached.
5. User can stop explicitly; audio track gating/cleanup is handled on stop/dispose.

## 4) Safety deep standby + wake

1. User triggers **Deep standby**.
2. App builds stop policy from config (current app + testbench kill list).
3. Command `robot.deep_standby` is sent with stop policy params.
4. Safety recovery mode indicates wake action is available in Overview.
5. User triggers **Wake/resume** via dedicated control action.
6. Resume sets output volume to configured `resumeOutputVolume`.

## 5) Trends route activation

1. User switches to `trends`.
2. Trends controller starts poll + stream adaptation.
3. Data is plotted and KPI tables update.
4. Switching away stops trends polling.

