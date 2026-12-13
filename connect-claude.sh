#!/bin/bash
# connect-claude.sh: lets Claude read the warmth limits. Nothing is connected until you run this.
# Usage: ./connect-claude.sh --mcp on|off    the warmth server, for Claude Code and Claude Desktop (restart Desktop after it)
#        ./connect-claude.sh --hook on|off   the gate that holds heavy jobs in EVERY Claude Code session on this Mac
# Each settings file is copied to <file>.warmth-backup-<time> before it changes.
set -euo pipefail
dir="$(cd "$(dirname "$0")" && pwd)"
hook="$HOME/.claude/hooks/warmth-gate.sh"
settings="$HOME/.claude/settings.json"
desktop="$HOME/Library/Application Support/Claude/claude_desktop_config.json"

merge() { # file, jq filter, jq arguments: change a JSON file, or leave it as it is when anything fails
  local file=$1 filter=$2 tmp; shift 2
  mkdir -p "$(dirname "$file")"
  [[ -e $file ]] || (umask 077; echo '{}' > "$file")
  tmp=$(mktemp "$file.XXXXXX")
  if ! /usr/bin/jq "$@" "$filter" "$file" > "$tmp" || [[ ! -s $tmp ]]; then
    rm -f "$tmp"; echo "$file is not valid JSON, so it was not changed." >&2; exit 1
  fi
  cp -p "$file" "$file.warmth-backup-$(date +%Y%m%d-%H%M%S)"
  cat "$tmp" > "$file"; rm -f "$tmp"   # cat keeps the file's permissions and links
}
ours='map(select(any(.hooks[]?; (.command // "") | contains("warmth-gate.sh")) | not))'

case "${1:-} ${2:-}" in
  "--mcp on")
    claude mcp remove --scope user warmth >/dev/null 2>&1 || true
    claude mcp add --transport stdio --scope user warmth -- /usr/bin/python3 "$dir/warmth_mcp.py"
    merge "$desktop" '.mcpServers.warmth = {command: "/usr/bin/python3", args: [$p]}' --arg p "$dir/warmth_mcp.py"
    echo "Warmth server is on. Restart Claude Desktop to see it there." ;;
  "--mcp off")
    claude mcp remove --scope user warmth || true
    merge "$desktop" 'del(.mcpServers.warmth)'
    echo "Warmth server is off." ;;
  "--hook on")
    mkdir -p "$(dirname "$hook")"
    sed "s|WARMTH_PATH|$dir/warmth|" "$dir/warmth-gate.sh" > "$hook"; chmod 700 "$hook"
    merge "$settings" ".hooks.PreToolUse = ((.hooks.PreToolUse // []) | $ours) + [{matcher: \"Bash\", hooks: [{type: \"command\", command: \$c, timeout: 20}]}]" --arg c "\"$hook\""
    echo "Gate is on: new heavy jobs in Claude Code wait while the Mac is too warm." ;;
  "--hook off")
    merge "$settings" "if .hooks.PreToolUse then .hooks.PreToolUse |= ($ours) else . end | if .hooks.PreToolUse == [] then del(.hooks.PreToolUse) else . end | if .hooks == {} then del(.hooks) else . end"
    rm -f "$hook"
    echo "Gate is off." ;;
  *) echo "usage: connect-claude.sh --mcp on|off | --hook on|off" >&2; exit 2 ;;
esac
