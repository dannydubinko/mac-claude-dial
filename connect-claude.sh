#!/bin/bash
# connect-claude.sh: lets Claude read the warmth limits. Nothing is connected until you run this.
# Usage: ./connect-claude.sh --mcp on|off    the warmth server, for Claude Code and Claude Desktop (restart Desktop after it)
#        ./connect-claude.sh --hook on|off   the gate that holds heavy jobs in EVERY Claude Code session on this Mac
#        ./connect-claude.sh --rules on|off  the instruction block (claude-rules.md) in ~/.claude/CLAUDE.md
#        ./connect-claude.sh --rules print   show that block, with the path of this folder filled in
# Run --hook on and --rules on again after warmth-gate.sh or claude-rules.md changes: they install a copy.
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
block() { # the instruction block with the path of this folder filled in: ~ for the home folder, spaces escaped
  local path home='~'
  path=$(printf '%q' "$dir/warmth")
  path=${path/#"$HOME"/$home}
  sed "s|WARMTH_PATH|$(printf '%s' "$path" | sed 's/[\\&|]/\\&/g')|g" "$dir/claude-rules.md"
}
rules() { # on|off: take the old block out of CLAUDE.md, and for "on" put the new one at the end. The rest of the file stays.
  local file="$HOME/.claude/CLAUDE.md" tmp
  mkdir -p "$HOME/.claude"; [[ -e $file ]] || touch "$file"
  # Both marks, or none. With only one of them a delete could take your own text.
  [[ $(grep -c 'warmth:start' "$file") == $(grep -c 'warmth:end' "$file") ]] || { echo "$file has a broken warmth block, so it was not changed." >&2; exit 1; }
  tmp=$(mktemp "$file.XXXXXX")
  sed '/<!-- warmth:start -->/,/<!-- warmth:end -->/d' "$file" > "$tmp"
  if [[ $1 == on ]]; then block >> "$tmp"; fi
  cp -p "$file" "$file.warmth-backup-$(date +%Y%m%d-%H%M%S)"
  cat "$tmp" > "$file"; rm -f "$tmp"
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
    merge "$settings" ".hooks.PreToolUse = ((.hooks.PreToolUse // []) | $ours) + [{matcher: \"Bash\", hooks: [{type: \"command\", command: \$c, timeout: 10}]}]" --arg c "\"$hook\""
    echo "Gate is on: new heavy jobs in Claude Code wait while the Mac is too warm." ;;
  "--hook off")
    merge "$settings" "if .hooks.PreToolUse then .hooks.PreToolUse |= ($ours) else . end | if .hooks.PreToolUse == [] then del(.hooks.PreToolUse) else . end | if .hooks == {} then del(.hooks) else . end"
    rm -f "$hook"
    echo "Gate is off." ;;
  "--rules on") rules on; echo "The instruction block is in ~/.claude/CLAUDE.md." ;;
  "--rules print") block ;;
  "--rules off") rules off; echo "The instruction block is out of ~/.claude/CLAUDE.md." ;;
  *) echo "usage: connect-claude.sh --mcp on|off | --hook on|off | --rules on|off|print" >&2; exit 2 ;;
esac
