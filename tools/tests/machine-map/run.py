#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/machine-map.py, the run-time map of the desktop for an agent.

  python3 -I tools/tests/machine-map/run.py

The script is copied into a fake home (~/.config/quickshell/ii/scripts/caelestia4, where an install puts it) and run
with a PATH that holds only stub commands (hyprctl, qs, systemctl, pacman, git, uwsm, qtpaths6), so nothing of the
real desktop is asked. Checked:
1. Markdown and --json both print, exit 0, with the same section list in the same order; the JSON parses.
2. The values the stubs gave are there: versions, session, units, IPC target names (not their functions), the
   subsystem rows with exists/missing, the changed-settings count from a stub settings.py.
3. Screens: name, size, scale, refresh, focused only; the description, make, model and serial never appear.
4. The home folder reads "~" and the account name is gone, also where a command's output held them; an account
   called like a config folder or a package changes no path and loses no package.
5. A missing command, a failing one, garbage instead of JSON, one that hangs and one that prints without end or more
   than 1 MB each give "unavailable", exit 0, no traceback; nothing is written to the home folder.
6. --help names every section, wrong usage exits 2, and tools/lint-monitors.sh's patterns find nothing in the script
   or in this test (the screen values below are put together from pieces at run time).
7. Hostile input: JSON nested too deep (a command's and shell.json's), NaN and Infinity as screen numbers, a byte
   that is not UTF-8 in the environment, a FIFO where a config file belongs, stdout closed, backticks in a path,
   XDG_* values that are not absolute paths.
8. The wallpaper folder: the setting, else Wallpapers under the Pictures folder of user-dirs.dirs, else ~/Pictures;
   a value that is not absolute reads "unknown". No sudoers path; unit files that are not loaded are listed.
