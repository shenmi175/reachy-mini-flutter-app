#!/usr/bin/env bash
set -euo pipefail

APP_DIR=/opt/reachy-control-agent
SERVICE=/etc/systemd/system/reachy-control-agent.service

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
