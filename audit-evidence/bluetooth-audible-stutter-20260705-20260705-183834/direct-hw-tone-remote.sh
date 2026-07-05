set -u
printf 'START %s\n' "$(date +%s.%3N)"
sudo systemctl stop reachy-mini-daemon.service
sleep 2
printf '%s\n' '---fuser-after-stop'
fuser -v /dev/snd/* 2>&1 || true
printf '%s\n' '---tone-start'
gst-launch-1.0 -q audiotestsrc wave=sine freq=440 num-buffers=80 ! audio/x-raw,format=S16LE,rate=16000,channels=2 ! audioconvert ! audioresample ! alsasink device=hw:0,0 sync=true >/tmp/reachy-hw-tone-test.log 2>&1 &
p=$!
i=0
while [ $i -lt 24 ]; do
  date +%s.%3N
  cat /proc/asound/card0/pcm0p/sub0/status 2>/dev/null || true
  echo ---
  i=$((i+1))
  sleep 0.25
done
wait $p
echo TONE_EXIT $?
printf '%s\n' '---tone-log'
cat /tmp/reachy-hw-tone-test.log 2>/dev/null || true
printf '%s\n' '---restart-daemon'
sudo systemctl start reachy-mini-daemon.service
for i in $(seq 1 90); do
  if curl -fsS http://127.0.0.1:8000/api/daemon/status >/tmp/reachy-daemon-status-after-hw-tone.json 2>/dev/null; then
    cat /tmp/reachy-daemon-status-after-hw-tone.json
    echo
    exit 0
  fi
  sleep 2
done
systemctl status reachy-mini-daemon.service --no-pager -l || true
exit 1