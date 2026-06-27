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
sudo cp "$APP_DIR/deploy/reachy-control-agent.service" "$SERVICE"
if command -v bluealsa-aplay >/dev/null 2>&1; then
  sudo mkdir -p /etc/systemd/system/bluealsa-aplay.service.d
  printf '%s\n' \
    '[Service]' \
    'ExecStart=' \
    'ExecStart=/usr/bin/bluealsa-aplay -S --pcm=plughw:CARD=Audio,DEV=0 --volume=none' \
    'Restart=always' \
    'RestartSec=2' \
    | sudo tee /etc/systemd/system/bluealsa-aplay.service.d/reachy-speaker.conf >/dev/null
fi
sudo systemctl daemon-reload
if systemctl list-unit-files bluealsa.service >/dev/null 2>&1; then
  sudo systemctl enable --now bluealsa.service || true
fi
if command -v bluealsa-aplay >/dev/null 2>&1; then
  sudo systemctl enable --now bluealsa-aplay.service
  sudo systemctl restart bluealsa-aplay.service || true
fi
sudo systemctl enable reachy-control-agent.service
sudo systemctl restart reachy-control-agent.service
systemctl status reachy-control-agent.service --no-pager
