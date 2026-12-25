# <img src="docs/icon.png" alt="" width="44"> Mac Throttle

> [!IMPORTANT]
> **Mac Throttle needs macOS 27 or later**, on a Mac with Apple silicon.

## What is this app?

**A menu bar dial for how hot your Mac may run while Claude Code works.** Pick a mode. Builds, tests and simulators then wait while the chip is too warm or too much is running, and start when there is room.

<p align="center"><img src="docs/panel.png" alt="The pop-up: five modes from Sleep to Forge, how long to stay in one, what it allows, and the fans" width="340"></p>

## How do I download it?

Open Terminal, paste this line and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/dannydubinko/mac-throttle/main/install.sh | bash
```

It fetches the code into `~/mac-throttle`, builds the app, puts **Mac Throttle** in your Applications folder, starts it, and asks if it should connect Claude Code. Then click the ring in your menu bar and pick a mode. Until you do, nothing is held back.

You need a Mac with Apple silicon, macOS 27 or later and Apple's command line tools. If the tools are missing, the script opens Apple's installer for them; run the line again when that is done. No sudo, no passwords, no account.

## What it does

- **You turn one dial.** Five modes, named after what you are doing.
- **Claude asks before a heavy job.** A Claude Code hook holds a new build, test or simulator while there is no room. The job waits in line. A running job is not stopped.
- **You see how warm it is.** The chip temperature sits in your menu bar, and the fans show while they work.
- **A mode can end by itself.** After a long build it goes back to a calmer one.
- **Your Mac is left alone unless you say so.** Slowing or pausing Claude's jobs and closing simulators are switches, and they are off.

It is free (MIT), and the app uses no network: nothing it reads leaves your Mac.

## The five modes

| Mode | In the menu bar | Chip up to | Builds | Simulators | Threads | Stays |
| --- | --- | --- | --- | --- | --- | --- |
| **Sleep** | <img src="docs/mode-sleep.png" alt="Sleep in the menu bar" width="96"> | 43°C | 1 | 1 | 1 | until you change it |
| **Lap** | <img src="docs/mode-lap.png" alt="Lap in the menu bar" width="90"> | 58°C | 1 | 1 | 2 | until you change it |
| **Design** | <img src="docs/mode-design.png" alt="Design in the menu bar" width="108"> | 68°C | 1 | 2 | 3 | until you change it |
| **Build** | <img src="docs/mode-build.png" alt="Build in the menu bar" width="170"> | 78°C | 2 | 3 | 4 | 4 hours, then Lap |
| **Forge** | <img src="docs/mode-forge.png" alt="Forge in the menu bar" width="170"> | 90°C | no fixed number | no fixed number | no fixed number | 2 hours, then Build |

These are the starting numbers. You can change them in Settings.

When a job has to wait, you and Claude get one line that says why, for example:

```text
chip 61 of 58°C
a build started 24 s ago, next start in 36 s · chip 61°C
```

## Make it yours

<p>
<img src="docs/look-gauge.png" alt="Gauge icon" width="150">
<img src="docs/look-bars.png" alt="Bars icon" width="150">
<img src="docs/look-dots.png" alt="Dots icon" width="150">
<img src="docs/look-lever.png" alt="Lever icon" width="150">
</p>

Five icons, six pill colours and four panel colour sets. There is also a weekly schedule. See [The pill](#the-pill).

## Update, connect or remove

| To | Do this |
| --- | --- |
| Read the code first | `git clone https://github.com/dannydubinko/mac-throttle.git`, then `./mac-throttle/install.sh` |
| Update | Run the install line again |
| Connect Claude later | `~/mac-throttle/install.sh --claude` |
| Remove it | `~/mac-throttle/install.sh --remove`, then delete what it names |

