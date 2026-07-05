set +e
echo '=== date ==='
date -Is
echo '=== systemctl status ==='
systemctl --system --no-pager --full status reachy-mini-daemon reachy-control-agent bluealsa bluetooth | sed -n '1,220p'
echo '=== user journal filtered ==='
journalctl --user --since=-15min --no-pager -o short-iso 2>&1 | grep -Ei 'reachy|daemon|media|bluetooth|bluealsa|audio|gst|webrtc' | tail -n 300
echo '=== system journal filtered ==='
journalctl --system --since=-15min --no-pager -o short-iso 2>&1 | grep -Ei 'bluetooth|bluealsa|hci|a2dp|audio|alsa|reachy' | tail -n 300
