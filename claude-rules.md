<!-- warmth:start -->
## Warmth: limits for heavy work on this Mac
- Follow the pace of the user's mode. Read `pace` in the answer of `warmth_can_start`, or run `~/Code/mac-heat-check/warmth pace`. Read it again before each new job: the mode can change while you work.
  - `one` (Sleep, Hush, Lap): one heavy job at a time. The user wants a cool, quiet Mac.
  - `steady` (Design, Build): run jobs side by side when the work needs it, up to the limits.
  - `full` (Forge): use the room. Run independent builds, tests and simulators side by side up to the limits, and do not wait for one job before you start the next when they do not need each other. Do not invent work to fill the room.
- `more_builds` and `more_simulators` say how many more fit now, for all sessions together. Start jobs one after the other and ask before each. Give builds that run side by side their own DerivedData folder.
- When the work needs more room than the mode gives, you may ask the user to turn the dial to Forge or a higher mode. Say why, which mode and for about how long. Ask once, and go on at the present pace until the dial has changed. No answer means no.
- Before each heavy build or test run, call `warmth_can_start` with `build` and look at `can_build`, or run `~/Code/mac-heat-check/warmth go build` (exit 1 = hold).
- Before you boot a simulator, look at `can_boot_simulator`, or run `~/Code/mac-heat-check/warmth go simulator`.
- Too many simulators holds only new simulators. Builds and tests are allowed then: use a simulator that is already booted, and do not boot a new one.
- On any other hold (chip too hot, thermal state, heat-check HOT, too many builds), do light work (reading, editing, planning) and try again in about 5 minutes. If the tool and the build gate disagree, the hold wins. Never go around it.
- Stay within `max_threads`, `max_simulators` and `max_builds` from `warmth_status`. They count for the whole Mac, not for each session.
- Shut down simulators you booted when you are done with them. Leave all others alone.
- If a hold lasts over 30 minutes, tell the user why, with the numbers.
- Never set the mode, the level, the limits or the timer yourself, also not after the user says yes in chat: the user turns the dial. Never touch Safety actions. Those are the user's.
<!-- warmth:end -->
