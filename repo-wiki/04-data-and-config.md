# Data and Config

## Config model

File: `lib/src/core/config/app_config.dart`

### Defaults

- `agentBaseUrl`: `http://192.168.1.108:8044`
- `daemonBaseUrl`: `http://192.168.1.108:8000`
- `testbenchBaseUrl`: `http://192.168.1.108:8042`
- `corePollIntervalMs`: `2000`
- `daemonPollIntervalMs`: `2000`
- `testbenchPollIntervalMs`: `5000`
- `inventoryPollIntervalMs`: `30000`
- `sleepStopCurrentApp`: `true`
- `sleepStopTestbench`: `true`
- `sleepStopAppNames`: `['reachy_mini_testbench']`
- `sleepStopProcessPatterns`: `''`
- `resumeOutputVolume`: `60`

## Persistence

- `ConfigRepository` abstraction + `SharedPreferencesConfigRepository` implementation.
- JSON parsing normalizes values and clamps invalid ranges.
- `fromJson` supports fallback path and relaxed incoming types (`String`/`int`/`double` where reasonable).

## Data boundaries

- Runtime config is loaded on startup and can be updated by controllers/UI.
- Normalized config is persisted when save/update operations are invoked.
- Sensitive values are currently limited to non-secret URLs and polling/behavior knobs.

## Normalization rules

- Poll intervals are clamped to `[500, 120000]`.
- Volumes are clamped to `[0, 100]`.
- Host URLs are trimmed; empty strings are replaced by defaults.
- String lists are deduplicated and trimmed.

