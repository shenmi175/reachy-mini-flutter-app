#!/usr/bin/env bash
set -euo pipefail

MOUNT_POINT="/mnt/reachy-media"
MOUNT_UNIT="/etc/systemd/system/mnt-reachy\\x2dmedia.mount"
AUTOMOUNT_UNIT="/etc/systemd/system/mnt-reachy\\x2dmedia.automount"
OPTIONS="rw,_netdev,nofail,x-systemd.device-timeout=10,timeo=14,retrans=2"

fail() {
  echo "$1" >&2
  exit "${2:-2}"
}

validate_mount_args() {
  local protocol="$1"
  local host="$2"
  local export_path="$3"
  local mount_point="$4"
  [[ "$protocol" == "nfs" ]] || fail "nas_protocol_unsupported"
  [[ "$mount_point" == "$MOUNT_POINT" ]] || fail "nas_mountpoint_not_allowed"
  [[ "$host" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,253}$ ]] || fail "nas_host_invalid"
  [[ "$host" != *".."* ]] || fail "nas_host_invalid"
  [[ "$export_path" =~ ^/[A-Za-z0-9._/@:+-]+$ ]] || fail "nas_export_path_invalid"
  [[ "$export_path" != *"/../"* && "$export_path" != *"/.." ]] || fail "nas_export_path_invalid"
}

write_units() {
  local host="$1"
  local export_path="$2"
  mkdir -p "$MOUNT_POINT"
  cat >"$MOUNT_UNIT" <<UNIT
[Unit]
Description=Reachy managed NAS media mount
After=network-online.target
Wants=network-online.target

[Mount]
What=${host}:${export_path}
Where=${MOUNT_POINT}
Type=nfs
Options=${OPTIONS}
TimeoutSec=30

[Install]
WantedBy=multi-user.target
UNIT
  cat >"$AUTOMOUNT_UNIT" <<UNIT
[Unit]
Description=Reachy managed NAS media automount
After=network-online.target
Wants=network-online.target

[Automount]
Where=${MOUNT_POINT}
TimeoutIdleSec=600

[Install]
WantedBy=multi-user.target
UNIT
  chmod 0644 "$MOUNT_UNIT" "$AUTOMOUNT_UNIT"
  systemctl daemon-reload
}

action="${1:-}"
case "$action" in
  mount)
    [[ $# -eq 5 ]] || fail "usage: nas-mount-helper.sh mount nfs host export_path /mnt/reachy-media"
    protocol="$2"
    host="$3"
    export_path="$4"
    mount_point="$5"
    validate_mount_args "$protocol" "$host" "$export_path" "$mount_point"
    write_units "$host" "$export_path"
    systemctl reset-failed 'mnt-reachy\x2dmedia.mount' || true
    systemctl enable --now 'mnt-reachy\x2dmedia.automount'
    systemctl start 'mnt-reachy\x2dmedia.mount'
    systemctl is-active --quiet 'mnt-reachy\x2dmedia.mount'
    ;;
  unmount)
    [[ $# -eq 1 ]] || fail "usage: nas-mount-helper.sh unmount"
    systemctl disable --now 'mnt-reachy\x2dmedia.automount' || true
    systemctl disable --now 'mnt-reachy\x2dmedia.mount' || true
    systemctl stop 'mnt-reachy\x2dmedia.mount' || true
    systemctl stop 'mnt-reachy\x2dmedia.automount' || true
    systemctl reset-failed 'mnt-reachy\x2dmedia.mount' 'mnt-reachy\x2dmedia.automount' || true
    systemctl daemon-reload
    ;;
  *)
    fail "usage: nas-mount-helper.sh mount|unmount"
    ;;
esac
