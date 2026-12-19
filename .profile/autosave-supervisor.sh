#!/usr/bin/env bash
# Keeps autosave.sh running: restarts it when it exits, waiting longer after
# repeated quick failures. Only one supervisor runs per workshop repo.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

exec 9>"$WS_LOCK_SUPERVISOR"
flock -n 9 || exit 0

trap 'kill "$child" 2>/dev/null; exit 0' TERM INT
delay=2
while true; do
    started=$(date +%s)
    bash "$WS_PROFILE/autosave.sh" 9>&- &
    child=$!
    wait "$child"
    code=$?
    if (( $(date +%s) - started > 60 )); then
        delay=2
    else
        delay=$(( delay * 2 > 300 ? 300 : delay * 2 ))
    fi
    echo "$(date '+%F %T') autosave exited (code $code); restarting in ${delay}s"
    ws_status_set state restarting message "Restarting after an error"
    sleep "$delay" 9>&- &
    wait $!
done
