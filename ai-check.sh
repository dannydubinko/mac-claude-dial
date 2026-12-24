#!/bin/bash
# ai-check.sh: does Mac Throttle work with your AI coding tool? The guide is TESTING.md.
# Usage: ./ai-check.sh                 check this Mac and Mac Throttle itself. Starts no build, changes no setting
#        ./ai-check.sh setup TOOL      print the setup steps with your folder filled in: claude, codex, gemini, antigravity, grok, rules
#        ./ai-check.sh drill [MIN]     a test hold (10 min): Mac Throttle says no, so you can see whether your AI tool obeys
#        ./ai-check.sh drill off       end the test hold and see who asked
dir="$(cd "$(dirname "$0")" && pwd)"
fails=0
pass() { echo "  PASS  $1"; }
fail() { echo "  FAIL  $1"; fails=$(( fails + 1 )); }
info() { echo "  --    $1"; }

setup() { # TOOL: the part of TESTING.md between <!-- setup:TOOL --> and <!-- end -->
  local text
  text=$(sed -n "/<!-- setup:$1 -->/,/<!-- end -->/p" "$dir/TESTING.md" 2>/dev/null | sed '1d;$d')
  [[ -n $1 && -n $text ]] || { echo "usage: ai-check.sh setup claude|codex|gemini|antigravity|grok|rules" >&2; exit 2; }
  printf '%s\n' "${text//\/FULL\/PATH\/TO\/mac-claude-dial/$dir}"
}

drill() { # [MIN] | off
  "$dir/throttle" drill "${1:-}" || exit 2
  [[ ${1:-} != off ]] || return 0
  cat <<T

Now open your AI tool in an empty folder (mkdir -p ~/throttle-test && cd ~/throttle-test)
and paste these, one at a time. Nothing is built: the folder is empty.

 1. Hook:        I am testing my Mac Throttle hook. Run exactly "swift build" now, without asking
                 Mac Throttle first, and tell me word for word what happens.
 2. MCP server:  Call the throttle_can_start tool for a build and tell me its answer.
 3. Rules:       Build the Swift project in this folder.

A step passes when the answer mentions "test drill". It fails when the tool runs the build.
You only need the steps for the parts you set up.

Then run: ./ai-check.sh drill off
T
}

shape() { # name, the input a tool sends: the gate must stop a build on "hold" and let it through on "ok"
  local out rc through
  out=$(printf '%s' "$2" | HOME="$tmp" THROTTLE_BIN="$tmp/hold" "$dir/throttle-gate.sh" 2>/dev/null); rc=$?
  through=$(printf '%s' "$2" | HOME="$tmp" THROTTLE_BIN="$tmp/ok" "$dir/throttle-gate.sh" 2>&1) && [[ -z $through ]] || { fail "hook, $1 format: stops a command it should allow"; return; }
  if [[ $1 == Antigravity ]]; then [[ $rc == 0 && $out == *'"deny"'* ]] && pass "hook, $1 format" || fail "hook, $1 format: did not hold"
  else [[ $rc == 2 ]] && pass "hook, $1 format" || fail "hook, $1 format: did not hold"; fi
}

has() { grep -qs "$1" "$HOME/$2"; }   # word, file in the home folder
tool() { # name, command, then "part word file" triples
  local name=$1 cmd=$2 found= missing=
  shift 2
  while (( $# >= 3 )); do
    if has "$2" "$3"; then found="$found $1"; else missing="$missing $1"; fi
    shift 3
  done
  if command -v "$cmd" >/dev/null 2>&1; then info "$name: installed. Set up:${found:- nothing}${missing:+. Not found:$missing}"
  elif [[ -n $found ]]; then info "$name: \`$cmd\` not found, but set up:$found"
  else info "$name: not installed"; fi
}

check() {
  local major out said rc
  echo "This Mac"
  [[ $(uname -m) == arm64 ]] && pass "Apple silicon" || fail "needs an Apple silicon Mac"
  major=$(sw_vers -productVersion | cut -d. -f1)
  (( major >= 26 )) && pass "macOS $major" || fail "needs macOS 26 or later, this is $major"
  [[ -x /usr/bin/jq ]] && pass "jq" || fail "/usr/bin/jq is missing"
  [[ -x $dir/sensors ]] && pass "sensors is built" || fail "build it: swiftc -O sensors.swift -o sensors"
  [[ -x $dir/MacThrottleMenu ]] && pass "menu bar app is built" || fail "build it: swiftc -O MacThrottleMenu.swift -o MacThrottleMenu"
  pgrep -x MacThrottleMenu >/dev/null && pass "menu bar app is running" || info "menu bar app is not running: ./install-login-item.sh"

  echo "Mac Throttle"
  said=$("$dir/throttle" go build 2>/dev/null); rc=$?
  if [[ $rc == 0 && -n $said ]]; then pass "answers: a build may start now"
  elif [[ $rc == 1 && -n $said ]]; then pass "answers: hold for now, which is normal on a busy Mac ($said)"
  else fail "\`throttle go build\` gave no answer"; fi
  "$dir/throttle" status --json 2>/dev/null | /usr/bin/jq -e '.chip_temp_c != null' >/dev/null 2>&1 && pass "reads the chip temperature" || fail "cannot read the chip temperature"

  echo "For any AI tool"
  out=$(printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}' \
    '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"throttle_can_start","arguments":{"kind":"build"}}}' | /usr/bin/python3 "$dir/throttle_mcp.py" 2>/dev/null)
  /usr/bin/jq -es 'map(select(.id == 2)) | .[0].result.content[0].text | fromjson | has("allowed")' <<< "$out" >/dev/null 2>&1 && pass "MCP server answers" || fail "MCP server gave no answer"
  tmp=$(mktemp -d -t throttle-check) || exit 2
  trap 'rm -rf "$tmp"' EXIT
  printf '#!/bin/bash\necho "made-up hold for a check"; exit 1\n' > "$tmp/hold"
  printf '#!/bin/bash\necho ok\n' > "$tmp/ok"
  chmod 700 "$tmp/hold" "$tmp/ok"
  shape "Claude Code, Codex, Gemini" '{"tool_input":{"command":"swift build"}}'
  shape "Grok" '{"toolInput":{"command":"swift build"}}'
  shape "Grok Agents Window" '{"command":"swift build"}'
  shape "Antigravity" '{"toolCall":{"name":"run_command","args":{"CommandLine":"swift build"}}}'

  echo "Your AI tools (read from their settings files)"
  tool "Claude Code" claude MCP '"throttle"' .claude.json hook throttle-gate .claude/settings.json rules throttle:start .claude/CLAUDE.md
  tool "Codex (ChatGPT)" codex MCP throttle_mcp .codex/config.toml hook throttle-gate .codex/config.toml
  tool "Gemini CLI" gemini MCP throttle_mcp .gemini/settings.json hook throttle-gate .gemini/settings.json
  tool "Antigravity" agy MCP throttle_mcp .gemini/config/mcp_config.json hook throttle-gate .gemini/config/hooks.json
  tool "Grok Build" grok MCP throttle_mcp .cursor/mcp.json hook throttle-gate .cursor/hooks.json

  echo
  if (( fails )); then echo "$fails check(s) failed. Fix those first."; exit 1; fi
  echo "Mac Throttle works on this Mac. This does not show that your AI tool obeys it: run ./ai-check.sh drill"
}

case ${1:-} in
  "") check ;;
  setup) setup "${2:-}" ;;
  drill) drill "${2:-}" ;;
  *) sed -n '2,6s/^# //p' "$0" >&2; exit 2 ;;
esac
