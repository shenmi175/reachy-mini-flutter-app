#!/usr/bin/env bash
set -euo pipefail

action="${1:-}"
case "$action" in
  start|stop)
    address="${2:-}"
    if [[ ! "$address" =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]]; then
      echo INVALID_BLUETOOTH_ADDRESS >&2
      exit 2
    fi
    unit="reachy-bluetooth-audio@${address}.service"
    systemctl "$action" "$unit"
    ;;
  inspect)
    pid="${2:-}"
    if [[ ! "$pid" =~ ^[1-9][0-9]*$ ]] || [[ ! -d "/proc/$pid/fd" ]]; then
      echo INVALID_PLAYER_PID >&2
      exit 2
    fi
    if [[ "$(cat "/proc/$pid/comm" 2>/dev/null || true)" != "bluealsa-aplay" ]]; then
      echo PLAYER_PROCESS_MISMATCH >&2
      exit 3
    fi
    for fd in /proc/"$pid"/fd/*; do
      target="$(readlink "$fd" 2>/dev/null || true)"
      if [[ "$target" =~ ^/dev/snd/pcmC[0-9]+D[0-9]+p$ ]]; then
        printf '%s\n' "$target"
      fi
    done | sort -u
    ;;
  *) echo INVALID_ACTION >&2; exit 2 ;;
esac
