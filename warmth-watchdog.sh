#!/bin/bash
# warmth-watchdog.sh: lets paused builds go on if the Warmth app crashed. launchd runs it every 10 s.
# It sends only SIGCONT, and only to the processes in the app's journal (same PID and same start time).
# Usage: warmth-watchdog.sh          act only when the app's heartbeat is older than 20 s
#        warmth-watchdog.sh --now    act now
export LC_ALL=C
support="$HOME/Library/Application Support/WarmthDial"
journal="$support/pause.json"
[[ -s $journal ]] || exit 0

if [[ ${1:-} != --now ]]; then
  stamp=$(sed -n 's/.*"timestamp":"\([0-9TZ:-]*\)".*/\1/p' "$support/thermal.json" 2>/dev/null)
  beat=$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$stamp" +%s 2>/dev/null || echo 0)
  age=$(( $(date +%s) - beat ))
  (( age >= -5 && age <= 20 )) && exit 0
fi

# The app writes each process as {"pid":1,"start_s":2,"start_us":3}, keys in this order.
# A list that cannot be read stays where it is.
list=$(grep -oE '"pid":[0-9]+,"start_s":[0-9]+' "$journal" | tr -dc '0-9,\n')
[[ -n $list ]] || exit 1
while IFS=, read -r pid start; do
  (( pid > 1 )) || continue
  began=$(date -j -f '%a %b %d %T %Y' "$(ps -o lstart= -p "$pid" 2>/dev/null | xargs)" +%s 2>/dev/null) || continue
  [[ $began == "$start" ]] || continue
  kill -CONT "$pid" 2>/dev/null && echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) watchdog resumed $pid" >> "$HOME/Library/Logs/WarmthDial.log"
done <<< "$list"
rm -f "$journal"
