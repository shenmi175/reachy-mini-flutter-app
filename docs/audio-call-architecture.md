# Reachy real-time audio call architecture

This file is the production-path inventory for the Windows Flutter application.
It intentionally excludes historical direct-daemon Flutter WebRTC code and
experimental XMOS tuning profiles.

## Canonical paths

| Direction | Owned path |
| --- | --- |
| Operator to robot | Flutter `livekit_client` microphone publication → local LiveKit → Edge native `AudioStream` → Edge GStreamer float/16 kHz stereo appsrc → Opus/RTP → official Reachy daemon WebRTC sink → XMOS-backed robot speaker |
| Robot to operator | XMOS processed microphone → official Reachy daemon WebRTC Opus/RTP → Edge GStreamer decode/resample → Edge native LiveKit audio source (`edge-voice-gateway`, `reachy_robot_audio`) → Flutter remote audio renderer |
| Video | Official daemon H.264 → Edge GStreamer I420 appsink → LiveKit Python RTC → native LiveKit → Flutter; video does not own or mix audio |

## Runtime ownership

- Flutter owns user intent, Windows microphone capture, and the local renderer.
- Windows Edge owns the media lease, PTT state machine, daemon queue cleanup,
  bridge process, LiveKit gateway identities, and diagnostic evidence.
- The bridge owns GStreamer gates and queues, but may not autonomously restore
  robot audio after PTT. Only Edge's explicit `ptt.release` can do that.
- The official Reachy daemon exclusively owns the robot ALSA capture/playback
  devices. This repository does not patch or bypass the daemon.
- XMOS XVF3800 owns robot-side AEC. Flutter/LiveKit capture processing applies
  only to the Windows microphone.

## PTT contract

The only valid sequence is `idle → preparing → active → draining → idle|fault`.
Every operation has one Edge generation and operation id. While `active` or
`draining`, the operator gate and robot publication are mutually exclusive.
Edge calls the official daemon queue clear exactly once per stop, then issues
`ptt.release`. A cleanup failure leaves robot audio suppressed and surfaces a
hard `fault`; there is no timer-based recovery or alternate media path.

## Stable identities and endpoints

- Operator: the Flutter room identity returned by Edge room preparation.
- Robot audio publisher: participant `edge-voice-gateway`, track
  `reachy_robot_audio`, source `microphone`.
- Control: `/api/v1/media/voice/ptt/start`, `/ptt/stop`, baseline diagnostic
  session start/stop, and the asynchronous `/diagnostics/echo-probe` operation.
- Robot control remains the official daemon `/api/media/*` and
  `/api/audio/config/parameter/*` APIs through Edge.

## Evidence

Baseline diagnostics read but do not write XMOS parameters. Each session writes
JSONL under the configured Edge media root at `diagnostics/echo/<sessionId>`.
Raw paired WAV files are written only when the Windows user arms the one-shot
switch before starting that session; it resets after the first probe.

The synthetic echo probe is deliberately narrower than the call path. It sends
a known signal from Edge directly into the daemon speaker path and compares it
with the post-XMOS robot microphone. It measures robot-side acoustic residual
echo only. It bypasses the Windows microphone publication, LiveKit operator
transport, and the normal PTT receiver, so a low probe correlation must never be
reported as proof that PTT is echo-free.

Every real PTT transition also records the operator participant/track SID,
operation id, generation, active AudioStream consumer count, RTC frames
received, appsrc push attempts, successful forwarded frames, emitted RTP
packets, duplicate non-silent frames, queue depth, and discontinuities. A
same-SID duplicate subscription is rejected before a second consumer can start.
Human audible echo is an acceptance failure even when the synthetic acoustic
probe stays below its threshold.

## Co-located operator feedback guard

The real PTT receiver additionally compares the current Windows microphone
window with audio already delivered to the Reachy speaker over delays from 80
to 1000 ms. This protects the robot from a loop that XMOS cannot cancel:
Reachy speaker -> Windows microphone -> LiveKit -> Reachy speaker. The guard is
reset for every PTT generation and reports its correlation, estimated delay,
candidate frames, cancellation frames, gain, and removed RMS ratio.

The guard uses projection cancellation. It subtracts the matched delayed
speaker component from each microphone frame while preserving unmatched
near-end speech. It must never replace the complete frame with silence. A
2026-07-19 real run proved why: transport counters were exactly 1811 received,
1811 appsrc pushes, and 1811 forwarded frames with zero queue overflow, drops,
duplicates, or underruns, but the earlier whole-frame guard muted 690 frames
(6.9 seconds). That guard, not the network or daemon queue, caused sustained
speech to sound intermittent.

## PTT press acceptance

Flutter disables PTT readiness while the previous generation is draining and
restores it only after Edge confirms `idle`, daemon queue cleanup, and robot
audio release. A press during drain is rejected locally with an explicit user
notice instead of racing Edge and appearing to do nothing. Logs distinguish
press accepted, press rejected, start already in flight, Edge failure, and the
measured start acknowledgement latency.

## Daemon CPU interpretation

Reachy daemon CPU is a per-process, single-core-style percentage rather than
whole-machine utilization. On the audited wireless robot (daemon 1.8.4), the
stable idle baseline was about 28-30%, roughly one third of one core; closing
Flutter or stopping Edge changed it by only about 1.6 percentage points. The
daemon was the sole owner of `/dev/snd/pcmC0D0p`, with no Bluetooth/WebRTC
mixer source, queue underrun, overrun, or xrun. A one-shot psutil value can be
much higher (83.6% was observed) and is not by itself proof of overload; use
the Netdata time series and audio gap/xrun counters for that decision.

The Windows service must supervise the real base Python interpreter. Using the
venv redirector under LocalSystem left the interpreter that owned port 8050
alive after WinSW reported `STOPPED`, and repeated restart attempts created a
short-lived process every ~19 seconds. `tools/reachy.ps1 setup` now writes the
base interpreter recorded in `pyvenv.cfg` while retaining the repository venv
site-packages through `PYTHONPATH`. Applying that service change requires one
explicit elevated setup run; it is separate from robot daemon CPU.
