set +e
echo '=== daemon installed files symbols ==='
grep -RIn --exclude='*.pyc' --exclude-dir='__pycache__' 'media_runtime\|audiblePathReady\|queue_underrun\|bluetooth_buffer\|/api/media/runtime\|audio-mixer' /venvs/mini_daemon/lib/python3.12/site-packages/reachy_mini/daemon 2>/dev/null | head -200
echo '=== agent installed files symbols ==='
grep -RIn --exclude='*.pyc' --exclude-dir='__pycache__' 'media.camera_runtime\|media.bluetooth_audio\|/api/media/runtime\|audio-mixer' /opt/reachy-control-agent/.venv/lib/python*/site-packages/reachy_control_agent 2>/dev/null | head -200
