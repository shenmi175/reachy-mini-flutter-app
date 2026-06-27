#!/usr/bin/env bash
set -euo pipefail

AGENT_URL="${REACHY_CONTROL_AGENT_VERIFY_URL:-http://127.0.0.1:8044}"
MIN_VERSION="${REACHY_CONTROL_AGENT_MIN_VERSION:-0.2.0}"

failures=0

note() {
  printf '[verify] %s\n' "$*"
}

fail() {
  failures=$((failures + 1))
  printf '[verify] FAIL: %s\n' "$*" >&2
}

warn() {
  printf '[verify] WARN: %s\n' "$*" >&2
}

require_command() {
  if command -v "$1" >/dev/null 2>&1; then
    note "$1: present"
  else
    fail "$1: missing"
  fi
}

optional_command() {
  if command -v "$1" >/dev/null 2>&1; then
    note "$1: present"
  else
    warn "$1: missing"
  fi
}

fetch() {
  curl -fsS --max-time 5 "$1"
}

version_at_least() {
  python3 - "$1" "$2" <<'PY'
import sys

def parse(value):
    parts = []
    for part in value.split("."):
        try:
            parts.append(int(part))
        except ValueError:
            parts.append(0)
    return tuple(parts + [0] * (3 - len(parts)))

sys.exit(0 if parse(sys.argv[1]) >= parse(sys.argv[2]) else 1)
PY
}

note "checking Control Agent at ${AGENT_URL}"
health_json=""
for _ in $(seq 1 30); do
  health_json="$(fetch "${AGENT_URL}/api/v2/health" || true)"
  if [ -n "${health_json}" ]; then
    break
  fi
  sleep 0.5
done
if [ -z "${health_json}" ]; then
  fail "Control Agent health endpoint is unreachable"
else
  version="$(printf '%s' "${health_json}" | python3 -c 'import json,sys; payload=json.load(sys.stdin); data=payload.get("data", payload) if isinstance(payload, dict) else {}; print(data.get("version", ""))' 2>/dev/null || true)"
  note "Control Agent version: ${version:-unknown}"
  if [ -z "${version}" ] || ! version_at_least "${version}" "${MIN_VERSION}"; then
    fail "Control Agent version must be ${MIN_VERSION} or newer"
  fi
fi

openapi_json="$(fetch "${AGENT_URL}/openapi.json" || true)"
for path in \
  /api/v1/bluetooth/status \
  /api/v1/bluetooth/devices \
  /api/v1/bluetooth/pairing/start \
  /api/v1/bluetooth/pairing/stop \
  /api/v1/audio/routes \
  /api/v1/audio/diagnostics \
  /api/v1/audio/mixer/restart \
  /api/v1/audio/routes/default \
  /api/v1/audio/repair/restart-user-audio
do
  if printf '%s' "${openapi_json}" | grep -Fq "\"${path}\""; then
    note "OpenAPI route present: ${path}"
  else
    fail "OpenAPI route missing: ${path}"
  fi
done

for endpoint in /api/v1/bluetooth/status /api/v1/bluetooth/devices /api/v1/audio/routes /api/v1/audio/diagnostics; do
  if fetch "${AGENT_URL}${endpoint}" >/dev/null; then
    note "endpoint reachable: ${endpoint}"
  else
    fail "endpoint failed: ${endpoint}"
  fi
done

require_command bluetoothctl
require_command bluealsa-cli
require_command bluealsa-aplay
optional_command wpctl
optional_command pw-cli
optional_command pipewire-pulse
optional_command wireplumber

if command -v systemctl >/dev/null 2>&1; then
  if systemctl is-enabled --quiet bluealsa.service; then
    note "bluealsa.service: enabled"
  else
    warn "bluealsa.service is not enabled"
  fi
  if systemctl is-active --quiet bluealsa.service; then
    note "bluealsa.service: active"
  else
    fail "bluealsa.service is not active"
  fi
  if systemctl is-enabled --quiet bluealsa-aplay.service; then
    note "bluealsa-aplay.service: enabled"
  else
    fail "bluealsa-aplay.service is not enabled"
  fi
  if systemctl is-active --quiet bluealsa-aplay.service; then
    note "bluealsa-aplay.service: active"
  else
    fail "bluealsa-aplay.service is not active"
  fi
  if systemctl cat bluealsa-aplay.service 2>/dev/null | grep -Fq -- '--pcm=plughw:CARD=Audio,DEV=0'; then
    note "bluealsa-aplay.service: Reachy speaker PCM override present"
  else
    fail "bluealsa-aplay.service does not route to plughw:CARD=Audio,DEV=0"
  fi
fi

if [ -e /usr/lib/spa-0.2/bluez5/libspa-bluez5.so ] \
  || [ -e /lib/spa-0.2/bluez5/libspa-bluez5.so ] \
  || find /usr/lib /lib -path '*/spa-0.2/bluez5/libspa-bluez5.so' -print -quit 2>/dev/null | grep -q .; then
  note "libspa BlueZ plugin: present"
else
  warn "libspa BlueZ plugin is missing; PipeWire Bluetooth diagnostics may be unavailable"
fi

if grep -qi 'reachymini_audio_sink\|Reachy Mini Audio' /proc/asound/pcm /proc/asound/cards 2>/dev/null; then
  note "Reachy ALSA sink: present"
else
  fail "Reachy ALSA sink reachymini_audio_sink was not found"
fi

if ps -ef | grep -E 'rpicam-vid|ffmpeg|livekit|gst-launch.*rtmp' | grep -v grep >/dev/null; then
  fail "legacy RTMP/LiveKit camera/audio process appears to be running"
else
  note "legacy RTMP/LiveKit process check: clear"
fi

if [ "${failures}" -gt 0 ]; then
  fail "Bluetooth audio readiness check failed with ${failures} issue(s)"
  exit 1
fi

note "Bluetooth audio readiness check passed"
