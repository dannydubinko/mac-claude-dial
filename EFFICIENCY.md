# What the dial costs in the background

Measured on 13 Dec 2026 on a 12-core Apple silicon Mac, pop-up closed, no sudo. CPU, wakeups and memory come from the kernel's own counters for the process (`proc_pid_rusage`). 100% is one core.

| | Before | After, idle | After, chip around 60°C or above |
| --- | --- | --- | --- |
| CPU, app | 0.33% | 0.03 to 0.06% | 0.14 to 0.17% |
| CPU, child processes | 0.19% | 0 | 0 |
| Wakeups per second | 1.5 | 0.4 to 0.7 | 0.5 to 0.7 |
| Child processes started | 1 every 10 s | none | none |
| Status file writes per minute | 6 | 1 | 3 to 5 |
| Memory (resident) | 51 MB | 28 MB, steady over 9 minutes | same |

Before: 2 minutes, on the charger, chip 47 to 51°C. After: 9 slices of one minute, on battery, where the app reads every 60 s. On the charger it reads every 30 s when idle; that was not measured separately. The power source also differs between the two runs, so compare the size of the change, not the last digit. `top` shows 0 idle wakeups in both; the wakeups above are interrupt wakeups.

A run in which the pop-up was opened is left out: it peaks near 5% for a few seconds, and memory rises to about 53 MB before it falls again.

## What changed

1. **Sensors are read inside the app.** It started the `sensors` tool every 10 s. The scripts still use the tool.
2. **The pace follows the need**: 10 s when the chip is at 60°C or more, a build runs, macOS reports heat or the pop-up is open. Otherwise 30 s, or 60 s on battery and in Low Power Mode. No readings while the screen sleeps. macOS reports a change of its thermal state at once.
3. **No 10-second clock for modes and schedule.** One timer is set for the next moment that matters. macOS tells the app when the level file changes, so `throttle set` shows up at once.
4. **Nothing is drawn when nothing changed.** The pill is redrawn only for a new value. The pop-up and the menu were refilled every 10 s while closed; now they are filled when they open.
5. **The status file** is written when a value changes, and at least once a minute.
6. One look at your own processes for simulators and builds, not two looks at every process. This stays on at every level: it is one cheap call, and the Claude server needs the numbers.
7. Timers have room to move (10%), so macOS can group them. The work runs at utility priority, and the app no longer blocks App Nap.
8. `throttle go` and `heat-check` count simulators with `pgrep`, not `simctl`.

With the safety actions on (they are off by default) the app never rests, reads at least every 30 s, every 10 s near the limit, and writes the file each time, because the watchdog needs that. A pause of 90 seconds could last up to 10% longer; now it ends on time.

## Not checked

The rest while the screen sleeps was checked as a rule (`--test-pace`), not with a real sleeping screen. Low Power Mode the same.
