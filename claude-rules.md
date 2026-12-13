<!-- warmth:start -->
## Warmth: limits for heavy work on this Mac
- Before each heavy build or test run, call `warmth_can_start` with `build` and look at `can_build`, or run `~/Code/mac-heat-check/warmth go build` (exit 1 = hold).
- Before you boot a simulator, look at `can_boot_simulator`, or run `~/Code/mac-heat-check/warmth go simulator`.
- Too many simulators holds only new simulators. Builds and tests are allowed then: use a simulator that is already booted, and do not boot a new one.
- On any other hold (chip too hot, thermal state, heat-check HOT, too many builds), do light work (reading, editing, planning) and try again in about 5 minutes. If the tool and the build gate disagree, the hold wins. Never go around it.
- Stay within `max_threads`, `max_simulators` and `max_builds` from `warmth_status`. They count for the whole Mac, not for each session.
- Shut down simulators you booted when you are done with them. Leave all others alone.
- If a hold lasts over 30 minutes, tell the user why, with the numbers.
- Never set the level, the limits or the timer, and never touch Safety actions. Those are the user's.
<!-- warmth:end -->
