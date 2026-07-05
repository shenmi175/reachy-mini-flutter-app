set +e
echo '=== proc asound status ==='
for f in /proc/asound/card*/pcm*/sub*/status; do echo ---$f---; cat "$f"; done
echo '=== proc asound hw_params ==='
for f in /proc/asound/card*/pcm*/sub*/hw_params; do echo ---$f---; cat "$f"; done
echo '=== daemon top threads ==='
pid=$(pgrep -f reachy_mini.daemon.app.main | head -1)
echo daemon_pid=$pid
if [ -n "$pid" ]; then top -H -b -n1 -p "$pid" | head -80; fi
echo '=== bluealsa top threads ==='
pid=$(pgrep -x bluealsa | head -1)
echo bluealsa_pid=$pid
if [ -n "$pid" ]; then top -H -b -n1 -p "$pid" | head -80; fi