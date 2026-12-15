# Handoff: Warmth, to the project "Mac Dial"

State on 13 December 2026. Branch `warmth-strip-panel`, local git only. Start here, then read [README.md](README.md).

## What it is

A menu bar dial that sets how warm the Mac may run, from Sleep (5) to Forge (100). The owner keeps using the Mac while Claude works in the background and stays inside the limits. The limit is advice: the app changes nothing on the Mac unless "Claude follows the dial" or Safety actions are on.

## What is built

| Part | State |
| --- | --- |
| Menu bar app | Pop-up with five modes (Sleep, Lap, Design, Build, Forge). Hush was removed on 14 December 2026, because it was too close to Lap, settings, own limits per mode, weekly schedule |
| Mode durations | 30 min, 1, 2, 4, 8, 12, 24 hours or Stay on. Build: 4 hours, then Lap. Forge: 2 hours, then Build |
| Pill | Three separate settings: pill colour, text and icon colour, opacity. Icons: Gauge, Ring (default), Bars, Dots |
| `warmth` command | Level, limits, timer, and `go build` / `go simulator` / `go thread`: may a heavy job start, and if not, why |
| `heat-check` | One report: temperature, load, memory, simulators, verdict OK / WARM / HOT |
| Status file | `~/Library/Application Support/WarmthDial/thermal.json`, at least once a minute while the screen is awake |
| Forge | No fixed number of threads, simulators and builds (99 in the files). Chip limit 90°C, thermal state, fans, memory and load still hold new jobs, and the gate leaves about a minute between two starts (`warmth go KIND --start`, `last-start` in the status folder). Other modes: Sleep 43, Lap 58, Design 68, Build 78°C |
| Pace | `warmth pace`: one, steady or full, and how many more jobs fit. `warmth_can_start` gives it too |
| Fans | Build: slow fans give 1 more build and thread. Build and Forge: fans near their maximum with a chip that gets warmer hold new jobs. Read only, from the SMC. Rules: `FanRules` in `WarmthMenu.swift`; the `warmth` script reads the result from the status file. Measured on an M4 Pro: under load up to 75°C the fans stayed at their slowest, so the extra room is there most of the time |
| Fan record | `fans.csv` in the status folder, one line at each reading while a build runs or the fans work, at most 2 MB. Next step: after a few days of work, read it and propose better numbers for `FanRules`. The owner decides |
| Claude server | `warmth_mcp.py`, local, over stdio, no network. `warmth_can_start` answers `can_build` and `can_boot_simulator` |
| Build gate | Claude Code hook. Heat and too many builds hold builds. Too many simulators holds only new simulators |
| Claude follows the dial | Built, OFF by default, its own switch in Settings > General. Too much for the mode: Claude's builds and tests slow down (efficiency cores), then pause one a minute, newest first, never the last one. Room again: they go on. Pausing needs the watchdog. Held jobs queue with `warmth wait`. `warmth jobs` shows it |
| Safety actions | Built, but OFF by default. The watchdog they need is separate and not installed by default |
| Background cost | About 0.03 to 0.06% of one core idle, 0.14 to 0.17% when warm, 28 MB. See [EFFICIENCY.md](EFFICIENCY.md) |

**Needs one run by the owner:** the gate and the instruction block are installed as copies. The "builds only" rule counts after:

```bash
./connect-claude.sh --hook on && ./connect-claude.sh --rules on
```

Until then the older copies hold builds too when there are too many simulators. To check: `grep "go build" ~/.claude/hooks/warmth-gate.sh` prints a line when the new gate is in.

## File map

| File | What it does |
| --- | --- |
| `WarmthMenu.swift` | The whole app: modes, pill, pop-up, settings, schedule, status file, safety rules |
| `warmth` | All limit rules. The app and the scripts ask it, so change limits only here |
| `heat-check`, `sensors.swift` | Report, and the temperature reader for the scripts |
| `warmth_mcp.py` | Claude server. It asks `warmth go`, like the gate, and has no rules of its own |
| `warmth-gate.sh`, `claude-rules.md` | Sources of the installed gate and instruction block |
| `connect-claude.sh`, `CONNECT.md` | Switch the Claude parts on and off |
| `prove-claude.py` | Proof that the script, the gate and the server in Claude Code and Claude Desktop give the same answer |
| `install-login-item.sh`, `warmth-watchdog.sh` | Start at login; let paused builds go on after a crash |
| `duration-icons.html`, `popup-variations.html`, `power-level-gradients.html` | Design mockups |

