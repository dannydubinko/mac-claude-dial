# Claude and Mac Throttle: what is connected, and how to switch it off

| Part | Where | What it does |
| --- | --- | --- |
| Mac Throttle server | `~/.claude.json` (Claude Code), `~/Library/Application Support/Claude/claude_desktop_config.json` (Claude Desktop) | Claude can read the limits and ask before a heavy job. It cannot change the level, unless you run `./connect-claude.sh --set on`: then `throttle_set` can set a mode when you ask |
| Build gate | `~/.claude/hooks/throttle-gate.sh` and `hooks` in `~/.claude/settings.json` | Holds new builds and tests in Claude Code while `throttle go build` says hold, and new simulators while `throttle go simulator` says hold |
| Instructions | the block between `throttle:start` and `throttle:end` in `~/.claude/CLAUDE.md` | Tells every Claude Code session on this Mac to ask first, stay inside the limits and follow the pace of the mode |

The gate and the instructions are for Claude Code. Claude Desktop chats get only the server.

## Prove that it works

```bash
./prove-claude.py
```

It compares the answers of `throttle go`, the gate and the server, now and with made-up readings. It starts no build and changes nothing.

## Switch it all off

```bash
cd mac-claude-dial                # the folder you cloned
./connect-claude.sh --mcp off     # server, in Claude Code and Claude Desktop
./connect-claude.sh --hook off    # build gate
./connect-claude.sh --rules off   # instructions
```

Then restart Claude Desktop. You can also run only one of them. The app itself keeps running.

By hand, without the script:

```bash
claude mcp remove --scope user throttle
```

Then take `throttle` out of the Desktop config, take the `throttle-gate.sh` entry out of `~/.claude/settings.json`, and delete `~/.claude/hooks/throttle-gate.sh`.

## Switch it on again

```bash
./connect-claude.sh --mcp on
./connect-claude.sh --hook on
./connect-claude.sh --rules on
```

`--hook on` and `--rules on` install a **copy**. Run them again after `throttle-gate.sh` or `claude-rules.md` changes. `throttle` and the server run from this folder; open sessions keep the old server until they restart.

## Go back to a backup

Each change keeps a copy beside the file, named `.throttle-backup-<date>-<time>`. List them, then copy one back:

```bash
ls -la ~/.claude.json.throttle-backup-* ~/.claude/settings.json.throttle-backup-* ~/Library/Application\ Support/Claude/*.throttle-backup-*
cp -p ~/.claude/settings.json.throttle-backup-DATE-TIME ~/.claude/settings.json
```

A backup also undoes everything else that changed in that file since then, so the commands above are the better way.

## The pace of each mode

| Mode | Pace | What Claude does |
| --- | --- | --- |
| Sleep, Lap | `one` | One heavy job at a time |
| Design, Build | `steady` | Jobs side by side when the work needs it, up to the limits of the mode |
| Forge | `full` | Uses the room: independent builds, tests and simulators side by side, with about a minute between two starts |

Claude may ask you for Forge or a higher mode and say why. It does not turn the dial on its own. If you ran `--set on`, it can set a mode or level when you tell it to. The pace is a hint from `throttle pace`; the gate does not check it. The gate stays the hard stop for the limits.

## Good to know

- Too many simulators holds only commands that boot a new one: `simctl boot`, and `xcodebuild test` when `-destination` names a simulator (by `id=` or `name=`) that is not booted. Builds, `swift test` and fastlane go on. No simulator is closed.
- When the gate cannot tell which simulator a test uses (no `-destination`, or a variable in it), it lets the test run. It compares only the name, not the iOS version. It also does not see `simctl bootstatus -b`, the Simulator app, or a simulator that fastlane boots.
- A hot chip, thermal state serious or critical, heat-check HOT and too many builds hold everything.
- `throttle go` without a word is the strict question, the same as `throttle go simulator`.
- The server and the gate ask the same `throttle go`, so they use the same rules, also the heat-check verdict (memory and load). The Mac can change between the two questions: then the hold wins.
- If `throttle go` gives no clear answer, the server says no, and the gate lets the command run.
- The gate works at once, also in sessions that are already open.
- The gate reads the text of a command. A command that only mentions a build, for example inside brackets in a quoted text, can be held by mistake.
- The gate lets a command run when anything goes wrong. It never stops or pauses a running job. The app does that, only with the switch "Claude follows the dial" on (see README).
- `claude mcp list` shows if `throttle` is connected.
