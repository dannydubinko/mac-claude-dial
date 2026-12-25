#!/bin/bash
# install-login-item.sh: start MacThrottleMenu when you log in. No sudo.
# Usage: ./install-login-item.sh            install (starts it now too, if it is not running)
#        ./install-login-item.sh --remove   stop starting it at login, and quit it now (the watchdog too)
#        ./install-login-item.sh --off      stop starting it at login, but leave it running now
#        ./install-login-item.sh --watchdog      load the watchdog: it lets paused builds go on if the app crashes
#        ./install-login-item.sh --watchdog-off  unload the watchdog
# A plain install never loads the watchdog. Only the safety actions and "Claude follows the dial" need it, and both are off by default.
set -euo pipefail
label="local.macthrottlemenu"
dir="$(cd "$(dirname "$0")" && pwd)"
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"
guard="local.macthrottlewatchdog"
guard_plist="$HOME/Library/LaunchAgents/$guard.plist"

# Once, on a Mac that had the app under its old name, Warmth: stop it and take its settings along. Nothing of yours is overwritten.
had_guard=
move_old() {
  local agents="$HOME/Library/LaunchAgents" support="$HOME/Library/Application Support" from to
  [[ -e $agents/local.warmthmenu.plist || -e $HOME/.nook-warmth-level || -d $support/WarmthDial ]] || pgrep -x WarmthMenu >/dev/null || return 0
  [[ ! -e $agents/local.warmthwatchdog.plist ]] || had_guard=1
  launchctl bootout "$domain/local.warmthwatchdog" 2>/dev/null || true
  launchctl bootout "$domain/local.warmthmenu" 2>/dev/null || true
  pkill -x WarmthMenu 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x WarmthMenu >/dev/null || break; sleep 0.5; done
  for from in "$HOME/.nook-warmth-level=$HOME/.mac-throttle-level" "$HOME/.nook-warmth-limits=$HOME/.mac-throttle-limits" "$support/WarmthDial=$support/MacThrottleDial"; do
    to=${from#*=} from=${from%%=*}
    [[ ! -e $from || -e $to ]] || mv "$from" "$to"
  done
  # The look and the level times are kept under the program's name.
  defaults read MacThrottleMenu >/dev/null 2>&1 || { defaults export WarmthMenu - 2>/dev/null | defaults import MacThrottleMenu - 2>/dev/null; } || true
  "$dir/throttle-watchdog.sh" --now || true   # nothing may stay paused
  rm -f "$agents/local.warmthmenu.plist" "$agents/local.warmthwatchdog.plist"
  echo "Took over the settings from Warmth, the old name."
}

if [[ ${1:-} == --remove ]]; then
  move_old
  launchctl bootout "$domain/$label" 2>/dev/null || true
  "$dir/throttle-watchdog.sh" --now || true   # nothing may stay paused
  launchctl bootout "$domain/$guard" 2>/dev/null || true
  rm -f "$plist" "$guard_plist"
  "$dir/make-app.sh" --remove
  echo "Removed. MacThrottleMenu no longer starts at login."
  exit 0
elif [[ ${1:-} == --watchdog ]]; then
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$guard_plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$guard</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$dir/throttle-watchdog.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>10</integer>
</dict>
</plist>
P
  plutil -lint "$guard_plist" >/dev/null
  launchctl bootout "$domain/$guard" 2>/dev/null || true
  launchctl bootstrap "$domain" "$guard_plist"
  echo "Watchdog loaded. Undo: ./install-login-item.sh --watchdog-off"
  exit 0
elif [[ ${1:-} == --watchdog-off ]]; then
  "$dir/throttle-watchdog.sh" --now || true   # nothing may stay paused
  launchctl bootout "$domain/$guard" 2>/dev/null || true
  rm -f "$guard_plist"
  echo "Watchdog removed. The app no longer pauses builds."
  exit 0
elif [[ ${1:-} == --off ]]; then
  rm -f "$plist"
  echo "Off. MacThrottleMenu keeps running, but does not start at the next login."
  exit 0
elif [[ -n ${1:-} ]]; then
  echo "usage: install-login-item.sh [--remove|--off|--watchdog|--watchdog-off]" >&2; exit 2
fi

[[ -x "$dir/MacThrottleMenu" ]] || { echo "Build it first: swiftc -O MacThrottleMenu.swift -o MacThrottleMenu" >&2; exit 1; }
move_old
"$dir/make-app.sh"
program=$("$dir/make-app.sh" --path)

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$program</string></array>
  <key>RunAtLoad</key><true/>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
P
plutil -lint "$plist" >/dev/null

# Avoid two icons: if it already runs, launchd takes over at the next login.
if pgrep -x MacThrottleMenu >/dev/null; then
  echo "Installed. MacThrottleMenu is already running; it will start by itself at the next login."
else
  launchctl bootout "$domain/$label" 2>/dev/null || true
  launchctl bootstrap "$domain" "$plist"
  echo "Installed and started."
fi
[[ -z $had_guard ]] || "$dir/install-login-item.sh" --watchdog   # it was loaded before the move
