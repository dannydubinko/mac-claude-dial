#!/bin/bash
# throttle-watchdog.sh: lets paused builds go on if the Mac Throttle app crashed. launchd runs it every 10 s.
# It sends only SIGCONT, and only to the processes in the app's journals (same PID and same start time). Slowed jobs get their normal speed back.
# Usage: throttle-watchdog.sh          act only when the app's heartbeat is older than 20 s
#        throttle-watchdog.sh --now    act now
export LC_ALL=C
support="$HOME/Library/Application Support/MacThrottleDial"
[[ -d $support ]] || support="$HOME/Library/Application Support/WarmthDial"   # the old name, until the install script moves it
[[ -s $support/pause.json || -s $support/follow.json ]] || exit 0

if [[ ${1:-} != --now ]]; then
  stamp=$(sed -n 's/.*"timestamp":"\([0-9TZ:-]*\)".*/\1/p' "$support/thermal.json" 2>/dev/null)
  beat=$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$stamp" +%s 2>/dev/null || echo 0)
  age=$(( $(date +%s) - beat ))
  (( age >= -5 && age <= 20 )) && exit 0
fi

# The app writes each process as {"pid":1,"start_s":2,"start_us":3}, keys in this order.
# A list that cannot be read stays where it is.
bad=0
for journal in "$support/pause.json" "$support/follow.json"; do
[[ -s $journal ]] || continue
list=$(grep -oE '"pid":[0-9]+,"start_s":[0-9]+' "$journal" | tr -dc '0-9,\n')
[[ -n $list ]] || { bad=1; continue; }
while IFS=, read -r pid start; do
  (( pid > 1 )) || continue
  began=$(date -j -f '%a %b %d %T %Y' "$(ps -o lstart= -p "$pid" 2>/dev/null | xargs)" +%s 2>/dev/null) || continue
  [[ $began == "$start" ]] || continue
  [[ $journal == */follow.json ]] && /usr/sbin/taskpolicy -B -p "$pid" 2>/dev/null
  kill -CONT "$pid" 2>/dev/null && echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) watchdog resumed $pid" >> "$HOME/Library/Logs/MacThrottleDial.log"
done <<< "$list"
rm -f "$journal"
done
exit $bad
