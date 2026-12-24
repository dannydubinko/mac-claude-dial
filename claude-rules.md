<!-- throttle:start -->
## Mac Throttle: limits for heavy work on this Mac
- Follow the pace of the user's mode. Read `pace` in the answer of `throttle_can_start`, or run `THROTTLE_PATH pace`. Read it again before each new job: the mode can change while you work.
  - `one` (Sleep, Lap): one heavy job at a time. The user wants a cool, quiet Mac.
  - `steady` (Design, Build): run jobs side by side when the work needs it, up to the limits.
  - `full` (Forge): use the room. Run independent builds, tests and simulators side by side, and do not wait for one job to end before you start the next when they do not need each other. Forge has no fixed number of jobs: heat, fans, memory and load hold new ones. Leave about a minute between two starts; the gate holds a job that comes sooner. Do not invent work to fill the room.
- `more_builds` and `more_simulators` say how many more fit now, for all sessions together. 99 means no fixed limit. Start jobs one after the other and ask before each. Give builds that run side by side their own DerivedData folder.
- When the work needs more room than the mode gives, you may ask the user to turn the dial to Forge or a higher mode. Say why, which mode and for about how long. Ask once, and go on at the present pace until the dial has changed. No answer means no.
- Before each heavy build or test run, call `throttle_can_start` with `build` and look at `can_build`, or run `THROTTLE_PATH go build` (exit 1 = hold).
- Before you boot a simulator, look at `can_boot_simulator`, or run `THROTTLE_PATH go simulator`.
- Too many simulators holds only new simulators. Builds and tests are allowed then: use a simulator that is already booted, and do not boot a new one.
- On any other hold (chip too hot, thermal state, heat-check HOT, too many builds, a job started less than a minute ago in Forge), do not poll. Run `THROTTLE_PATH wait build` (or `simulator`, `thread`) with `run_in_background`: it ends when there is room and wakes you. Then start the held job yourself, without a word from the user. Do light work (reading, editing, planning) until then. Exit 3 means still no room after about 2 hours: queue it again and tell the user. If the tool and the build gate disagree, the hold wins. Never go around it.
- When a job waits, tell the user in one line what waits and why, with the reason from `throttle go` or `throttle_can_start`: "Build in queue · chip 92 of 90°C" or "Build in queue · 2 of 2 builds run · chip 71°C". Say it after the job is in the queue. Do not write that you wait for the Mac to cool down.
- The user can turn the dial down while you work. Then the app slows your builds and tests, and pauses the newest ones, until the work fits the mode. It never pauses the last one. When there is room, they go on by themselves from the same point.
  - A job that seems stuck can be paused: run `THROTTLE_PATH jobs` before you decide that it hangs. Do not stop it, start it a second time, or change its priority or state.
  - Run long builds and tests with `run_in_background`, so a pause does not meet a time limit.
  - If a test fails and it was paused, run it once more before you look for a bug.
  - The app can also shut down an idle simulator that you started, and start it again later. Name the simulator (UDID or name) when you boot one, not a variable, so the app knows it is yours.
- Stay within `max_threads`, `max_simulators` and `max_builds` from `throttle_status`. They count for the whole Mac, not for each session.
- Shut down simulators you booted when you are done with them. Leave all others alone.
- If a hold lasts over 30 minutes, tell the user why, with the numbers.
- Never turn the dial on your own, also not after the user says yes to a question of yours: then they turn it. Only when the user tells you to set a mode or level, and the `throttle_set` tool is there, set it with that tool. Never set it any other way, and never set the limits or the timer. Never touch Safety actions. Those are the user's.
<!-- throttle:end -->
