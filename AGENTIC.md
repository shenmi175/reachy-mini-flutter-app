# Reachy Mini Engineering Rules

## Non-negotiable implementation policy

- Before implementing or repairing media, realtime communication, Bluetooth, operating-system integration, deployment, process supervision, or monitoring, search the current official documentation and maintained upstream source. Record the exact supported contract and source before writing implementation code.
- Use an official component or a maintained mature library through its documented contract. Local code may only be the minimum adapter needed to connect those components.
- If no maintained official or mature solution exists, leave the feature explicitly unsupported and document the blocker. Do not write speculative code or invent a transport, codec pipeline, renderer, recorder, Bluetooth stack, state source, polling loop, process manager, or fallback from scratch.
- Do not patch the official Reachy daemon to make product features work. Treat `external/reachy_mini` as a read-only upstream contract.
- HTTP JPEG is allowed only for a single screenshot or an explicit diagnostic. It is never a realtime-video path.
- Test sources may validate infrastructure only. They may never count as real robot acceptance and must not exist in the production start path.

## User observation and decisions

- When physical observation or user judgment is required, present a short mutually exclusive selection dialog through the available user-input UI before waiting. Do not wait for the user to interrupt the task and do not request an unstructured reply.
- Continue machine-side work while that dialog is pending when doing so is safe.
- Logs, counters, tracks, and process state cannot prove audible sound, visible image quality, physical motion, or latency. These outcomes remain `machine-evidence-only` until the user selects a physical observation result.
- Never mark a functional audit complete until the user explicitly accepts the observed behavior.

## Python environment

- All Windows-host Python code in this repository uses the single repository-root `.venv`.
- Do not create `.venv-edge`, module-specific environments, temporary project environments, or install project dependencies into global Python or Conda environments.
- The robot Linux service environment is a deployment boundary. Docker and WSL are external user runtimes and are never Reachy dependencies.
- Keep `.venv` out of Git. Lock dependencies from the repository requirements files.
- If dependencies conflict, make at most two supported compatibility attempts. If both fail, stop and report the exact constraints instead of creating another environment.
- Remove an old environment only after every registered service and launcher has migrated away from it. Never delete the environment of a running service.

## Current architecture

The only production video path is:

`Reachy official daemon H.264 -> Windows Host GStreamer avdec_h264/I420 appsink -> LiveKit Python RTC VideoSource -> native LiveKit Server -> Flutter livekit_client`

- Reachy runs the official daemon plus the lightweight Control Agent.
- The Control Agent owns commands, robot status, logs, and Bluetooth device management. It does not process camera frames or Bluetooth audio, create JPEG video, record video, proxy daemon WebRTC, or own the media library.
- Windows Edge is the logical gateway and the only API/state/configuration boundary used by Flutter. It owns native LiveKit room/token orchestration, the host media Bridge, local splitmux recording, screenshot metadata, the media library, Bluetooth orchestration, and the unified status snapshot.
- Native `livekit-server.exe` and Edge run as separate manual-start WinSW services. Redis, Ingress, Egress, Docker Desktop, and WSL are not production dependencies.
- Flutter stores only `edgeBaseUrl` and UI preferences. It must not contain daemon, Agent, LiveKit secret, media-path, or robot-internal configuration.
- Port `8042` and Reachy Testbench are not part of this product. Do not probe, display, configure, document as active, or depend on them.

## Media lifecycle and resource policy

- Video is strictly on demand. With no active video lease, no Bridge may run. No Bluetooth audio worker may run while the official daemon lacks a documented audio-only speaker contract.
- Use the official daemon `/api/media/acquire`, `/api/media/release`, and `/api/media/status` contracts for daemon media ownership. Acquire before a supported consumer starts and release after the last Edge-owned consumer stops.
- Do not infer daemon availability from media ownership. A reachable daemon with released media is online with media idle, not offline or reconnecting.
- The video Bridge remains `daemon H.264 -> h264parse -> avdec_h264 -> I420 appsink -> LiveKit VideoSource`. The latest-frame queue has capacity one and drops the old frame; it never blocks daemon decoding. No decoder, codec, JPEG, or test-source fallback is allowed.
- BlueALSA may report the phone A2DP capture PCM for device diagnostics only. The current official Reachy daemon has no documented audio-only WebRTC speaker producer, so Bluetooth-to-speaker playback is explicitly unsupported and must not start a worker.
- If a future official WebRTC speaker contract becomes available, adopt its maintained implementation only after a separate architecture review and physical audit. Do not route directly to ALSA speakers or restore the retired custom worker as a fallback.
- Recording uses the existing local GStreamer `splitmuxsink`; it never depends on LiveKit Egress.

## State and UI policy

- Edge `StatusAggregator` is the server-side source of truth. `/api/v1/status` and `/api/v1/media/status` are projections of the same immutable snapshot and share `revision`, `observedAt`, and `configHash`.
- Status GET requests read the cached snapshot. UI refresh must never start media, create workers, mount storage, or trigger robot-side polling storms.
- Optional subsystem failures degrade only that subsystem. They must not make Agent and daemon appear offline or put the whole application into reconnecting state.
- Flutter may keep only client-local presentation facts such as whether a LiveKit renderer has rendered a frame. Backend availability, button abilities, blocked reasons, recording state, Bluetooth state, and media state come from Edge.
- Every displayed metric must expose its real provenance and freshness. Cached or supplemental host data must not be presented as live Netdata history.
- Keep widgets and semantics nodes stable across polling. Update existing labels and values instead of repeatedly replacing whole interactive subtrees.
- All user-visible copy is centralized and localized in the existing copy module.

## Process and deployment policy

- `tools/reachy.ps1` is the single Windows entry point for setup, up, down, restart, status, logs, doctor, and development startup.
- WinSW owns the single Edge service. Edge owns its host Bridge children through a Windows Job Object. Do not run unmanaged duplicate Edge backends.
- Process cleanup must verify runtime identity, executable, working directory, command signature, and parent/service ownership. Never kill by process name alone.
- Reachy does not start, stop, or inspect Docker/WSL except for the one-time, exact-name legacy migration and read-only external-process diagnostics.
- Do not leave orphan Bridge, audio worker, Flutter runner, or stale service process after a test.

## Verification and acceptance

- Real Reachy functional work must follow the `reachy-functional-audit` skill: use the real Flutter UI, preserve Flutter logs, Edge logs, Agent/daemon logs, robot state, and physical observation.
- Video acceptance requires a real camera image, observable scene change, no test frame, no green/frozen frame, and no JPEG polling.
- Screenshot acceptance requires a current Bridge frame. Recording acceptance requires local splitmuxsink output verified with `ffprobe`.
- Bluetooth acceptance requires a connected phone playing for ten minutes plus user confirmation of actual robot-speaker output and continuity.
- Static checks include relevant Python tests, Flutter analyze/tests, Bridge `--check`, dependency checks, and searches proving removed paths are absent.
- Keep the final task state `awaiting-user-acceptance` until the user explicitly confirms acceptance.
