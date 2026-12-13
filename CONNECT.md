# Claude and Warmth: what is connected, and how to switch it off

| Part | Where | What it does |
| --- | --- | --- |
| Warmth server | `~/.claude.json` (Claude Code), `~/Library/Application Support/Claude/claude_desktop_config.json` (Claude Desktop) | Claude can read the limits and ask before a heavy job. It cannot change the level |
| Build gate | `~/.claude/hooks/warmth-gate.sh` and `hooks` in `~/.claude/settings.json` | Holds new builds, tests and simulators in Claude Code while `warmth go` says hold |
| Instructions | the block between `warmth:start` and `warmth:end` in `~/.claude/CLAUDE.md` | Tells every Claude Code session on this Mac to ask first and stay inside the limits |

The gate and the instructions are for Claude Code. Claude Desktop chats get only the server.

## Switch it all off

```bash
cd ~/Code/mac-heat-check
./connect-claude.sh --mcp off     # server, in Claude Code and Claude Desktop
./connect-claude.sh --hook off    # build gate
sed -i '' '/<!-- warmth:start -->/,/<!-- warmth:end -->/d' ~/.claude/CLAUDE.md
```

Then restart Claude Desktop. You can also run only one of them. The app itself keeps running.

By hand, without the script:

```bash
claude mcp remove --scope user warmth
```

Then take `warmth` out of the Desktop config, take the `warmth-gate.sh` entry out of `~/.claude/settings.json`, and delete `~/.claude/hooks/warmth-gate.sh`.

## Switch it on again

```bash
./connect-claude.sh --mcp on
./connect-claude.sh --hook on
```

The script does not write the instruction block. Ask Claude to add it again.

## Go back to a backup

Each change keeps a copy beside the file, named `.warmth-backup-<date>-<time>`. List them, then copy one back:

```bash
ls -la ~/.claude.json.warmth-backup-* ~/.claude/settings.json.warmth-backup-* ~/Library/Application\ Support/Claude/*.warmth-backup-*
cp -p ~/.claude/settings.json.warmth-backup-DATE-TIME ~/.claude/settings.json
```

A backup also undoes everything else that changed in that file since then, so the commands above are the better way. There was no `CLAUDE.md` before, so it has no backup.

## Good to know

- `warmth go` holds **every** heavy job when the simulators are at the limit, builds too. `warmth_can_start` with `build` only counts builds, so it can allow a build that the gate holds. The hold wins.
- The gate works at once, also in sessions that are already open.
- The gate reads the text of a command. A command that only mentions a build, for example inside brackets in a quoted text, can be held by mistake.
- The gate lets a command run when anything goes wrong. It never stops or pauses a running job.
- `claude mcp list` shows if `warmth` is connected.
