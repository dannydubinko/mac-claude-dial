#!/usr/bin/python3
"""Proof that every Claude part on this Mac follows the same Mac Throttle rules. Usage: ./prove-claude.py   (about 20 s)

It asks `throttle go`, the installed gate, and the server as Claude Code and Claude Desktop start it, then compares the answers.
Part 1 uses the Mac as it is now. Parts 2 to 5 use made-up readings, modes and fans in a temporary folder, to show the holds and the pace without heating the Mac.
It starts no build and no simulator, and changes no setting. Exit 0 = all the same, 1 = something is not right.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

DIR = os.path.dirname(os.path.realpath(__file__))
HOME = os.path.expanduser("~")
GATE = HOME + "/.claude/hooks/throttle-gate.sh"
CONFIGS = {"Claude Code": HOME + "/.claude.json", "Claude Desktop": HOME + "/Library/Application Support/Claude/claude_desktop_config.json"}
failed = 0


def line(ok, text):
    global failed
    failed += not ok
    print(("  ✅ " if ok else "  ❌ ") + text)


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def config(path):
    try:
        return json.loads(read(path))
    except ValueError:
        return {}


def run(args, env=None, text=""):
    return subprocess.run(args, input=text, capture_output=True, text=True, env=env, timeout=40)


def ask_script(throttle, env=None):
    return tuple(run([throttle, "go", k], env).returncode == 0 for k in ("build", "simulator"))


def ask_gate(env=None):
    """Shows the gate two commands as text. They are never run. Exit 2 means hold."""
    said = []
    for command in ("xcodebuild build -scheme Proof", "xcrun simctl boot PROOF"):
        said.append(run([GATE], env, json.dumps({"tool_input": {"command": command}})).returncode != 2)
    return tuple(said)


def ask_server(args, env=None):
    message = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "throttle_can_start", "arguments": {"kind": "build"}}}
    try:
        a = json.loads(json.loads(run(args, env, json.dumps(message) + "\n").stdout)["result"]["content"][0]["text"])
        return a["can_build"], a["can_boot_simulator"]
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        return None


def server_pace(args, env=None):
    message = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "throttle_can_start", "arguments": {"kind": "build"}}}
    try:
        p = json.loads(json.loads(run(args, env, json.dumps(message) + "\n").stdout)["result"]["content"][0]["text"])["pace"]
        return p["pace"], p["more_builds"], p["more_simulators"]
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        return None


def words(answer):
    return "no answer" if answer is None else "build %s, new simulator %s" % tuple("yes" if a else "HOLD" for a in answer)


def connected():
    print("Is everything connected?")
    hooks = config(HOME + "/.claude/settings.json").get("hooks", {}).get("PreToolUse", [])
    line(any("throttle-gate.sh" in h.get("command", "") for e in hooks for h in e.get("hooks", [])), "Claude Code runs the gate before each command")
    line(read(GATE) == read(DIR + "/throttle-gate.sh").replace("THROTTLE_PATH", DIR + "/throttle"), "the installed gate is the newest one")
    line(run([DIR + "/connect-claude.sh", "--rules", "print"]).stdout.strip() in read(HOME + "/.claude/CLAUDE.md"), "the instruction block is in CLAUDE.md, and is the newest one")
    servers = {}
    for name, path in CONFIGS.items():
        s = config(path).get("mcpServers", {}).get("throttle")
        line(bool(s), name + " has the Mac Throttle server")
        if s:
            servers[name] = [s["command"]] + s.get("args", [])
    return servers


def old_servers():
    """Servers that started before the last change still have the old rules in memory."""
    changed, old = os.path.getmtime(DIR + "/throttle_mcp.py"), 0
    for row in run(["/bin/ps", "-axo", "lstart=,command="], dict(os.environ, LC_ALL="C")).stdout.splitlines():
        if row.endswith("/throttle_mcp.py") and "ython" in row:
            old += datetime.strptime(" ".join(row.split()[:5]), "%a %b %d %H:%M:%S %Y").timestamp() < changed
    if old:
        print("  ⚠️  %d open Claude windows or sessions still use an older server. Restart them." % old)


def now(servers):
    print("\n1. The Mac as it is now")
    env = dict(os.environ, THROTTLE_START_GAP="0", THROTTLE_CLAIM_S="0")   # the question must not count as the start of a job
    for attempt in range(2):   # the Mac can change between two questions, so a difference gets one more try
        said = {"throttle go": ask_script(DIR + "/throttle", env), "Gate (Claude Code)": ask_gate(env)}
        said.update({"Server in " + n: ask_server(a, env) for n, a in servers.items()})
        if len(set(said.values())) == 1:
            break
    for name, answer in said.items():
        line(answer == said["throttle go"], "%-25s %s" % (name, words(answer)))


SENSORS = '#!/bin/bash\necho "chip $CHIP $CHIP"\necho "thermal $THERMAL"\n'
PGREP = '#!/bin/bash\ncase "$*" in *launchd_sim*) n=$SIMS;; *xcodebuild*) n=$BUILDS;; *) n=0;; esac\nfor ((i=0; i<n; i++)); do echo 99$i; done\n'
MEMORY = '#!/bin/bash\necho "System-wide memory free percentage: $FREE%"\n'
SYSCTL = '#!/bin/bash\ncase "$2" in hw.ncpu) echo 10;; vm.loadavg) echo "{ $LOAD 1 1 }";; vm.swapusage) echo "used = $SWAP.00M";; esac\n'
LEVEL = "level=75\nenabled=1\nmax_chip_c=78\nmax_threads=4\nmax_simulators=3\nmax_builds=2\n"
COOL = {"CHIP": "50", "THERMAL": "nominal", "SIMS": "0", "BUILDS": "0", "FREE": "60", "LOAD": "2", "SWAP": "0", "THROTTLE_START_GAP": "0", "THROTTLE_CLAIM_S": "0"}
CASES = [("cool and quiet", {}, (True, True)), ("chip at its limit", {"CHIP": "78"}, (False, False)), ("macOS says serious", {"THERMAL": "serious"}, (False, False)),
         ("too many builds", {"BUILDS": "2"}, (False, False)), ("too many simulators", {"SIMS": "3"}, (True, False)),
         ("memory almost full", {"FREE": "5"}, (False, False)), ("high load and swap", {"LOAD": "20", "SWAP": "8000"}, (False, False))]


# What the app writes about the fans, its age in seconds, level, reading, right answers for a build and a simulator, and right numbers (pace, more builds)
ROOM, HOLD = {"fan_headroom": 0.9, "fan_state": "room", "fan_bonus": 1}, {"fan_headroom": 0.05, "fan_state": "hold", "fan_bonus": 0}
FANS = [("Forge, 9 builds run", ROOM, 5, 100, {"BUILDS": "9"}, (True, True), ("full", 99)), ("Build, room, 3 builds run", ROOM, 5, 75, {"BUILDS": "3"}, (False, False), ("steady", 0)),
        ("Build, room, 2 builds run", ROOM, 5, 75, {"BUILDS": "2"}, (True, True), ("steady", 1)), ("Build, old fan data", ROOM, 90, 75, {"BUILDS": "2"}, (False, False), ("steady", 0)),
        ("Design, fans change nothing", ROOM, 5, 55, {"BUILDS": "1"}, (False, False), ("steady", 0)), ("Forge, room, chip at limit", ROOM, 5, 100, {"CHIP": "90"}, (False, False), ("full", 0)),
        ("Build, room, chip 4 C under", ROOM, 5, 75, {"CHIP": "74", "BUILDS": "2"}, (False, False), ("steady", 0)), ("Forge, room, macOS serious", ROOM, 5, 100, {"THERMAL": "serious"}, (False, False), ("full", 0)),
        ("Forge, fans say hold", HOLD, 5, 100, {"CHIP": "80"}, (False, False), ("full", 0)), ("Design, fans say hold", HOLD, 5, 55, {}, (True, True), ("steady", 1)),
        ("Forge, hold but old", HOLD, 90, 100, {"CHIP": "80"}, (True, True), ("full", 99)), ("Build, broken fan data", {"fan_state": "room", "fan_bonus": 9, "fan_headroom": "x"}, 5, 75, {"BUILDS": "2"}, (False, False), ("steady", 0)),
        ("Build, room, 3 simulators", ROOM, 5, 75, {"SIMS": "3"}, (True, False), ("steady", 3))]
LIMITS = {55: (68, 3, 2, 1), 75: (78, 4, 3, 2), 100: (90, 99, 99, 99)}


# level, its limits (chip threads simulators builds), reading, right answer (pace, more builds, more simulators)
PACES = [("Sleep, quiet", 5, (43, 1, 1, 1), {"CHIP": "40"}, ("one", 1, 1)),
         ("Lap, quiet", 35, (58, 2, 1, 1), {}, ("one", 1, 1)), ("Lap, own limit of 3 builds", 35, (58, 2, 3, 3), {}, ("one", 1, 1)),
         ("Lap, one build runs", 35, (58, 2, 3, 3), {"BUILDS": "1"}, ("one", 0, 0)), ("Design, quiet", 55, (68, 3, 2, 1), {}, ("steady", 1, 2)),
         ("Build, one build runs", 75, (78, 4, 3, 2), {"BUILDS": "1"}, ("steady", 1, 3)), ("Forge, quiet", 100, (90, 99, 99, 99), {}, ("full", 99, 99)),
         ("Forge, 9 builds, 9 sims", 100, (90, 99, 99, 99), {"BUILDS": "9", "SIMS": "9"}, ("full", 99, 99)),
         ("Forge, memory almost full", 100, (90, 99, 99, 99), {"FREE": "5"}, ("full", 0, 0)), ("Forge, own limit of 3 builds", 100, (90, 5, 4, 3), {"BUILDS": "2"}, ("full", 1, 4)),
         ("Forge, but too hot", 100, (90, 99, 99, 99), {"CHIP": "90"}, ("full", 0, 0))]

# level, seconds since the last start, its kind, builds that run, may the next one start
STARTS = [("Forge, a build 30 s ago, it runs", 100, 30, "build", "1", False), ("Forge, a build 30 s ago, it ended", 100, 30, "build", "0", True),
          ("Forge, a build 3 s ago", 100, 3, "build", "0", False), ("Forge, a simulator 30 s ago", 100, 30, "simulator", "0", False),
          ("Forge, a build 61 s ago, it runs", 100, 61, "build", "1", True), ("Build, a build 3 s ago", 75, 3, "build", "1", True)]


def made_up():
    print("\n2. Made-up readings: do the script, the gate and the server all do what they must?")
    with tempfile.TemporaryDirectory() as t:
        for name in ("throttle", "heat-check", "throttle_mcp.py"):
            shutil.copy(os.path.join(DIR, name), t)
        for name, text in {"sensors": SENSORS, "pgrep": PGREP, "memory_pressure": MEMORY, "sysctl": SYSCTL, ".mac-throttle-level": LEVEL}.items():
            with open(os.path.join(t, name), "w", encoding="utf-8") as f:
                f.write(text)
            os.chmod(os.path.join(t, name), 0o700)
        for name, reading, right in CASES:
            env = {**COOL, "HOME": t, "PATH": t + ":/usr/bin:/bin:/usr/sbin:/sbin", "THROTTLE_BIN": t + "/throttle", **reading}
            said = ask_script(t + "/throttle", env), ask_gate(env), ask_server(["/usr/bin/python3", t + "/throttle_mcp.py"], env)
            line(set(said) == {right}, "%-21s %s" % (name, words(right) if set(said) == {right} else "must be: %s. Script: %s. Gate: %s. Server: %s" % tuple(map(words, (right,) + said))))
        print("\n3. Made-up modes: does the server give the pace of the mode?")
        for name, level, limits, reading, right in PACES:
            with open(os.path.join(t, ".mac-throttle-level"), "w", encoding="utf-8") as f:
                f.write("level=%d\nenabled=1\nmax_chip_c=%d\nmax_threads=%d\nmax_simulators=%d\nmax_builds=%d\n" % ((level,) + limits))
            env = {**COOL, "HOME": t, "PATH": t + ":/usr/bin:/bin:/usr/sbin:/sbin", **reading}
            said = server_pace(["/usr/bin/python3", t + "/throttle_mcp.py"], env)
            line(said == right, "%-27s %s" % (name, "%s, %d more builds, %d more simulators" % right if said == right else "must be %s, is %s" % (right, said)))
        print("\n4. Made-up fans: more room, hold, or no change?")
        support = t + "/Library/Application Support/MacThrottleDial"
        os.makedirs(support, exist_ok=True)
        for name, fan, age, level, reading, right, count in FANS:
            with open(os.path.join(t, ".mac-throttle-level"), "w", encoding="utf-8") as f:
                f.write("level=%d\nenabled=1\nmax_chip_c=%d\nmax_threads=%d\nmax_simulators=%d\nmax_builds=%d\n" % ((level,) + LIMITS[level]))
            with open(support + "/thermal.json", "w", encoding="utf-8") as f:
                at = datetime.fromtimestamp(time.time() - age, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
                json.dump({"schema": 1, "timestamp": at, "enabled": True, "level": level, "fan_count": 2, "fan_rpm": [2300, 2500], "fan_max_rpm": [7826, 7826], **fan}, f)
            env = {**COOL, "HOME": t, "PATH": t + ":/usr/bin:/bin:/usr/sbin:/sbin", "THROTTLE_BIN": t + "/throttle", **reading}
            server = ["/usr/bin/python3", t + "/throttle_mcp.py"]
            said, n = (ask_script(t + "/throttle", env), ask_gate(env), ask_server(server, env)), (server_pace(server, env) or (None, None))[:2]
            ok = set(said) == {right} and n == count
            line(ok, "%-28s %s" % (name, "%s, %d more builds" % (words(right), count[1]) if ok else "must be: %s %s. Script: %s. Gate: %s. Server: %s %s" % ((words(right), count) + tuple(map(words, said)) + (n,))))

        print("\n5. Forge has no fixed number: does a second start wait about a minute?")
        os.remove(support + "/thermal.json")
        begin, note = [[GATE], json.dumps({"tool_input": {"command": "xcodebuild build -scheme Proof"}})], support + "/last-start"
        for name, level, ago, kind, builds, right in STARTS:
            with open(os.path.join(t, ".mac-throttle-level"), "w", encoding="utf-8") as f:
                f.write("level=%d\nenabled=1\nmax_chip_c=%d\nmax_threads=%d\nmax_simulators=%d\nmax_builds=%d\n" % ((level,) + LIMITS[level]))
            with open(note, "w", encoding="utf-8") as f:
                f.write("%d %s\n" % (time.time() - ago, kind))
            env = {**COOL, "HOME": t, "PATH": t + ":/usr/bin:/bin:/usr/sbin:/sbin", "THROTTLE_BIN": t + "/throttle", "BUILDS": builds, "THROTTLE_START_GAP": "60"}
            said = ask_script(t + "/throttle", env)[0], run(begin[0], env, begin[1]).returncode != 2
            line(said == (right, right), "%-36s %s" % (name, "yes" if right else "HOLD") if said == (right, right) else "%s must be %s. Script and gate: %s" % (name, right, said))
        os.remove(note)
        env.update(BUILDS="0", THROTTLE_CLAIM_S="10")
        for level, right in ((100, 1), (75, 2), (55, 1)):
            with open(os.path.join(t, ".mac-throttle-level"), "w", encoding="utf-8") as f:
                f.write("level=%d\nenabled=1\nmax_chip_c=%d\nmax_threads=%d\nmax_simulators=%d\nmax_builds=%d\n" % ((level,) + LIMITS[level]))
            if os.path.exists(support + "/claims"):
                os.remove(support + "/claims")
            with ThreadPoolExecutor(5) as pool:
                yes = sum(r.returncode == 0 for r in pool.map(lambda _: run(begin[0], env, begin[1]), range(5)))
            line(yes == right, "%s, 5 builds ask at the same moment: %d may start" % ({100: "Forge", 75: "Build", 55: "Design"}[level], yes))


if __name__ == "__main__":
    found = connected()
    old_servers()
    now(found)
    made_up()
    print("\n" + ("All the same." if not failed else "%d checks are not right." % failed))
    sys.exit(bool(failed))
