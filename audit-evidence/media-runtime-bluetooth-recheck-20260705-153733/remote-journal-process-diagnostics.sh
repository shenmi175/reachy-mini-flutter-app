set +e
echo "=== date ==="
date -Is
echo "=== reachy/bluealsa processes ==="
ps -ef | grep reachy | grep -v grep
ps -ef | grep bluealsa | grep -v grep
ps -ef | grep bluetooth_service | grep -v grep
echo "=== user units ==="
systemctl --user --no-pager --all --type=service | grep -i reachy
systemctl --user --no-pager --all --type=service | grep -i blue
systemctl --user --no-pager --all --type=service | grep -i audio
echo "=== system units ==="
systemctl --system --no-pager --all --type=service | grep -i reachy
systemctl --system --no-pager --all --type=service | grep -i blue
systemctl --system --no-pager --all --type=service | grep -i audio
echo "=== user journal filtered ==="
journalctl --user --since=-15min --no-pager -o short-iso 2>&1 | grep -Ei 'reachy|daemon|media|bluetooth|bluealsa|audio|gst|webrtc' | tail -300
echo "=== system journal filtered ==="
journalctl --system --since=-15min --no-pager -o short-iso 2>&1 | grep -Ei 'bluetooth|bluealsa|hci|a2dp|audio|alsa' | tail -300