"""
import json
import os
import re
import resource
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
SCRIPT = REPO / "dots/.config/quickshell/ii/scripts/caelestia4/machine-map.py"
SECTIONS = ["versions", "session", "monitors", "subsystems", "units", "ipc", "settings", "do_not"]
SUBSYSTEMS = 15
USER = "zedfakeaccount"

fails = []


def check(cond, what):
    if cond:
        print(f"ok: {what}")
    else:
        fails.append(what)
        print(f"FAIL: {what}")


# Pieces of the screen values: built here, so no connector name or mode is written in the repo
SCREEN_A = "e" + "DP" + "-" + "1"
SCREEN_B = "HD" + "MI" + "-" + "A" + "-" + "2"
W, H, RATE, SCALE = 2000, 1200, 59.951, 1.25
SERIAL = "SERIALZ9Q7"
MAKER = "Makerzz Corp"
MODEL = "Modelqq 27"

# One stub for every command: it answers by its own name. STUB_FAIL / STUB_GARBAGE / STUB_HANG hold command names.
STUB = r'''#!{python} -I
import json, os, sys, time
name = os.path.basename(sys.argv[0])
args = sys.argv[1:]
home = os.environ["HOME"]
user = os.environ["USER"]
def listed(var):
    return name in os.environ.get(var, "").split()
if listed("STUB_HANG"):
    time.sleep(20)
if listed("STUB_FLOOD"):
    block = b"a" * 65535 + b"\n"
    while True:
        os.write(1, block)
if listed("STUB_BIG"):
    # A good first line, then more than a command may print
    sys.stdout.write("Bigthing 1.0\n" + ("a" * 99 + "\n") * 20000)
    sys.exit(0)
if listed("STUB_FAIL"):
    sys.stderr.write(name + ": failed\n")
    sys.exit(3)
if listed("STUB_GARBAGE"):
    print("{{not json")
    sys.exit(0)
if name == "hyprctl":
    if args == ["-j", "version"]:
        print(json.dumps({{"tag": "v9.8.7", "version": "9.8.7", "commit": "abcdef0123456789", "branch": "stubbranch"}}))
    elif args == ["-j", "monitors"]:
        print(os.environ["STUB_MONITORS"])
    else:
        sys.exit(1)
elif name == "qs":
    if args == ["--version"]:
        print("Quickshell 7.7.7 (stub build in " + home + "/build by " + user + ")")
    elif args == ["-c", "ii", "ipc", "show"]:
        print("target alphaTarget\n  function open(): void\n  function hiddenFunction(): void\ntarget betaTarget\n"
              "  function get(): string")
    else:
        sys.exit(1)
elif name == "systemctl":
    if args[:2] == ["--user", "is-active"]:
        print("active")
    elif args[:2] == ["--user", "list-units"]:
        print("caelestia4-shell.service   loaded active   running The shell of " + user)
        print("caelestia4-extra.timer     loaded inactive dead    Something in " + home)
        print("caelestia4-inst@one.service loaded active  running An instance")
        print("other.service              loaded active   running Not ours")
    elif args[:2] == ["--user", "list-unit-files"]:
        if "STUB_NO_UNIT_FILES" in os.environ:
            sys.exit(1)
        print("caelestia4-shell.service enabled  enabled")
        print("caelestia4-asleep.service disabled enabled")
        print("caelestia4-inst@.service static   -")
        print("other.service            enabled  enabled")
    else:
        sys.exit(1)
elif name == "pacman":
    if args[:1] == ["-Q"]:
        print("hyprland 9.8.7-1\nqt6-base 6.6.6-2")
        sys.exit(1)
elif name == "git":
    if "describe" in args:
        print("v5.4.3-2-gstub")
    else:
        sys.exit(1)
elif name == "uwsm":
    sys.exit(0 if args == ["check", "is-active"] else 1)
elif name == "qtpaths6":
    print("6.6.6")
'''

SETTINGS_STUB = '''#!/usr/bin/env python3
import json, sys
if sys.argv[1:] == ["list", "--changed", "--json"]:
    print(json.dumps([{"id": "c:a.b"}, {"id": "e4:c.d"}, {"id": "e4:e.f"}]))
else:
    sys.exit(2)
'''

COMMANDS = ["hyprctl", "qs", "systemctl", "pacman", "git", "uwsm", "qtpaths6"]


def tree_state(root):
    # Files by name, time and size; folders by name only (the test itself moves a file away and back)
    return sorted((str(p.relative_to(root)),) + ((p.stat().st_mtime_ns, p.stat().st_size) if p.is_file() else ())
                  for p in root.rglob("*"))


def main():
    tmp = Path(tempfile.mkdtemp(prefix="machine-map-test-"))
    try:
        home = tmp / "home" / USER
        bindir = tmp / "bin"
        bindir.mkdir(parents=True)
        for name in COMMANDS:
            path = bindir / name
            path.write_text(STUB.format(python=sys.executable))
            path.chmod(0o755)

        cfg = home / ".config"
        inst = cfg / "quickshell/ii/scripts/caelestia4"
        inst.mkdir(parents=True)
        script = inst / "machine-map.py"
        shutil.copy(SCRIPT, script)
        (inst / "settings.py").write_text(SETTINGS_STUB)
        (inst / "system-update.sh").write_text("#!/bin/sh\n")
        # A clone to describe, and some of the files the table lists (the rest must read "missing")
        clone = home / "clone"
        (clone / ".git").mkdir(parents=True)
        (cfg / "caelestia4").mkdir()
        (cfg / "caelestia4/repo").write_text(f"{clone}\n")
        (cfg / "caelestia").mkdir()
        (cfg / "caelestia/shell.json").write_text(json.dumps({"paths": {"wallpaperDir": "~/Walls"}}))
        (home / "Walls").mkdir()
        (cfg / "hypr/custom").mkdir(parents=True)
        (cfg / "hypr/hyprland.lua").write_text("-- stub\n")
        (cfg / "xdg-terminals.list").write_text("# comment\nstubterm.desktop\n")

        monitors = [
            {"name": SCREEN_A, "description": f"{MAKER} {MODEL} {SERIAL}", "make": MAKER, "model": MODEL,
             "serial": SERIAL, "width": W, "height": H, "refreshRate": RATE, "scale": SCALE, "focused": True},
            {"name": SCREEN_B, "description": f"{MAKER} other {SERIAL}", "make": MAKER, "model": MODEL,
             "serial": SERIAL, "width": W, "height": H, "refreshRate": 60.0, "scale": 1.0, "focused": False},
        ]
        base_env = {
            "PATH": str(bindir), "HOME": str(home), "USER": USER, "LOGNAME": USER,
            "XDG_CONFIG_HOME": str(cfg), "XDG_STATE_HOME": str(home / ".local/state"),
            "XDG_SESSION_TYPE": "wayland", "XDG_CURRENT_DESKTOP": "Hyprland", "HYPRLAND_INSTANCE_SIGNATURE": "stub",
            "STUB_MONITORS": json.dumps(monitors), "LC_ALL": "C",
        }

        def run(*args, **extra):
            env = {k: v for k, v in dict(base_env, **extra).items() if v is not None}
            try:
                return subprocess.run([sys.executable, "-I", str(script), *args], env=env, stdin=subprocess.DEVNULL,
                                      capture_output=True, text=True, timeout=30)
            except subprocess.TimeoutExpired:
                return subprocess.CompletedProcess(args, 124, "", "the test gave up after 30 s")

        def loaded(res):
            try:
                return json.loads(res.stdout) if res.returncode == 0 else {}
            except ValueError:
                return {}

        def paths_of(d, name):
            return [r["paths"] for r in d.get("subsystems", []) if r["name"] == name][0] if d else []

        def clean(res, what):
            check(res.returncode == 0, f"{what}: exit 0 (got {res.returncode})")
            check("Traceback" not in res.stderr and "Traceback" not in res.stdout, f"{what}: no traceback")
            check(res.stderr == "", f"{what}: nothing on stderr")
            check(str(home) not in res.stdout and str(tmp) not in res.stdout, f"{what}: no home path in the output")
            check(USER not in res.stdout, f"{what}: no account name in the output")
            for word in (SERIAL, MAKER, MODEL, "Makerzz", "Modelqq", "description", "serial"):
                check(word not in res.stdout, f"{what}: no screen {word!r} in the output")

        before = tree_state(home)

        # 1-4: Markdown
        md = run()
        clean(md, "markdown")
        heads = re.findall(r"^## (.+)$", md.stdout, re.M)
        check(len(heads) == len(SECTIONS), f"markdown: {len(SECTIONS)} sections (got {heads})")
        for want in ("v5.4.3-2-gstub", "Quickshell 7.7.7 (stub build in ~/build by <user>)",
                     "v9.8.7 (abcdef012, stubbranch)", "Qt: 6.6.6", "hyprland 9.8.7-1", "uwsm session: active",
                     "Compositor: Hyprland", "caelestia4-shell.service, active",
                     "caelestia4-shell.service: active (running, file enabled)",
                     "caelestia4-extra.timer: inactive (dead)", "caelestia4-asleep.service: not loaded (file disabled)",
                     "`tools/update-sudo-rule.sh status` in the clone", "keyring-switch.sh set/prepare/finish",
                     "passwordless-sudo-setup.sh enable/disable", "Do not turn on passwordless sudo",
                     "alphaTarget, betaTarget",
                     "`~/.config/quickshell/ii/scripts/caelestia4/settings.py` (exists)",
                     "changed from their default: 3", "`~/.config/hypr/hyprland.lua` (exists)",
                     "`~/.config/hypr/monitors.lua` (missing)", "`~/Walls` (exists)", "stubterm.desktop",
                     f"| {SCREEN_A} | {W} x {H} | {SCALE} | 59.95 | yes |", f"| {SCREEN_B} | {W} x {H} | 1 | 60 | no |",
                     "Count: 2"):
            check(want in md.stdout, f"markdown: has {want!r}")
        for bad in ("hiddenFunction", "other.service", "Not ours", "sudoers.d", "caelestia4-inst@.service",
                    "or tools/keyring-switch.sh:"):
            check(bad not in md.stdout, f"markdown: no {bad!r}")
        rows = [ln for ln in md.stdout.splitlines() if ln.startswith("| ")
                and ("(exists)" in ln or "(missing)" in ln or "(no file)" in ln)]
        check(len(rows) == SUBSYSTEMS, f"markdown: {SUBSYSTEMS} subsystem rows (got {len(rows)})")

        # 1-4: JSON
        js = run("--json")
        clean(js, "json")
        try:
            data = json.loads(js.stdout)
        except ValueError as e:
            data = {}
            check(False, f"json: parses ({e})")
        check(list(data) == SECTIONS, f"json: sections {SECTIONS} in order (got {list(data)})")
        if list(data) == SECTIONS:
            v = data["versions"]
            check(list(v) == ["caelestia4", "quickshell", "hyprland", "qt", "kernel", "distro", "packages"],
                  "json: version keys")
            check(v["caelestia4"] == "v5.4.3-2-gstub" and v["qt"] == "6.6.6", "json: clone and Qt versions")
            check(v["packages"] == {"hyprland": "9.8.7-1", "qt6-base": "6.6.6-2"}, "json: packages pacman knew")
            check(data["session"] == {"uwsm": "active", "compositor": "Hyprland", "session_type": "wayland",
                                      "shell_unit": "caelestia4-shell.service", "shell_unit_state": "active"},
                  "json: session")
            mon = data["monitors"]
            check(mon["status"] == "ok" and mon["count"] == 2, "json: two screens")
            check(all(sorted(s) == ["focused", "height", "name", "refresh", "scale", "width"] for s in mon["screens"]),
                  "json: a screen has name, size, scale, refresh, focused and nothing else")
            check(mon["screens"][0] == {"name": SCREEN_A, "width": W, "height": H, "scale": SCALE, "refresh": 59.95,
                                        "focused": True}, "json: first screen's values")
            subs = data["subsystems"]
            check(len(subs) == SUBSYSTEMS, f"json: {SUBSYSTEMS} subsystems")
            check(all(sorted(r) == ["apply", "inspect", "name", "owner", "paths"] for r in subs),
                  "json: subsystem fields")
            check(all(r["owner"] and r["apply"] and r["inspect"] for r in subs), "json: no empty subsystem field")
            check(all(p["state"] in ("exists", "missing") for r in subs for p in r["paths"]),
                  "json: every path is exists or missing")
            keyring = [r for r in subs if r["name"] == "keyring"][0]
            check("keyring-switch.sh status" in keyring["inspect"]
                  and not any("keyring-switch.sh:" in x or "keyring-switch.sh or" in x for x in data["do_not"])
                  and any("keyring-switch.sh set/prepare/finish" in x for x in data["do_not"]),
                  "json: the do-not list forbids keyring-switch.sh set/prepare/finish, not the status the row names")
            check(any("passwordless-sudo-setup.sh enable/disable" in x for x in data["do_not"])
                  and any("Do not turn on passwordless sudo" in x and "/passwordless-sudo)" in x for x in data["do_not"]),
                  "json: the do-not list forbids passwordless sudo's setup tool, turning it on and its helper")
            check(any("fans-full-setup.sh enable/try/disable" in x for x in data["do_not"])
                  and any("gpu-turn free" in x and "/run/caelestia4-fans.sock" in x for x in data["do_not"]),
                  "json: the do-not list forbids the fans' setup tool and socket, and taking the graphics card's turn")
            states = {p["path"]: p["state"] for r in subs for p in r["paths"]}
            check(states.get("~/.config/caelestia/shell.json") == "exists"
                  and states.get("~/.config/illogical-impulse/config.json") == "missing"
                  and states.get("~/.config/quickshell/ii/scripts/caelestia4/system-update.sh") == "exists",
                  "json: path states follow the fake home")
            check(all(p.startswith(("~", "/etc/")) for p in states), "json: paths are under ~ or /etc")
            check(data["units"] == {"status": "ok", "list": [
                {"unit": "caelestia4-shell.service", "active": "active", "sub": "running", "file": "enabled"},
                {"unit": "caelestia4-extra.timer", "active": "inactive", "sub": "dead", "file": None},
                {"unit": "caelestia4-inst@one.service", "active": "active", "sub": "running", "file": None},
                {"unit": "caelestia4-asleep.service", "active": "not loaded", "sub": "", "file": "disabled"}]},
                  "json: units, loaded ones and unit files that are not loaded")
            check(data["ipc"] == {"status": "ok", "targets": ["alphaTarget", "betaTarget"]}, "json: IPC names only")
            check(data["settings"] == {"command": "~/.config/quickshell/ii/scripts/caelestia4/settings.py",
                                       "state": "exists", "changed": 3}, "json: settings")
            check(isinstance(data["do_not"], list) and 5 <= len(data["do_not"]) <= 12
                  and all(isinstance(x, str) for x in data["do_not"]), "json: a short do-not list")
        check(run("--json").stdout == js.stdout, "json: the same twice")

        # 5: a missing command
        (bindir / "hyprctl").rename(tmp / "hyprctl.away")
        for fmt in ((), ("--json",)):
            res = run(*fmt)
            clean(res, f"no hyprctl {fmt}")
            if fmt:
                d = json.loads(res.stdout)
                check(list(d) == SECTIONS, "no hyprctl: same sections")
                check(d["monitors"] == {"status": "unavailable", "count": 0, "screens": []}
                      and d["versions"]["hyprland"] == "unavailable", "no hyprctl: screens and version unavailable")
                check(d["ipc"]["status"] == "ok" and d["units"]["status"] == "ok", "no hyprctl: the rest is there")
            else:
                check(re.findall(r"^## (.+)$", res.stdout, re.M) == heads, "no hyprctl: same Markdown sections")
                check("Hyprland: unavailable" in res.stdout, "no hyprctl: Markdown says unavailable")
        (tmp / "hyprctl.away").rename(bindir / "hyprctl")

        # 5: no command at all, and no settings.py
        empty = tmp / "empty"
        empty.mkdir()
        (inst / "settings.py").rename(tmp / "settings.away")
        res = run("--json", PATH=str(empty))
        clean(res, "no commands")
        d = json.loads(res.stdout) if res.returncode == 0 else {}
        check(list(d) == SECTIONS, "no commands: same sections")
        if list(d) == SECTIONS:
            v = d["versions"]
            check([v[k] for k in ("caelestia4", "quickshell", "hyprland", "packages")] == ["unavailable"] * 4,
                  "no commands: versions unavailable")
            check(d["session"]["uwsm"] == "unavailable" and d["session"]["shell_unit_state"] == "unavailable",
                  "no commands: session unavailable")
            check(d["units"] == {"status": "unavailable", "list": []} and d["ipc"]["status"] == "unavailable",
                  "no commands: units and IPC unavailable")
            check(d["settings"]["state"] == "missing" and d["settings"]["changed"] == "unavailable",
                  "no commands: settings.py missing")
            check(len(d["subsystems"]) == SUBSYSTEMS, "no commands: the subsystem table is still there")
        clean(run(PATH=str(empty)), "no commands, markdown")
        (tmp / "settings.away").rename(inst / "settings.py")

        # 5: failing commands, garbage output
        res = run("--json", STUB_FAIL=" ".join(COMMANDS))
        clean(res, "failing commands")
        d = json.loads(res.stdout) if res.returncode == 0 else {}
        check(d.get("monitors", {}).get("status") == "unavailable" and d.get("units", {}).get("status") == "unavailable"
              and d.get("session", {}).get("uwsm") == "not active", "failing commands: unavailable, uwsm not active")
        res = run("--json", STUB_GARBAGE="hyprctl qs systemctl pacman")
        clean(res, "garbage output")
        d = json.loads(res.stdout) if res.returncode == 0 else {}
        check(d.get("monitors", {}).get("status") == "unavailable" and d.get("ipc", {}).get("status") == "unavailable"
              and d.get("units", {}).get("list") == [] and d.get("versions", {}).get("packages") == {},
              "garbage output: nothing made up")
        res = run("--json", STUB_MONITORS=json.dumps([7, {"name": None, "width": "wide", "focused": "yes"}]))
        clean(res, "odd monitor list")
        d = json.loads(res.stdout) if res.returncode == 0 else {}
        check(d.get("monitors", {}).get("screens") == [{"name": "?", "width": None, "height": None, "scale": None,
                                                        "refresh": None, "focused": False}],
              "odd monitor list: wrong types become null")

        # 5: a command that hangs is given up on (the wait is shortened here; it is 2 seconds for real)
        start = time.monotonic()
        res = run("--json", STUB_HANG="hyprctl qs", C4_MAP_TIMEOUT="0.3")
        took = time.monotonic() - start
        clean(res, "hanging commands")
        d = json.loads(res.stdout) if res.returncode == 0 else {}
        check(d.get("monitors", {}).get("status") == "unavailable" and d.get("ipc", {}).get("status") == "unavailable"
              and d.get("units", {}).get("status") == "ok", "hanging commands: unavailable, the rest is there")
        check(took < 10, f"hanging commands: given up on quickly ({took:.1f} s)")
        check("C4_MAP_TIMEOUT\", \"2\"" in SCRIPT.read_text() and "min(2.0" in SCRIPT.read_text(),
              "the wait is 2 seconds unless shortened")

        check(tree_state(home) == before, "nothing written in the home folder")

        # 5: list-unit-files not answering leaves the loaded units
        d = loaded(run("--json", STUB_NO_UNIT_FILES="1"))
        check([u["unit"] for u in d.get("units", {}).get("list", [])]
              == ["caelestia4-shell.service", "caelestia4-extra.timer", "caelestia4-inst@one.service"]
              and d["units"]["status"] == "ok", "no list-unit-files: the loaded units are still listed")

        # 5: a command that prints without end, and one that prints too much and ends well
        start = time.monotonic()
        res = run("--json", STUB_FLOOD="qs")
        took = time.monotonic() - start
        clean(res, "flooding command")
        d = loaded(res)
        check(d.get("versions", {}).get("quickshell") == "unavailable"
              and d.get("ipc", {}).get("status") == "unavailable" and d.get("units", {}).get("status") == "ok",
              "flooding command: unavailable, the rest is there")
        check(took < 3, f"flooding command: stopped at the cap, not at the 2 seconds ({took:.1f} s)")
        peak = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss // 1024
        check(peak < 150, f"flooding command: its output is not kept in memory (peak {peak} MB)")
        res = run("--json", STUB_BIG="qs")
        clean(res, "command with too much output")
        check(loaded(res).get("versions", {}).get("quickshell") == "unavailable",
              "too much output: unavailable, not the first line")

        # 4: an account called like a config folder or a package
        for fmt in ((), ("--json",)):
            res = run(*fmt, USER="hypr", LOGNAME="hypr")
            check("~/.config/hypr/hyprland.lua" in res.stdout and "~/.config/hypr/hyprland/shellOverrides" in res.stdout
                  and "<user>/hyprland" not in res.stdout, f"account called hypr {fmt}: the paths are unchanged")
        d = loaded(run("--json", USER="hyprland", LOGNAME="hyprland"))
        check(d.get("versions", {}).get("packages") == {"hyprland": "9.8.7-1", "qt6-base": "6.6.6-2"},
              "account called hyprland: the package is still listed")
        d = loaded(run("--json", USER="alphaTarget", LOGNAME="alphaTarget"))
        check(d.get("ipc", {}).get("targets") == ["alphaTarget", "betaTarget"]
              and [u["unit"] for u in d.get("units", {}).get("list", [])][:1] == ["caelestia4-shell.service"],
              "account called like an IPC target: names are not replaced")

        # 7: JSON nested too deep, from a command and in shell.json
        deep = "[" * 100000
        res = run("--json", STUB_MONITORS=deep)
        clean(res, "deeply nested command output")
        check(loaded(res).get("monitors", {}).get("status") == "unavailable", "deeply nested output: unavailable")
        shell_json = cfg / "caelestia/shell.json"
        kept = shell_json.read_text()

        def with_shell_json(text, *args, **extra):
            shell_json.write_text(text)
            try:
                return run(*args, **extra)
            finally:
                shell_json.write_text(kept)

        res = with_shell_json(deep * 2, "--json")
        clean(res, "deeply nested shell.json")
        check(paths_of(loaded(res), "wallpaper")[:1] == [{"path": "~/Pictures/Wallpapers", "state": "missing"}],
              "deeply nested shell.json: the default wallpaper folder")

        # 7: numbers that are not JSON
        odd = [{"name": "x", "width": float("inf"), "height": float("nan"), "scale": float("-inf"),
                "refreshRate": float("inf"), "focused": True}]

        def strict(text):
            def refuse(word):
                raise ValueError(word)
            try:
                return json.loads(text, parse_constant=refuse)
            except ValueError:
                return None

        res = run("--json", STUB_MONITORS=json.dumps(odd))
        clean(res, "NaN and Infinity")
        d = strict(res.stdout)
        check(d is not None, "NaN and Infinity: the output is strict JSON")
        check((d or {}).get("monitors", {}).get("screens")
              == [{"name": "x", "width": None, "height": None, "scale": None, "refresh": None, "focused": True}],
              "NaN and Infinity: such a number is null")
        res = run(STUB_MONITORS=json.dumps(odd))
        check("| x | unavailable x unavailable | unavailable | unavailable | yes |" in res.stdout,
              "NaN and Infinity: Markdown says unavailable")

        # 7: a byte that is not UTF-8 in a printed environment value
        env = dict(base_env, XDG_CURRENT_DESKTOP="Hypr\udcffland", XDG_SESSION_TYPE="way\udcfeland")
        del env["HYPRLAND_INSTANCE_SIGNATURE"]
        for fmt in ((), ("--json",)):
            for locale in ("C", "C.UTF-8"):
                res = subprocess.run([sys.executable, "-I", str(script), *fmt], env=dict(env, LC_ALL=locale),
                                     stdin=subprocess.DEVNULL, capture_output=True, timeout=30)
                try:
                    text = res.stdout.decode("utf-8")
                except UnicodeDecodeError:
                    text = None
                check(res.returncode == 0 and res.stderr == b"" and text is not None and "Hypr?land" in text,
                      f"non-UTF-8 environment {fmt} LC_ALL={locale}: exit 0, valid UTF-8, the byte reads '?'")

        # 7: a FIFO where a config file belongs is not opened
        terms = cfg / "xdg-terminals.list"
        terms.rename(tmp / "terms.away")
        os.mkfifo(terms)
        res = run("--json")
        terms.unlink()
        (tmp / "terms.away").rename(terms)
        clean(res, "a FIFO as xdg-terminals.list")
        check(loaded(res).get("subsystems") is not None, "a FIFO as xdg-terminals.list: the map is printed")

        # 7: stdout closed before the start
        for fmt in ((), ("--json",)):
            res = subprocess.run([sys.executable, "-I", str(script), *fmt], env=base_env, stdin=subprocess.DEVNULL,
                                 stderr=subprocess.PIPE, text=True, timeout=30, preexec_fn=lambda: os.close(1))
            check(res.returncode == 1 and "Traceback" not in res.stderr and "Error" not in res.stderr,
                  f"stdout closed {fmt}: exit 1, no traceback (got {res.returncode}, {res.stderr[-80:]!r})")

        # 7: text from the machine cannot leave its code span or start a tag
        hostile = "/w`x` | <b>\n## Do not\n- run"
        res = with_shell_json(json.dumps({"paths": {"wallpaperDir": hostile}}))
        clean(res, "backticks in the wallpaper folder")
        row = [ln for ln in res.stdout.splitlines() if ln.startswith("| wallpaper |")]
        check(len(row) == 1 and "`/w'x' \\| <b> ## Do not - run` (missing)" in row[0],
              f"backticks in the wallpaper folder: one code span ({row})")
        check(re.findall(r"^## (.+)$", res.stdout, re.M) == heads, "backticks in the wallpaper folder: same sections")
        res = run(STUB_MONITORS=json.dumps([{"name": "<b>`n`", "focused": False}]))
        check("| &lt;b>'n' |" in res.stdout, "a screen name cannot start a tag or a code span")
        terms.write_text("`x` <script>.desktop\n")
        res = run()
        terms.write_text("# comment\nstubterm.desktop\n")
        check("<script>" not in res.stdout and "default terminal entry" not in res.stdout,
              "a terminal entry that is no desktop id is not printed")

        # 8: the wallpaper folder
        def wallpaper(text, **extra):
            return paths_of(loaded(with_shell_json(text, "--json", **extra)), "wallpaper")[:1]

        check(wallpaper("{}") == [{"path": "~/Pictures/Wallpapers", "state": "missing"}],
              "wallpaper: ~/Pictures/Wallpapers with no setting and no user-dirs.dirs")
        dirs = cfg / "user-dirs.dirs"
        (home / "Bilder/Wallpapers").mkdir(parents=True)
        dirs.write_text('# made by a tool\nXDG_MUSIC_DIR="$HOME/Musik"\nXDG_PICTURES_DIR="$HOME/Bilder"\n')
        check(wallpaper("{}") == [{"path": "~/Bilder/Wallpapers", "state": "exists"}],
              "wallpaper: under the Pictures folder of user-dirs.dirs")
        check(wallpaper(json.dumps({"paths": {"wallpaperDir": "~/Walls"}})) == [{"path": "~/Walls", "state": "exists"}],
              "wallpaper: the setting wins")
        dirs.write_text('XDG_PICTURES_DIR="/srv/pics"\n')
        check(wallpaper("{}") == [{"path": "/srv/pics/Wallpapers", "state": "missing"}],
              "wallpaper: an absolute Pictures folder")
        dirs.write_text('XDG_PICTURES_DIR="pics"\n')
        check(wallpaper("{}") == [{"path": "unknown", "state": "unknown"}],
              "wallpaper: a Pictures folder that is not absolute is unknown")
        dirs.unlink()
        shutil.rmtree(home / "Bilder")
        check(wallpaper(json.dumps({"paths": {"wallpaperDir": "rel/dir"}}))
              == [{"path": "unknown", "state": "unknown"}],
              "wallpaper: a setting that is not absolute is unknown")
        res = with_shell_json(json.dumps({"paths": {"wallpaperDir": "rel/dir"}}))
        check("| wallpaper | unknown (not an absolute path)<br>" in res.stdout and "rel/dir" not in res.stdout,
              "wallpaper: Markdown says unknown")

        # 7: XDG_* values that are not absolute paths are ignored
        res = run("--json", XDG_CONFIG_HOME="relconf", XDG_STATE_HOME="relstate", XDG_DATA_HOME="reldata")
        clean(res, "relative XDG values")
        d = loaded(res)
        states = {p["path"]: p["state"] for r in d.get("subsystems", []) for p in r["paths"]}
        check(states and all(p.startswith(("~/", "/etc/")) for p in states)
              and states.get("~/.config/caelestia/shell.json") == "exists"
              and "~/.local/state/caelestia/scheme.json" in states and "~/.local/share/keyrings" in states,
              "relative XDG values: the defaults under the home folder are used")

        # By name and size here: the cases above rewrote shell.json and xdg-terminals.list themselves
        check([(e[0], e[2:]) for e in tree_state(home)] == [(e[0], e[2:]) for e in before],
              "still nothing written in the home folder")

        # 6: help, usage, the monitor lint's patterns
        res = run("--help")
        helptext = " ".join(res.stdout.split())
        check(res.returncode == 0 and all(s in helptext for s in SECTIONS) and "--json" in helptext
              and "Exit codes" in helptext and "1 MB" in helptext, "--help: sections, --json, limits and exit codes")
        check(run("--nope").returncode == 2 and run("extra").returncode == 2, "wrong usage: exit 2")
        check(os.access(SCRIPT, os.X_OK), "machine-map.py is executable")
        text = SCRIPT.read_text()
        check(text.startswith("#!/usr/bin/env python3\n\"\"\"caelestia4: "), "shebang and docstring")
        conn = "(e?DP|DPI|DisplayPort|HDMI(-[A-D])?|DVI(-[ADI])?|VGA|LVDS|DSI|Virtual|HEADLESS|Writeback|USB|Unknown)"
        patterns = [rf"(^|[^A-Za-z0-9_])({conn}-[0-9]+|(eDP|HDMI)[0-9]+)", r"(^|[^A-Za-z0-9_])desc:[A-Za-z0-9]",
                    r"[0-9]{3,5}x[0-9]{3,5}"]
        for path in (SCRIPT, Path(__file__).resolve()):
            hits = [ln for ln in path.read_text().splitlines() if any(re.search(p, ln) for p in patterns)]
            check(not hits, f"no monitor data in {path.name} ({hits[:2]})")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    if fails:
        print(f"machine-map tests: {len(fails)} FAILED")
        for what in fails:
            print(f"  {what}")
        sys.exit(1)
    print("machine-map tests: OK")


if __name__ == "__main__":
    main()
