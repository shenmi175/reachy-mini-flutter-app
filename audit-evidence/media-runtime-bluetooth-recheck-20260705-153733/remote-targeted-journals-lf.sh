set +e
echo '=== bluealsa last 20min ==='
journalctl -u bluealsa.service --since=-20min --no-pager -o short-iso | tail -n 250
echo '=== bluetooth last 20min ==='
journalctl -u bluetooth.service --since=-20min --no-pager -o short-iso | tail -n 250
echo '=== reachy daemon last 5min ==='
journalctl -u reachy-mini-daemon.service --since=-5min --no-pager -o short-iso | tail -n 250
echo '=== control agent last 5min ==='
journalctl -u reachy-control-agent.service --since=-5min --no-pager -o short-iso | tail -n 250
