set +e
echo '=== date ==='
date -Is
echo '=== bluealsa last 30min ==='
journalctl -u bluealsa.service --since=-30min --no-pager -o short-iso | tail -n 260
echo '=== bluetooth last 30min ==='
journalctl -u bluetooth.service --since=-30min --no-pager -o short-iso | tail -n 180
echo '=== daemon media/audio last 30min ==='
journalctl -u reachy-mini-daemon.service --since=-30min --no-pager -o short-iso | grep -Ei 'audio mixer|Bluetooth audio|bluealsa|GStreamer|gstreamer|underrun|overrun|gap|alsa|transport|audio source|error|warning|QoS|qos' | tail -n 260
echo '=== agent audio last 30min ==='
journalctl -u reachy-control-agent.service --since=-30min --no-pager -o short-iso | grep -Ei 'audio|bluetooth|mixer|stutter|underrun|error|warning' | tail -n 220