Outside this folder:

| Place | What |
| --- | --- |
| `~/.nook-warmth-level`, `~/.nook-warmth-limits` | Level with its timer, and own limits |
| `~/Library/Application Support/WarmthDial/` | Status file, notes between sessions, pause journals (`pause.json`, `follow.json`), the queue, and the simulators Claude started (`claude-boots`, `sims-off`) |
| `~/Library/Logs/WarmthDial.log` | Log |
| `~/Library/LaunchAgents/local.warmthmenu.plist` | Start at login |
| `~/.claude/hooks/warmth-gate.sh`, `~/.claude/settings.json`, `~/.claude/CLAUDE.md`, `~/.claude.json`, Claude Desktop config | The Claude parts |

## Build and run

Apple silicon, macOS 26 or later, Xcode command line tools.

```bash
swiftc -O sensors.swift -o sensors
swiftc -O WarmthMenu.swift -o WarmthMenu
./install-login-item.sh
```

Checks: `./WarmthMenu --test-fans`, `--test-record`, `--test-follow`, `--test-plan`, `--test-safety`, `--test-pace`, `--test-timer`, `--test-look`. `--sheet out.png` draws every pill.

Only one app runs for each home folder (`app.lock`): a second one waits 10 seconds, then ends. An unknown `--` option ends with an error and starts nothing. A test run with made-up readings needs its own `HOME`.

## Moving the folder

The login item, the gate and the server hold the full path of this folder. To move it:

1. From the old place: `./install-login-item.sh --remove`, then `./connect-claude.sh` with `--mcp off`, `--hook off` and `--rules off`.
2. Move the folder. Change its path in `claude-rules.md` and `CONNECT.md`.
3. From the new place: `./install-login-item.sh`, then `--mcp on`, `--hook on` and `--rules on`. Restart Claude Desktop and open sessions.

A new app name is a bigger step: the saved settings belong to the name `WarmthMenu`, and the folder name `WarmthDial` is in the app, the scripts and the server.

## Switch it off

[CONNECT.md](CONNECT.md) has every step for the Claude parts. `./install-login-item.sh --remove` quits the app and stops it at login.

## Rules from the owner

- Safety actions stay OFF until the owner says so.
- When the dial goes down, Claude's work shrinks only to what the mode allows. The last job is slowed, never paused (the owner's choice, 13 December 2026), also when Sleep then stays over its limit.
- No dimming of the screen.
- Local git only: no push. `origin` still points to the GitHub repository; the owner will delete that repository.
- The mode on the dial sets the limits. There is no separate heat rule.
- Claude follows the pace of the mode: Sleep and Lap one heavy job at a time, Design and Build up to the limits, Forge uses the room. Claude may ask for a higher mode, and the owner turns the dial.
- Claude never sets the mode, the level, the limits or the timer, never closes simulators it did not start, and never goes around a hold.
- No personal data, emails or full home folder paths in the files.

## Open ideas, none started

- iPhone app with a Control Center button, through the owner's own iCloud.
- Release from a website, with Developer ID and notarization. The App Store is unlikely: the app uses private sensor calls and starts scripts.
- Desktop widget.
- A small "i" button that explains the kind of work for each mode. Today that is only hover text.
- Reading the limits from anywhere (web, phone). The server is local now; an online link costs privacy. The owner wants to discuss this later.

## Known limits

- A macOS update can break the private temperature calls, and the fan keys. Without fan data the limits are the plain ones of the mode.
- Fans near their maximum were tested with made-up readings only.
- The gate reads command text. It can miss a hidden command, or hold one that only mentions a build. [CONNECT.md](CONNECT.md) lists what it cannot see.
- Follow the dial knows a job by its parents: `xcodebuild`, `swift build` or `swift test` under Claude Code. A job that cut the link to Claude (`nohup`, a daemon) and builds through the iOS Simulator tool of Claude Desktop are not seen. A paused test can fail, because its app in the simulator goes on.
- The rest while the screen sleeps was checked as a rule, not with a real sleeping screen.
- `WarmthMenu.new`, if it is there, is an untracked build output.
