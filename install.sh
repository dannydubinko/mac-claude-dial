#!/bin/bash
# install.sh: set up Mac Throttle in one go. No sudo. Run it again to update.
# Usage: ./install.sh              build, start at login, and ask about Claude Code
#        ./install.sh --claude     the same, and connect Claude without asking
#        ./install.sh --no-claude  the same, and leave Claude alone
#        ./install.sh --remove     take it off again
# Without a copy of the code, this one line fetches it into ~/mac-throttle and sets it up:
#   curl -fsSL https://raw.githubusercontent.com/dannydubinko/mac-throttle/main/install.sh | bash
set -euo pipefail

say() { printf '%s\n' "$*"; }
stop() { printf '%s\n' "$*" >&2; exit 1; }

have_claude() {
  command -v claude >/dev/null 2>&1 || [[ -d $HOME/.claude || -d "$HOME/Library/Application Support/Claude" ]]
}

remove() { # folder
  local dir=$1
  [[ -x $dir/install-login-item.sh ]] || stop "There is no Mac Throttle in $dir."
  # Only what is connected is switched off, so no settings file changes for nothing.
  if grep -qs throttle-gate "$HOME/.claude/settings.json"; then "$dir/connect-claude.sh" --hook off; fi
  if grep -qs 'throttle:start' "$HOME/.claude/CLAUDE.md"; then "$dir/connect-claude.sh" --rules off; fi
  if grep -qs '"throttle"' "$HOME/.claude.json" "$HOME/Library/Application Support/Claude/claude_desktop_config.json"; then "$dir/connect-claude.sh" --mcp off; fi
  "$dir/install-login-item.sh" --remove
  pkill -x MacThrottleMenu 2>/dev/null || true
  say ""
  say "Removed. To delete every trace, delete these too:"
  say "  $dir"
  say "  ~/.mac-throttle-*  and  ~/Library/Application Support/MacThrottleDial"
}

main() { # everything is in functions, so bash has read the whole script before it runs a line of it
  local claude=ask src=${BASH_SOURCE[0]:-} dir here= answer used= connected=
  local repo=${THROTTLE_REPO:-https://github.com/dannydubinko/mac-throttle.git}
  case ${1:-} in
    "") ;;
    --claude) claude=yes ;;
    --no-claude) claude=no ;;
    --remove) claude=remove ;;
    *) stop "usage: install.sh [--claude | --no-claude | --remove]" ;;
  esac

  [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || stop "Mac Throttle needs a Mac with Apple silicon."
  (( $(sw_vers -productVersion | cut -d. -f1) >= 27 )) || stop "Mac Throttle needs macOS 27 or later."

  # Run from a copy of the code, or piped from the web?
  if [[ -n $src && -f $(dirname "$src")/MacThrottleMenu.swift ]]; then dir=$(cd "$(dirname "$src")" && pwd); here=1
  else dir=${THROTTLE_DIR:-$HOME/mac-throttle}; fi

  if [[ $claude == remove ]]; then remove "$dir"; return; fi

  if ! xcode-select -p >/dev/null 2>&1 || ! xcrun -f swiftc >/dev/null 2>&1; then
    xcode-select --install >/dev/null 2>&1 || true
    stop "First install Apple's command line tools, in the window that opened. Then run this again."
  fi

  if [[ ! -f $dir/MacThrottleMenu.swift ]]; then
    [[ ! -e $dir || -z $(ls -A "$dir") ]] || stop "$dir is there already, with something else in it. Name another folder: THROTTLE_DIR=/your/folder"
    say "Getting the code into $dir"
    git clone --quiet --depth 1 "$repo" "$dir"
  elif [[ -z $here && -d $dir/.git ]]; then
    say "Updating the code in $dir"
    git -C "$dir" pull --quiet --ff-only || say "Could not update it, so the copy that is there is built."
  fi

  say "Building. This takes about a minute."
  swiftc -O "$dir/sensors.swift" -o "$dir/sensors"
  swiftc -O "$dir/MacThrottleMenu.swift" -o "$dir/MacThrottleMenu.new"
  mv "$dir/MacThrottleMenu.new" "$dir/MacThrottleMenu"

  # An app that runs now is the old build: stop it, so the new one starts.
  if pgrep -x MacThrottleMenu >/dev/null; then
    launchctl bootout "gui/$(id -u)/local.macthrottlemenu" 2>/dev/null || true
    pkill -x MacThrottleMenu 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x MacThrottleMenu >/dev/null || break; sleep 0.5; done
    "$dir/throttle-watchdog.sh" --now || true   # nothing may stay paused
  fi
  # Looked up before the app starts and writes its files.
  [[ ! -f $HOME/.mac-throttle-level && ! -f $HOME/.nook-warmth-level ]] || used=1
  ! grep -qs throttle-gate "$HOME/.claude/settings.json" || connected=1
  "$dir/install-login-item.sh"

  # An update of a connected Mac asks nothing. The hook and the rules are copies, so they are renewed;
  # the server runs from the folder and is left alone, so that "--set on" stays on.
  if [[ $claude == ask && -n $connected ]]; then
    claude=keep
    "$dir/connect-claude.sh" --hook on
    if grep -qs 'throttle:start' "$HOME/.claude/CLAUDE.md"; then "$dir/connect-claude.sh" --rules on; fi
  fi
  if [[ $claude == ask ]]; then
    claude=no
    if have_claude && { : </dev/tty; } 2>/dev/null; then
      say ""
      say "Connect Claude Code, so that it asks before a heavy job? This adds a hook, a short"
      say "block of rules in ~/.claude/CLAUDE.md and a small local server."
      printf 'Connect it? [Y/n] '
      read -r answer </dev/tty || answer=n
      [[ $answer == [nN]* ]] || claude=yes
    fi
  fi
  if [[ $claude == yes ]]; then
    "$dir/connect-claude.sh" --mcp on
    "$dir/connect-claude.sh" --hook on
    "$dir/connect-claude.sh" --rules on
  fi

  say ""
  if [[ -n $used ]]; then say "Done. Your mode and settings are as they were."
  else say "Done. Click the ring in your menu bar and pick a mode: until then nothing is held back."; fi
  if [[ $claude == yes ]]; then say "Restart Claude, or start a new session."
  elif [[ -z $connected ]]; then say "To connect Claude Code later:  \"$dir/install.sh\" --claude"; fi
  say "To remove it:  \"$dir/install.sh\" --remove"
}

main "$@"
