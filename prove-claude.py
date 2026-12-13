#!/usr/bin/python3
"""Proof that every Claude part on this Mac follows the same Warmth rules. Usage: ./prove-claude.py   (about 10 s)

It asks `warmth go`, the installed gate, and the server as Claude Code and Claude Desktop start it, then compares the answers.
Part 1 uses the Mac as it is now. Part 2 uses made-up readings in a temporary folder, to show the holds without heating the Mac.
It starts no build and no simulator, and changes no setting. Exit 0 = all the same, 1 = something is not right.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime

DIR = os.path.dirname(os.path.realpath(__file__))
HOME = os.path.expanduser("~")
GATE = HOME + "/.claude/hooks/warmth-gate.sh"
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


def ask_script(warmth, env=None):
    return tuple(run([warmth, "go", k], env).returncode == 0 for k in ("build", "simulator"))


def ask_gate(env=None):
    """Shows the gate two commands as text. They are never run. Exit 2 means hold."""
    said = []
    for command in ("xcodebuild build -scheme Proof", "xcrun simctl boot PROOF"):
        said.append(run([GATE], env, json.dumps({"tool_input": {"command": command}})).returncode != 2)
    return tuple(said)


def ask_server(args, env=None):
    message = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "warmth_can_start", "arguments": {"kind": "build"}}}
    try:
        a = json.loads(json.loads(run(args, env, json.dumps(message) + "\n").stdout)["result"]["content"][0]["text"])
        return a["can_build"], a["can_boot_simulator"]
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        return None


def words(answer):
    return "no answer" if answer is None else "build %s, new simulator %s" % tuple("yes" if a else "HOLD" for a in answer)


def connected():
    print("Is everything connected?")
    hooks = config(HOME + "/.claude/settings.json").get("hooks", {}).get("PreToolUse", [])
    line(any("warmth-gate.sh" in h.get("command", "") for e in hooks for h in e.get("hooks", [])), "Claude Code runs the gate before each command")
    line(read(GATE) == read(DIR + "/warmth-gate.sh").replace("WARMTH_PATH", DIR + "/warmth"), "the installed gate is the newest one")
    line(read(DIR + "/claude-rules.md").strip() in read(HOME + "/.claude/CLAUDE.md"), "the instruction block is in CLAUDE.md, and is the newest one")
    servers = {}
    for name, path in CONFIGS.items():
        s = config(path).get("mcpServers", {}).get("warmth")
        line(bool(s), name + " has the Warmth server")
        if s:
            servers[name] = [s["command"]] + s.get("args", [])
    return servers


def old_servers():
    """Servers that started before the last change still have the old rules in memory."""
    changed, old = os.path.getmtime(DIR + "/warmth_mcp.py"), 0
    for row in run(["/bin/ps", "-axo", "lstart=,command="], dict(os.environ, LC_ALL="C")).stdout.splitlines():
        if row.endswith("/warmth_mcp.py") and "ython" in row:
            old += datetime.strptime(" ".join(row.split()[:5]), "%a %b %d %H:%M:%S %Y").timestamp() < changed
    if old:
        print("  ⚠️  %d open Claude windows or sessions still use an older server. Restart them." % old)


def now(servers):
    print("\n1. The Mac as it is now")
    for attempt in range(2):   # the Mac can change between two questions, so a difference gets one more try
        said = {"warmth go": ask_script(DIR + "/warmth"), "Gate (Claude Code)": ask_gate()}
        said.update({"Server in " + n: ask_server(a) for n, a in servers.items()})
        if len(set(said.values())) == 1:
            break
    for name, answer in said.items():
        line(answer == said["warmth go"], "%-25s %s" % (name, words(answer)))


SENSORS = '#!/bin/bash\necho "chip $CHIP $CHIP"\necho "thermal $THERMAL"\n'
PGREP = '#!/bin/bash\ncase "$*" in *launchd_sim*) n=$SIMS;; *xcodebuild*) n=$BUILDS;; *) n=0;; esac\nfor ((i=0; i<n; i++)); do echo 99$i; done\n'
MEMORY = '#!/bin/bash\necho "System-wide memory free percentage: $FREE%"\n'
SYSCTL = '#!/bin/bash\ncase "$2" in hw.ncpu) echo 10;; vm.loadavg) echo "{ $LOAD 1 1 }";; vm.swapusage) echo "used = $SWAP.00M";; esac\n'
LEVEL = "level=75\nenabled=1\nmax_chip_c=78\nmax_threads=4\nmax_simulators=3\nmax_builds=2\n"
COOL = {"CHIP": "50", "THERMAL": "nominal", "SIMS": "0", "BUILDS": "0", "FREE": "60", "LOAD": "2", "SWAP": "0"}
CASES = [("cool and quiet", {}, (True, True)), ("chip at its limit", {"CHIP": "78"}, (False, False)), ("macOS says serious", {"THERMAL": "serious"}, (False, False)),
         ("too many builds", {"BUILDS": "2"}, (False, False)), ("too many simulators", {"SIMS": "3"}, (True, False)),
         ("memory almost full", {"FREE": "5"}, (False, False)), ("high load and swap", {"LOAD": "20", "SWAP": "8000"}, (False, False))]


def made_up():
    print("\n2. Made-up readings: do the script, the gate and the server all do what they must?")
    with tempfile.TemporaryDirectory() as t:
        for name in ("warmth", "heat-check", "warmth_mcp.py"):
            shutil.copy(os.path.join(DIR, name), t)
        for name, text in {"sensors": SENSORS, "pgrep": PGREP, "memory_pressure": MEMORY, "sysctl": SYSCTL, ".nook-warmth-level": LEVEL}.items():
            with open(os.path.join(t, name), "w", encoding="utf-8") as f:
                f.write(text)
            os.chmod(os.path.join(t, name), 0o700)
        for name, reading, right in CASES:
            env = {**COOL, "HOME": t, "PATH": t + ":/usr/bin:/bin:/usr/sbin:/sbin", "WARMTH_BIN": t + "/warmth", **reading}
            said = ask_script(t + "/warmth", env), ask_gate(env), ask_server(["/usr/bin/python3", t + "/warmth_mcp.py"], env)
            line(set(said) == {right}, "%-21s %s" % (name, words(right) if set(said) == {right} else "must be: %s. Script: %s. Gate: %s. Server: %s" % tuple(map(words, (right,) + said))))


if __name__ == "__main__":
    found = connected()
    old_servers()
    now(found)
    made_up()
    print("\n" + ("All the same." if not failed else "%d checks are not right." % failed))
    sys.exit(bool(failed))
