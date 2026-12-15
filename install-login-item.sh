#!/bin/bash
# install-login-item.sh: start WarmthMenu when you log in. No sudo.
# Usage: ./install-login-item.sh            install (starts it now too, if it is not running)
#        ./install-login-item.sh --remove   stop starting it at login, and quit it now (the watchdog too)
#        ./install-login-item.sh --off      stop starting it at login, but leave it running now
#        ./install-login-item.sh --watchdog      load the watchdog: it lets paused builds go on if the app crashes
#        ./install-login-item.sh --watchdog-off  unload the watchdog
# A plain install never loads the watchdog. Only the safety actions and "Claude follows the dial" need it, and both are off by default.
set -euo pipefail
label="local.warmthmenu"
dir="$(cd "$(dirname "$0")" && pwd)"
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"
guard="local.warmthwatchdog"
guard_plist="$HOME/Library/LaunchAgents/$guard.plist"

if [[ ${1:-} == --remove ]]; then
  launchctl bootout "$domain/$label" 2>/dev/null || true
  "$dir/warmth-watchdog.sh" --now || true   # nothing may stay paused
  launchctl bootout "$domain/$guard" 2>/dev/null || true
  rm -f "$plist" "$guard_plist"
  echo "Removed. WarmthMenu no longer starts at login."
  exit 0
elif [[ ${1:-} == --watchdog ]]; then
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$guard_plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$guard</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$dir/warmth-watchdog.sh</string></array>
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
  "$dir/warmth-watchdog.sh" --now || true   # nothing may stay paused
  launchctl bootout "$domain/$guard" 2>/dev/null || true
  rm -f "$guard_plist"
  echo "Watchdog removed. The app no longer pauses builds."
  exit 0
elif [[ ${1:-} == --off ]]; then
  rm -f "$plist"
  echo "Off. WarmthMenu keeps running, but does not start at the next login."
  exit 0
elif [[ -n ${1:-} ]]; then
  echo "usage: install-login-item.sh [--remove|--off|--watchdog|--watchdog-off]" >&2; exit 2
fi

[[ -x "$dir/WarmthMenu" ]] || { echo "Build it first: swiftc -O WarmthMenu.swift -o WarmthMenu" >&2; exit 1; }

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$dir/WarmthMenu</string></array>
  <key>RunAtLoad</key><true/>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
P
plutil -lint "$plist" >/dev/null

# Avoid two icons: if it already runs, launchd takes over at the next login.
if pgrep -x WarmthMenu >/dev/null; then
  echo "Installed. WarmthMenu is already running; it will start by itself at the next login."
else
  launchctl bootout "$domain/$label" 2>/dev/null || true
  launchctl bootstrap "$domain" "$plist"
  echo "Installed and started."
fi
