set +e
echo '=== daemon python files under media/app ==='
find /venvs/mini_daemon/lib/python3.12/site-packages/reachy_mini/daemon -path '*/__pycache__' -prune -o -name '*.py' -print | grep -E 'media|audio|mixer|runtime|app/main|router|server' | head -120
echo '=== daemon symbols narrow ==='
for f in $(find /venvs/mini_daemon/lib/python3.12/site-packages/reachy_mini/daemon -path '*/__pycache__' -prune -o -name '*.py' -print | grep -E 'media|audio|mixer|runtime|app/main|router|server' | head -120); do grep -Hn -E 'media_runtime|audiblePathReady|queue_underrun|bluetooth_buffer|/api/media/runtime|audio-mixer|bluetoothAudio|cameraRunning' "$f"; done | head -200
echo '=== agent symbols narrow ==='
for f in /opt/reachy-control-agent/.venv/lib/python*/site-packages/reachy_control_agent/clients/daemon.py /opt/reachy-control-agent/.venv/lib/python*/site-packages/reachy_control_agent/services/command_bluetooth_audio.py /opt/reachy-control-agent/.venv/lib/python*/site-packages/reachy_control_agent/services/modules.py; do echo ---$f---; grep -Hn -E 'media.camera_runtime|media.bluetooth_audio|/api/media/runtime|audio-mixer' "$f"; done