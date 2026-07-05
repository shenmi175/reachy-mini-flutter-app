set +e
SP=/venvs/mini_daemon/lib/python3.12/site-packages/reachy_mini
echo "=== mixer/media symbol hits ==="
find "$SP/media" "$SP/daemon/app/routers/media.py" "$SP/daemon/daemon.py" "$SP/daemon/backend/abstract.py" -path '*/__pycache__' -prune -o -name '*.py' -print 2>/dev/null | while read f; do
  grep -Hn -E 'class .*Mixer|class .*Source|AudioMixer|GstMedia|audio_mixer|queue|Queue|underrun|overrun|buffer|Buffer|bluealsa|bluealsasrc|audiblePathReady|stutterRisk|transport|reconnect|waitingForAudio|lastBufferGap|media_runtime|bluetoothAudio|start_bluetooth|stop_bluetooth|audiosink|appsrc|appsink|audiomixer|queue2|leaky|max-size|latency|buffer-time|underrun|running|pushing' "$f"
done | head -n 900
echo "=== key file sizes ==="
wc -l "$SP/media/media_server.py" "$SP/media/media_runtime_gate.py" "$SP/media/audio_gstreamer.py" "$SP/media/audio_base.py" "$SP/media/gstreamer_utils.py" "$SP/daemon/app/routers/media.py" "$SP/daemon/daemon.py"