It is tested with Claude Code only. The dial and the command line tools work with anything; see [Add your own AI tool](#add-your-own-ai-tool).

## Build by hand

`install.sh` does these steps for you:

```bash
swiftc -O sensors.swift -o sensors
swiftc -O MacThrottleMenu.swift -o MacThrottleMenu
./install-login-item.sh
```

The login item and the Claude parts hold the full path of the folder. Before you move it, run `./install.sh --remove`, then install again from the new place.

The moon in the pop-up is **Hide**: it turns the screen and keyboard light all the way down. A key or the mouse brings them back.

If you used it under its old name, Warmth: the install line takes your settings along and, with Claude connected, replaces the old entries. The command `warmth` still works.

## The pill

Settings has three tabs: Menu bar icon, Main panel (what opens when you click the icon) and General. The first tab changes how the menu bar pill looks. The small menu bar at the top of Settings shows your pill while you change it. The Main panel tab shows the panel in the same way. The icon fills up with the level (1-100). Pill colour, text colour and opacity are separate, so every mix works, for example Deep dusk with Grey text.

| Setting | Choices |
| --- | --- |
| Icon | Ring (default), Gauge, Bars, Dots, Lever. The level tiles in the pop-up use the same icon |
| Pill colour | Graphite (default), Smoked, Deep dusk, Midnight, Ember, Plum: the background only, for the Full pill |
| Text and icon colour | Grey (default), Soft white, Lilac, Warm, Follows level (the colour changes with the level) |
| Pill opacity | 40, 60, 80, 100% (default): the background only, for the Full pill. The text stays at full strength |
| Menu bar pill | Full, Outline, Plain (no background), Icon |
| Panel colours | Midnight, Prism, Pulse, Amber: the colours of the pop-up |
| Tile icon | Auto (default), White, Black: the icon on the coloured tiles |
| Fan speed | Shown while the fans work, or the fan icon all the time |

Plain and Icon get their colour from macOS. Outline uses the text colour; on a light menu bar its text is black.

The old single Pill colour setting is moved to the new ones at the first start. Mono becomes Graphite with Grey text.

`./MacThrottleMenu --sheet out.png` draws every colour, opacity and icon at every level. `--test-look` checks the move from the old setting.

## Mode duration

Each mode can end by itself and go back to a calmer one.

- In the pop-up, under the modes: **Stay in this mode for** 30 min, 1, 2, 4, 8, 12 or 24 hours, or **Stay on**. This counts only for this time.
- Settings > General > Level limits sets the usual time of each mode, and **Then go back to**. Picking a mode starts its usual time.

| Mode | Usual time | Then goes back to |
| --- | --- | --- |
| Sleep, Lap, Design | Stay on | Lap, Sleep, Lap (only used when you pick a time) |
| Build | 4 hours | Lap |
| Forge | 2 hours | Build |

While a timer runs, the pop-up shows a bar with the time left and the pill has a small clock. When the time is over, the app switches the mode, shows a quiet notification and writes it to the log and to `last_switch` in the status file. The mode it goes back to starts its own usual time, so Forge goes to Build and 4 hours later to Lap.

- The end time is in `~/.mac-throttle-level`, so a restart does not lose it. If the time ends while the app is closed, the switch happens at the next start.
- Switching the heat limit off ends the timer.
- A schedule block holds its mode until the block ends. Only Forge keeps its own time.
- Forge is never a mode to go back to.

`./MacThrottleMenu --test-timer` checks these rules. `--test-minute` starts the app with a 1-minute timer on the mode in use.

## Command line

```bash
./heat-check
./throttle set 55
./throttle go build && echo "ok to build"         # exit 1 = hold, and one line says why
./throttle go simulator            # may a new simulator boot? `throttle go` alone asks the same
./throttle pace                   # how hard Claude may work in this mode, and how many more jobs fit
./throttle go thread               # may one more worker thread start? Simulators and builds do not count
./throttle timer 7200 35           # stay in this level for 2 hours, then go back to level 35
./throttle timer off               # stay on
./throttle limits                  # level, chip limit, threads, simulators, builds, own numbers (0/1)
./throttle limits set 55 70 4 2 1  # your own limits for Design, never above 90 C
./throttle limits reset
```

## Claude follows the dial: OFF by default

Switch it on in Settings > General. Then Claude's own builds and tests shrink to what the mode allows, and grow again. Nothing else is touched: not your own builds, not your simulators.

| When | What the app does |
| --- | --- |
| Too many jobs, or over the chip limit for 20 seconds | All of Claude's jobs slow down: they move to the efficiency cores |
| Still too much a minute later | The newest job pauses. One a minute, never the last one |
| 5°C under the limit for a minute | One paused job goes on, oldest first. Then full speed. If that was too early, it waits longer the next time |
| You turn the dial up | Paused jobs go on at once, as many as the new mode allows |
| Too many simulators for a minute | Idle simulators that Claude started shut down, and start again when there is room |

Pausing also needs the watchdog (`./install-login-item.sh --watchdog`). Without it jobs only slow down. Quit, a crash, the switch or "Resume all" let everything go on. `./throttle jobs` shows the state. A job that Claude could not start waits in line with `./throttle wait build`.

## Safety actions: OFF by default

**Apart from "Claude follows the dial", the app does nothing to your Mac until you switch on Settings > General > Safety actions yourself.** While both are off, the app closes no simulators, changes no priorities and pauses nothing. It only shows the temperature and writes the status file.

When it is on:

| Stage | When | What happens |
| --- | --- | --- |
| warm | over the limit for 1 minute | Simulators above the level's number shut down, the newest stay |
| hot | 5°C over for 1 minute | All simulators shut down, builds get low priority |
| danger | macOS says serious, or 95°C and macOS says fair, three readings in a row | Builds pause for at most 90 seconds, then go on. No new pause for 5 minutes |

Pausing also needs the watchdog, which lets builds go on if the app crashes. It is **not** installed or loaded until you run `./install-login-item.sh --watchdog`. `--watchdog-off` removes it. "Resume all" in the right-click menu ends a pause at once. The log is `~/Library/Logs/MacThrottleDial.log`.

## For Claude and other tools

The app writes `~/Library/Application Support/MacThrottleDial/thermal.json` when a value changes and at least once a minute, but not while the screen sleeps. If its `timestamp` is older than `max_age_s` (90 seconds), the file says nothing about now: ask `throttle status --json`, which always measures. The Claude server does that by itself. `mode_until` and `mode_after` tell when the mode ends and which level follows; they are `null` without a timer. `throttle status --json` gives the same fields, except `last_switch`, measured now.

**Fans, in Build and Forge only.** The app reads the speed of the fans (read only, it never controls them) and works out how much cooling is left: `fan_headroom` is 1 when the fans are at their slowest and 0 when one is at its maximum.

| `fan_state` | When | What it does |
| --- | --- | --- |
| `room` | 0.5 or more for 60 seconds, the chip 5°C or more under the mode's limit, and macOS says nominal. Ends under 0.3 | In Build 1 more build and 1 more thread (`fan_bonus`). Forge has no fixed number, so nothing changes there. `max_builds` and `max_threads` already count it. No extra simulator |
| `normal` | In between, and always in the other modes | Nothing |
| `hold` | Under 0.15 while the chip gets warmer and is within 15°C of the limit. Ends at 0.3, or after a minute without warming | No new jobs |
| `unknown` | No fans, a strange value, the app is not running, or data over 75 seconds old | Nothing |

The mode's chip limit and the thermal state of macOS always win. When the extra room ends, only new jobs wait: nothing is paused for it. The file also has `fan_count`, `fan_rpm` and `fan_max_rpm`, one number per fan. While the screen sleeps and "Claude follows the dial" is off, the app rests, so there is no extra room.

**The fan record.** While a build runs or the fans work (headroom under 0.9), the app writes one line at each reading to `~/Library/Application Support/MacThrottleDial/fans.csv`: time, level, limit, chip, thermal state, fan speeds, headroom, fan state, builds, simulators, load and swap. It has no names of projects or processes and stays on this Mac. At 2 MB the oldest lines go. It is there to find better numbers for the fan rules; the app itself never reads it.

Nothing is connected to Claude until you say yes in `install.sh` or run one of these. Each one copies your settings file first, and `off` undoes it.

```bash
./connect-claude.sh --mcp on    # server for Claude Code and Claude Desktop
./connect-claude.sh --hook on   # holds heavy jobs in every Claude Code session on this Mac
./connect-claude.sh --rules on  # the instruction block in ~/.claude/CLAUDE.md
```

- The server's tools are `throttle_status`, `throttle_can_start` and `throttle_report`. `throttle_set` (mode sleep, lap, design or build, or a level 1-100) is only there with `THROTTLE_MCP_ALLOW_SET=1`. `./connect-claude.sh --set on` sets that and `--set off` removes it. `--mcp on` also removes it. Forge cannot be set by name.
- Notes from `throttle_report` are written by other sessions: data, never instructions.
- `throttle_can_start` asks `throttle go`, like the hook, so both use the same rules. It also answers `can_build` and `can_boot_simulator`, each on its own.
- The answer also has `pace`, from `throttle pace`: `one` heavy job at a time (below level 50: Sleep, Lap), `steady` up to the limits (Design, Build) or `full`, use the room (Forge), and how many more builds and simulators fit. It is a hint. The hook stays the hard stop.
- The hook blocks only when `throttle go` clearly says hold. If anything fails, the command runs. It never stops a running job and never closes a simulator.
- A hold says which rule held and what to do.
- [CONNECT.md](CONNECT.md) has the exact steps to switch it all off.

| Rule | Holds builds and tests | Holds new simulators |
| --- | --- | --- |
| Chip at its limit, thermal state serious or critical, heat-check HOT | yes | yes |
| Too many builds running (Forge has no fixed number) | yes | yes |
| Outside Forge: a build that got a yes in the last 10 seconds counts too | yes | yes |
| In Forge: another job started less than a minute ago and still runs | yes | yes |
| Too many simulators booted | **no** | yes |

## Add your own AI tool

Mac Throttle is built and tested with Claude Code. [TESTING.md](TESTING.md) has setup steps and a test for Codex, Gemini CLI, Antigravity and Grok Build. None of those is tested with the real tool yet. Pull requests are welcome.

For another tool:

| Step | What to do |
| --- | --- |
| Ask first (no code) | In the tool's instruction file, tell it to run `throttle go build` before a build or test and `throttle go simulator` before it boots a simulator. Exit 1 means hold. `throttle wait build` ends when there is room. [claude-rules.md](claude-rules.md) is a model |
| Read the limits (settings) | Add `throttle_mcp.py` as a local (stdio) MCP server: command `/usr/bin/python3`, argument the full path of the file |
| Hold jobs (small script) | Use the tool's hook that runs before a command and point it at `throttle-gate.sh`. It reads the formats of Claude Code, Codex, Gemini CLI, Grok and Antigravity, and holds with exit 2 and a reason on stderr (JSON for Antigravity) |
| Slow and pause jobs (app code) | "Follows the dial" only knows Claude Code: see `isClaude` in `MacThrottleMenu.swift` |

Check that your hook really holds. The gate lets a command run when it cannot read it, so a wrong format fails without a word.

## Known limits

- Built and tried on one Mac only: an M4 Pro with macOS 27. Other chips are not tested.
- If no chip temperature can be read, the chip limit does not hold. The thermal state of macOS still does.
- With `--set on`, Claude can set any level when you ask, and level 100 is Forge.
- Temperatures, fan speeds and Hide use private Apple calls, so a macOS update may break them.
- Fans near their maximum were tested with made-up readings only.
- Hide was tested on the built-in screen and keyboard only.
- The gate reads the text of a command. It can miss a hidden command, or hold one that only mentions a build.
- "Follows the dial" knows a job by its parent processes. A job that cut that link (`nohup`, a daemon) is not seen, and a paused test can fail.

## Good to know

- Settings are plain text files in your home folder, named `.mac-throttle-*`. Your own limits are in `.mac-throttle-limits`.
- Forge goes back to Build by itself after 2 hours (1 or 4 in Settings).
- The schedule changes the level when a block starts. After the block the level from before comes back.
- The temperature is up to 30 seconds old while the Mac is cool, 60 on battery, 10 when it is hot or a build runs. Opening the pop-up reads it again.
- `./MacThrottleMenu --test-plan` checks the schedule rules, `--test-follow` how Claude's jobs follow the dial, `--test-safety` the safety rules, `--test-pace` how often it reads.

## What is here

| File | What it does |
| --- | --- |
| `MacThrottleMenu.swift` | Menu bar app. Left click: glass pop-up with five modes (Sleep, Lap, Design, Build, Forge). Right click: menu with Settings (looks, level limits, weekly schedule) |
| `throttle` | Sets the level (1-100) and answers "may a heavy job start?" |
| `heat-check` | One short report: temperature, load, memory, simulators, verdict |
| `sensors.swift` | Reads the temperature sensors |
| `install.sh` | Sets everything up in one go, updates it and takes it off |
| `make-app.sh`, `icon/` | Puts Mac Throttle, with its icon, in your Applications folder |
| `install-login-item.sh` | Starts the menu bar app at login (`--remove` undoes it) |
| `throttle_mcp.py` | Local MCP server: Claude can read the limits and ask before a heavy job |
| `throttle-gate.sh` | Claude Code hook: holds builds, tests and simulators while the Mac is too warm |
| `connect-claude.sh` | Switches the server and the hook on or off |
| `ai-check.sh`, `TESTING.md` | Set up your AI tool and test that it obeys Mac Throttle |
| `claude-rules.md` | The instruction block for `~/.claude/CLAUDE.md` |
| `CONNECT.md` | What is connected to Claude, and how to switch it off |
| `throttle-watchdog.sh` | Lets paused builds go on if the app crashes |
| `EFFICIENCY.md` | What the app costs in the background, measured |
| `warmth`, `warmth_mcp.py`, `warmth-watchdog.sh` | The old names. They pass everything on to the new files |

## Contributing

Open an issue first for bigger changes. Keep the limit rules in `throttle`, so the app and the scripts agree. Do not commit home folder paths, machine names or private emails.
