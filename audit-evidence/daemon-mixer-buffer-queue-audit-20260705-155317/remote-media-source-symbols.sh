set +e
SP=/venvs/mini_daemon/lib/python3.12/site-packages
echo "=== reachy_mini top packages ==="
find "$SP/reachy_mini" -maxdepth 2 -type d | sort
echo "=== media package files ==="
find "$SP/reachy_mini" -path '*/__pycache__' -prune -o -name '*.py' -print | grep -Ei 'media|audio|mixer|gst|webrtc|runtime|bluetooth|server|pipeline' | sort | head -300
echo "=== mixer/media symbol hits ==="
find "$SP/reachy_mini" -path '*/__pycache__' -prune -o -name '*.py' -print | grep -Ei 'media|audio|mixer|gst|webrtc|runtime|bluetooth|server|pipeline' | while read f; do
  grep -Hn -E 'class .*Mixer|class .*Source|AudioMixer|GstMedia|audio_mixer|queue|Queue|underrun|overrun|buffer|Buffer|bluealsa|bluealsasrc|audiblePathReady|stutterRisk|transport|reconnect|waitingForAudio|lastBufferGap|media_runtime|bluetoothAudio|start_bluetooth|stop_bluetooth|audiosink|appsrc|appsink|audiomixer|queue2|leaky|max-size|latency|buffer-time' "$f"
done | head -700