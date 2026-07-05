set +e
BASE=/venvs/mini_daemon/lib/python3.12/site-packages/reachy_mini/daemon
AGENT=/opt/reachy-control-agent/.venv/lib/python3.12/site-packages/reachy_control_agent
echo "=== date ==="
date -Is
echo "=== daemon package files matching media/audio/gst/mixer/runtime ==="
find "$BASE" -path '*/__pycache__' -prune -o -name '*.py' -print | grep -Ei 'media|audio|mixer|gst|runtime|webrtc|daemon.py|main.py|server' | sort
echo "=== focused symbol hits ==="
find "$BASE" -path '*/__pycache__' -prune -o -name '*.py' -print | xargs grep -Hn -E 'class .*Mixer|AudioMixer|audio_mixer|queue|Queue|underrun|overrun|buffer|Buffer|bluealsa|bluealsasrc|audiblePathReady|stutterRisk|transport|reconnect|waitingForAudio|lastBufferGap|media_runtime|cameraRunning|bluetoothAudio' 2>/dev/null | head -500
echo "=== agent daemon client/command symbols ==="
for f in "$AGENT/clients/daemon.py" "$AGENT/services/command_bluetooth_audio.py" "$AGENT/services/audio_routes.py" "$AGENT/services/modules.py"; do
  echo "--- $f ---"
  sed -n '1,260p' "$f" 2>/dev/null | grep -n -E 'media\.camera_runtime|media\.bluetooth_audio|audio-mixer|runtime|audible|stutter|queue|underrun|bluealsa|bluetooth'
done