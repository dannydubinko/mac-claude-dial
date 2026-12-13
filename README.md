# Warmth

A small macOS menu bar dial that sets how warm your Mac may run, plus two command line tools. No sudo, no passwords.

The limit is advice for your own scripts: it does not throttle the Mac by itself. Scripts ask `warmth go` before they start a heavy job.

## What is here

| File | What it does |
| --- | --- |
| `WarmthMenu.swift` | Menu bar app. Left click: glass pop-up with the power levels. Gear: settings and your own schedule. Right click: full menu |
| `warmth` | Sets the warmth level (1-100) and answers "may a heavy job start?" |
| `heat-check` | One short report: temperature, load, memory, simulators, verdict |
| `sensors.swift` | Reads the temperature sensors |
| `install-login-item.sh` | Starts the menu bar app at login (`--remove` undoes it) |

## Build and run

Needs an Apple silicon Mac, macOS 26 or later (the pop-up uses Liquid Glass) and the Xcode command line tools.

```bash
swiftc -O sensors.swift -o sensors
swiftc -O WarmthMenu.swift -o WarmthMenu
./install-login-item.sh
```

## Command line

```bash
./heat-check
./warmth set 55
./warmth go && echo "ok to start a heavy job"
```

## Good to know

- Temperatures use private Apple calls, so a macOS update may break them.
- Settings are plain text files in your home folder, named `.nook-warmth-*`.

## Contributing

Open an issue first for bigger changes. Keep the limit rules in `warmth`, so the app and the scripts agree. Do not commit home folder paths, machine names or private emails.
