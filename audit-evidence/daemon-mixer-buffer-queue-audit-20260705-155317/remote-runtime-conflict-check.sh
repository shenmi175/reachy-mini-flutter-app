set +e
echo '=== date ==='
date -Is
echo '=== output users: fuser /dev/snd ==='
fuser -v /dev/snd/* 2>&1 || true
echo '=== proc asound status ==='
for f in /proc/asound/card*/pcm*/sub*/status; do echo ---$f---; cat "$f"; done
echo '=== proc asound hw_params ==='
for f in /proc/asound/card*/pcm*/sub*/hw_params; do echo ---$f---; cat "$f"; done
echo '=== possible conflicting audio processes ==='
ps -eo pid,ppid,pcpu,pmem,stat,comm,args --sort=-pcpu | grep -Ei 'bluealsa|aplay|pipewire|pulseaudio|wireplumber|gst-launch|python|reachy|flutter|audio' | head -80
echo '=== service state ==='
systemctl --system --no-pager --full status reachy-mini-daemon reachy-control-agent bluealsa bluetooth | sed -n '1,180p'
echo '=== bluealsa pcms ==='
bluealsa-cli list-pcms 2>&1 || true
bluealsa-cli status 2>&1 || true
echo '=== bluetooth phone info ==='
bluetoothctl info C8:68:DE:49:E8:08 2>&1 || true
echo '=== recent bluealsa logs ==='
journalctl -u bluealsa.service --since=-10min --no-pager -o short-iso | tail -n 220
echo '=== recent daemon mixer-ish logs ==='
journalctl -u reachy-mini-daemon.service --since=-10min --no-pager -o short-iso | grep -Ei 'audio mixer|bluetooth audio|bluealsa|gstreamer|underrun|overrun|gap|alsa|transport|error|warning' | tail -n 220