#!/bin/bash
# throttle-gate.sh: Claude Code hook (PreToolUse, Bash). Holds heavy jobs while the Mac is too warm.
# It looks for xcodebuild, swift build, swift test, xcrun simctl boot and fastlane, then asks `throttle go build`.
# Too many simulators holds only what boots a new one (`throttle go simulator`): simctl boot, and xcodebuild test
# with a simulator in -destination that is not booted. When the gate cannot tell, the command counts as a build.
# --start: a yes counts as the start of the job. In Forge the next one waits about a minute.
# Exit 2 = blocked, with advice for Claude. Every error lets the command run: a broken gate must not stop work.
# It only advises Claude. It is not a security check, and a hidden command can pass it.
# Other tools: it reads the command the way Claude Code, Codex, Gemini CLI, Grok and Antigravity send it (see TESTING.md).
# Antigravity wants its answer as JSON on stdout, so for it a hold is {"decision":"deny"} with exit 0.
# Switch on or off: ./connect-claude.sh --hook on | off
input=$(cat)
[[ $input =~ xcodebuild|swift|simctl|fastlane ]] || exit 0   # fast way out for almost every command
command=$(/usr/bin/jq -r '.tool_input.command // .toolInput.command // .toolCall.args.CommandLine // .command // empty' <<< "$input" 2>/dev/null) || exit 0

# The heavy word must start a command: at the start of a line or after ; & | ( or `, maybe behind VAR=x, nice, time, env or a path.
start='(^|[;&|(`]|\b(then|do|else)[[:space:]])[[:space:]]*'
before='(([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*|nice|nohup|time|env|exec|command|caffeinate|arch|bundle|-[^[:space:]]+|[0-9]+)[[:space:]]+)*'
path='([^[:space:];&|]*/)?'
xcrun="(${path}xcrun[[:space:]]+(-[^[:space:]]+[[:space:]]+([^-[:space:]][^[:space:]]*[[:space:]]+)?)*)?"
heavy="(xcodebuild|swift[[:space:]]+(build|test)|simctl[[:space:]]+boot|fastlane)([[:space:];&|)]|\$)"
hits=$(grep -oE "$start$before$xcrun$path$heavy.*" < <(tr ';&|' '\n' <<< "$command")) || exit 0   # one command per line
# Asking xcodebuild a question is not a build.
grep -qvE 'xcodebuild[[:space:]]+-(version|list|showsdks|showBuildSettings|showdestinations|help)' <<< "$hits" || exit 0

