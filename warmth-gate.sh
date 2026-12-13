#!/bin/bash
# warmth-gate.sh: Claude Code hook (PreToolUse, Bash). Holds heavy jobs while the Mac is too warm.
# It looks for xcodebuild, swift build, swift test, xcrun simctl boot and fastlane, then asks `warmth go`.
# Exit 2 = blocked, with advice for Claude. Every error lets the command run: a broken gate must not stop work.
# It only advises Claude. It is not a security check, and a hidden command can pass it.
# Switch on or off: ./connect-claude.sh --hook on | off
input=$(cat)
[[ $input =~ xcodebuild|swift|simctl|fastlane ]] || exit 0   # fast way out for almost every command
command=$(/usr/bin/jq -r '.tool_input.command // empty' <<< "$input" 2>/dev/null) || exit 0

# The heavy word must start a command: at the start of a line or after ; & | ( or `, maybe behind VAR=x, nice, time, env or a path.
start='(^|[;&|(`]|\b(then|do|else)[[:space:]])[[:space:]]*'
before='(([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*|nice|nohup|time|env|exec|command|caffeinate|arch|bundle|-[^[:space:]]+|[0-9]+)[[:space:]]+)*'
path='([^[:space:];&|]*/)?'
xcrun="(${path}xcrun[[:space:]]+(-[^[:space:]]+[[:space:]]+([^-[:space:]][^[:space:]]*[[:space:]]+)?)*)?"
heavy="(xcodebuild|swift[[:space:]]+(build|test)|simctl[[:space:]]+boot|fastlane)([[:space:];&|)]|\$)"
hits=$(grep -oE "$start$before$xcrun$path$heavy.*" < <(tr ';&|' '\n' <<< "$command")) || exit 0   # one command per line
# Asking xcodebuild a question is not a build.
grep -qvE 'xcodebuild[[:space:]]+-(version|list|showsdks|showBuildSettings|showdestinations|help)' <<< "$hits" || exit 0

warmth=${WARMTH_BIN:-WARMTH_PATH}
[[ -x $warmth ]] || exit 0
# At most 15 s, then let it run. macOS has no `timeout`, perl's alarm does the same.
/usr/bin/perl -e 'alarm 15; exec @ARGV' "$warmth" go >/dev/null 2>&1
[[ $? == 1 ]] || exit 0   # only a clear "hold" blocks

echo "Warmth: the Mac is too warm or too busy for a new heavy job. Do light work (reading, editing) and try again in a few minutes. '$warmth' shows the limits. Do not go around this hold; if it lasts, tell the user." >&2
exit 2
