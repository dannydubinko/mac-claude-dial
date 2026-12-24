#!/bin/bash
# connect-claude.sh: lets Claude read the heat limits. Nothing is connected until you run this.
# Usage: ./connect-claude.sh --mcp on|off    the throttle server, for Claude Code and Claude Desktop (restart Desktop after it)
#        ./connect-claude.sh --set on|off    lets Claude set the dial with throttle_set (off by default; run after --mcp on, restart Desktop)
#        ./connect-claude.sh --hook on|off   the gate that holds heavy jobs in EVERY Claude Code session on this Mac
#        ./connect-claude.sh --rules on|off  the instruction block (claude-rules.md) in ~/.claude/CLAUDE.md
#        ./connect-claude.sh --rules print   show that block, with the path of this folder filled in
# Run --hook on and --rules on again after throttle-gate.sh or claude-rules.md changes: they install a copy.
# Each settings file is copied to <file>.throttle-backup-<time> before it changes.
set -euo pipefail
dir="$(cd "$(dirname "$0")" && pwd)"
hook="$HOME/.claude/hooks/throttle-gate.sh"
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
  cp -p "$file" "$file.throttle-backup-$(date +%Y%m%d-%H%M%S)"
  cat "$tmp" > "$file"; rm -f "$tmp"   # cat keeps the file's permissions and links
}
block() { # the instruction block with the path of this folder filled in: ~ for the home folder, spaces escaped
  local path home='~'
  path=$(printf '%q' "$dir/throttle")
  path=${path/#"$HOME"/$home}
  sed "s|THROTTLE_PATH|$(printf '%s' "$path" | sed 's/[\\&|]/\\&/g')|g" "$dir/claude-rules.md"
}
rules() { # on|off: take the old block out of CLAUDE.md, and for "on" put the new one at the end. The rest of the file stays.
  local file="$HOME/.claude/CLAUDE.md" tmp
  mkdir -p "$HOME/.claude"; [[ -e $file ]] || touch "$file"
  # Both marks, or none. With only one of them a delete could take your own text. "warmth" is the old name.
  local name
  for name in throttle warmth; do
    [[ $(grep -c "$name:start" "$file") == $(grep -c "$name:end" "$file") ]] || { echo "$file has a broken $name block, so it was not changed." >&2; exit 1; }
  done
  tmp=$(mktemp "$file.XXXXXX")
  sed -e '/<!-- throttle:start -->/,/<!-- throttle:end -->/d' -e '/<!-- warmth:start -->/,/<!-- warmth:end -->/d' "$file" > "$tmp"
  if [[ $1 == on ]]; then block >> "$tmp"; fi
  cp -p "$file" "$file.throttle-backup-$(date +%Y%m%d-%H%M%S)"
  cat "$tmp" > "$file"; rm -f "$tmp"
}
ours='map(select(any(.hooks[]?; (.command // "") | test("(throttle|warmth)-gate[.]sh")) | not))'
code_cli() { # is there a `claude` command? Many people use Claude Code inside the Claude app and have none
  command -v claude >/dev/null 2>&1 && return 0
  echo "There is no claude command here, so only Claude Desktop gets the server. The hook and the rules work without it."
  return 1
}
drop_old_server() { # the entry under the old name, Warmth
  claude mcp remove --scope user warmth >/dev/null 2>&1 || true
  [[ ! -e $desktop ]] || ! grep -q '"warmth"' "$desktop" || merge "$desktop" 'del(.mcpServers.warmth)'
}

case "${1:-} ${2:-}" in
  "--mcp on")
    drop_old_server
    if code_cli; then
      claude mcp remove --scope user throttle >/dev/null 2>&1 || true
      claude mcp add --transport stdio --scope user throttle -- /usr/bin/python3 "$dir/throttle_mcp.py"
    fi
    merge "$desktop" '.mcpServers.throttle = {command: "/usr/bin/python3", args: [$p]}' --arg p "$dir/throttle_mcp.py"
    echo "Mac Throttle server is on. Restart Claude Desktop to see it there." ;;
  "--set on")
    merge "$desktop" 'if .mcpServers.throttle then .mcpServers.throttle.env.THROTTLE_MCP_ALLOW_SET = "1" else error("run --mcp on first") end'
    if code_cli; then
      claude mcp remove --scope user throttle >/dev/null 2>&1 || true
      claude mcp add --transport stdio --scope user throttle -e THROTTLE_MCP_ALLOW_SET=1 -- /usr/bin/python3 "$dir/throttle_mcp.py"
    fi
    echo "Claude can now set the dial with throttle_set, when you ask. Restart Claude Desktop to see it there. --mcp on turns this off again." ;;
  "--set off")
    merge "$desktop" 'if .mcpServers.throttle.env then del(.mcpServers.throttle.env.THROTTLE_MCP_ALLOW_SET) else . end | if .mcpServers.throttle.env == {} then del(.mcpServers.throttle.env) else . end'
    if code_cli; then
      claude mcp remove --scope user throttle >/dev/null 2>&1 || true
      claude mcp add --transport stdio --scope user throttle -- /usr/bin/python3 "$dir/throttle_mcp.py"
    fi
    echo "Claude can no longer set the dial. Restart Claude Desktop." ;;
  "--mcp off")
    drop_old_server
    claude mcp remove --scope user throttle 2>/dev/null || true
    [[ ! -e $desktop ]] || merge "$desktop" 'del(.mcpServers.throttle)'
    echo "Mac Throttle server is off." ;;
  "--hook on")
    mkdir -p "$(dirname "$hook")"
    sed "s|THROTTLE_PATH|$dir/throttle|" "$dir/throttle-gate.sh" > "$hook"; chmod 700 "$hook"
    rm -f "$HOME/.claude/hooks/warmth-gate.sh"
    merge "$settings" ".hooks.PreToolUse = ((.hooks.PreToolUse // []) | $ours) + [{matcher: \"Bash\", hooks: [{type: \"command\", command: \$c, timeout: 10}]}]" --arg c "\"$hook\""
    echo "Gate is on: new heavy jobs in Claude Code wait while the Mac is too warm." ;;
  "--hook off")
    merge "$settings" "if .hooks.PreToolUse then .hooks.PreToolUse |= ($ours) else . end | if .hooks.PreToolUse == [] then del(.hooks.PreToolUse) else . end | if .hooks == {} then del(.hooks) else . end"
    rm -f "$hook" "$HOME/.claude/hooks/warmth-gate.sh"
    echo "Gate is off." ;;
  "--rules on") rules on; echo "The instruction block is in ~/.claude/CLAUDE.md." ;;
  "--rules print") block ;;
  "--rules off") rules off; echo "The instruction block is out of ~/.claude/CLAUDE.md." ;;
  *) echo "usage: connect-claude.sh --mcp on|off | --set on|off | --hook on|off | --rules on|off|print" >&2; exit 2 ;;
esac