booted() { # "UDID name" of each booted simulator, without asking simctl (slow)
  local d
  pgrep -U "$(id -u)" -lf launchd_sim | sed -nE 's#^[0-9]+ launchd_sim (/.*)/data/var/run/.*#\1#p' | while IFS= read -r d; do
    echo "${d##*/} $(/usr/bin/plutil -extract name raw "$d/device.plist" 2>/dev/null)"
  done
}
note_boots() { # boot|test: the simulators this command names, for `throttle sims`: later the app may shut down only these. A variable or "booted" is not a name
  local notes="$HOME/Library/Application Support/MacThrottleDial/claude-boots" now name
  now=$(date +%s)
  if [[ $1 == boot ]]; then
    tr ';&|' '\n' <<< "$command" | sed -nE "s/.*simctl[[:space:]]+boot[[:space:]]+(\"([^\"]+)\"|'([^']+)'|([^[:space:]'\")]+)).*/\\2\\3\\4/p"
  else grep -oE "[^a-zA-Z](id|name)=[^,'\"]+" <<< "$command" | sed -E 's/^.(id|name)=//'; fi |
    grep -vE '[$`]|^booted$|^$' | while IFS= read -r name; do echo "$now $name"; done >> "$notes"
  (( $(wc -l < "$notes") < 200 )) || { tail -100 "$notes" > "$notes.new" && mv "$notes.new" "$notes"; }
}
test_boots() { # does an xcodebuild test name a simulator that is not booted?
  local tests dest id name on
  tests=$(tr ';&|' '\n' <<< "${command//\\$'\n'/ }" | grep xcodebuild | sed -E 's/-scheme[[:space:]]+[^[:space:]]+//g' | grep -E '[[:space:]]test(-without-building)?([[:space:])]|$)') || return 1
  on=$(booted)
  while IFS= read -r dest; do
    [[ $dest == *Simulator* && $dest != *generic/* && $dest != *[\$\`]* ]] || continue   # a device, any device, or a variable: cannot tell
    id=$(sed -nE 's/.*[^a-zA-Z]id=([0-9A-Fa-f-]{36}).*/\1/p' <<< "$dest")
    name=$(sed -nE "s/.*[^a-zA-Z]name=([^,'\"]+).*/\\1/p" <<< "$dest")
    if [[ -n $id ]]; then grep -qiF -- "$id " <<< "$on" || return 0
    elif [[ -n $name ]]; then
      grep -qE '^[^ ]+ $' <<< "$on" && continue   # a booted one without a readable name: cannot tell
      cut -d' ' -f2- <<< "$on" | grep -qxF -- "$name" || return 0
    fi
  done < <(grep -oE -- "-destination[[:space:]]+('[^']*'|\"[^\"]*\"|[^[:space:]]+)" <<< "$tests")
  return 1
}

throttle=${THROTTLE_BIN:-THROTTLE_PATH}
[[ -x $throttle ]] || throttle="$(cd "$(dirname "$0")" && pwd)/throttle"   # not installed as a copy: the one beside this file
[[ -x $throttle ]] || exit 0
kind=build
by=
if grep -qE 'simctl[[:space:]]+boot([[:space:])]|$)' <<< "$hits"; then kind=simulator by=boot; elif test_boots 2>/dev/null; then kind=simulator by=test; fi
# At most 8 s, then let it run. macOS has no `timeout`, perl's alarm does the same. A file, because a pipe would wait for a child that hangs.
said=$(mktemp -t throttle-gate) || exit 0
trap 'rm -f "$said"' EXIT
/usr/bin/perl -e 'alarm 8; exec @ARGV' "$throttle" go "$kind" --start >"$said" 2>/dev/null
if [[ $? != 1 ]]; then   # only a clear "hold" blocks
  [[ $kind != simulator ]] || (umask 077; note_boots "$by") 2>/dev/null
  exit 0
fi
deny() { # the reason: tell the tool to hold, in the form it reads
  if /usr/bin/jq -e '.toolCall' <<< "$input" >/dev/null 2>&1; then /usr/bin/jq -cn --arg r "$1" '{decision:"deny",reason:$r}'; exit 0; fi
  echo "$1" >&2; exit 2
}
queue="run \`$throttle wait $kind\` in the background (run_in_background in Claude Code): it ends when there is room and wakes you, then run this command again"
rule=$(head -1 "$said")
name=Build; [[ $kind != simulator ]] || name=Simulator
tell="When it is in the queue, tell the user in these words: \"$name in queue · ${rule:-Mac is busy}\""

if [[ $rule == simulators* ]]; then
  deny "Mac Throttle: hold. $rule. Use a booted simulator, or shut down one you started yourself. Run a build as its own command. Only when you must have a new one: $queue. $tell. Do not go around this hold; if it lasts, tell the user."
fi
# Say why, so Claude knows if waiting helps. Without an answer the message is the same, only without numbers.
why=$(/usr/bin/perl -e 'alarm 1; exec @ARGV' "$throttle" status --json 2>/dev/null | /usr/bin/jq -r '"chip \(.chip_temp_c) of \(.chip_limit_c) C, \(.simulators_booted) simulators (\(.max_simulators | if . >= 99 then "no fixed limit" else "limit \(.)" end)), \(.xcodebuild_running) builds (\(.max_builds | if . >= 99 then "no fixed limit" else "limit \(.)" end))"' 2>/dev/null)
deny "Mac Throttle: hold. ${rule:-No new heavy job now}${why:+ ($why)}. Do not poll. Queue it: $queue. $tell. Do light work until then. Do not go around this hold; if it lasts, tell the user."
