#!/bin/bash
# warmth-watchdog.sh: the old name of throttle-watchdog.sh. Kept for hooks, open sessions and login items that still call it.
exec "$(cd "$(dirname "$0")" && pwd)/throttle-watchdog.sh" "$@"
