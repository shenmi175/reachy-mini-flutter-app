#!/usr/bin/env bash
set -euo pipefail

APP_DIR=/opt/reachy-control-agent
SERVICE=/etc/systemd/system/reachy-control-agent.service
BLUETOOTH_SERVICE=/etc/systemd/system/reachy-bluetooth-audio@.service
ASOUNDRC=/home/pollen/.asoundrc

if ! sudo -n true; then
  echo SUDO_NOPASSWD_REQUIRED >&2
  exit 23
fi

sudo mkdir -p "$APP_DIR"
sudo rsync -a --delete --exclude '.venv' ./ "$APP_DIR/"
sudo chmod +x "$APP_DIR"/deploy/*.sh
sudo python3 -m venv "$APP_DIR/.venv"
if ! sudo "$APP_DIR/.venv/bin/python" - <<'PY'
import fastapi
import httpx
import psutil
import uvicorn
import websockets
PY
then
sudo "$APP_DIR/.venv/bin/pip" install "fastapi>=0.110" "uvicorn[standard]>=0.27" "httpx>=0.27" "psutil>=5.9" "websockets>=12"
fi
sudo rm -f /etc/systemd/system/reachy-control-agent.service.d/wheel.conf
sudo rmdir /etc/systemd/system/reachy-control-agent.service.d 2>/dev/null || true
sudo cp "$APP_DIR/deploy/reachy-control-agent.service" "$SERVICE"
sudo cp "$APP_DIR/deploy/reachy-bluetooth-audio@.service" "$BLUETOOTH_SERVICE"
if [ -f "$ASOUNDRC" ] && ! cmp -s "$APP_DIR/deploy/reachymini-asoundrc" "$ASOUNDRC"; then
  sudo cp -a "$ASOUNDRC" "${ASOUNDRC}.pre-control-agent"
fi
sudo install -o pollen -g pollen -m 0644 "$APP_DIR/deploy/reachymini-asoundrc" "$ASOUNDRC"
if getent group systemd-journal >/dev/null 2>&1; then
  sudo usermod -a -G systemd-journal pollen
fi
printf '%s\n' \
  'pollen ALL=(root) NOPASSWD: /usr/bin/journalctl -u reachy-control-agent.service -u reachy-mini-daemon.service -n 80 --no-pager -o short-iso' | \
  sudo tee /etc/sudoers.d/reachy-control-agent-journal >/dev/null
sudo chmod 0440 /etc/sudoers.d/reachy-control-agent-journal
sudo visudo -cf /etc/sudoers.d/reachy-control-agent-journal
printf '%s\n' \
  'pollen ALL=(root) NOPASSWD: /opt/reachy-control-agent/deploy/bluetooth-player-helper.sh start *' \
  'pollen ALL=(root) NOPASSWD: /opt/reachy-control-agent/deploy/bluetooth-player-helper.sh stop *' \
  'pollen ALL=(root) NOPASSWD: /opt/reachy-control-agent/deploy/bluetooth-player-helper.sh inspect *' | \
  sudo tee /etc/sudoers.d/reachy-control-agent-bluetooth >/dev/null
sudo chmod 0440 /etc/sudoers.d/reachy-control-agent-bluetooth
sudo visudo -cf /etc/sudoers.d/reachy-control-agent-bluetooth
sudo systemctl daemon-reload
if systemctl list-unit-files bluealsa.service >/dev/null 2>&1; then
  sudo systemctl enable --now bluealsa.service || true
fi
if systemctl list-unit-files bluealsa-aplay.service >/dev/null 2>&1; then
  sudo systemctl disable --now bluealsa-aplay.service || true
  sudo rm -f /etc/systemd/system/bluealsa-aplay.service.d/reachy-speaker.conf
  sudo rmdir /etc/systemd/system/bluealsa-aplay.service.d 2>/dev/null || true
fi
systemctl --user mask --now \
  pipewire-pulse.service \
  pipewire.service \
  wireplumber.service \
  pipewire-pulse.socket \
  pipewire.socket 2>/dev/null || true
sudo systemctl daemon-reload
sudo systemctl enable reachy-control-agent.service
sudo systemctl restart reachy-control-agent.service
systemctl status reachy-control-agent.service --no-pager
