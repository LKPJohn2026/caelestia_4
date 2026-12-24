#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/crash-report.py, the redacted crash bundle of the crash hand-off.

  python3 -I tools/tests/crash-report/run.py

The script runs as `python3 -I <absolute path>/crash-report.py` from a temporary working folder (so loading redact.py
by path is what makes it work, critique C11), with an environment built from nothing: a made-up HOME and a PATH that
holds only stub commands (coredumpctl, systemctl, journalctl, hyprctl), each logging its argv. Nothing of the real
desktop or home is read. Checked:
1. Valid JSON, version 1, until; only the crash folder newer than --since; its System Information, Environment and
   Build sections, unknown Instance lines and the log file beside it never appear; 60 stack and 40 log tail lines.
2. No planted key, e-mail or MAC address, no monitor word (read from the stub hyprctl's own JSON, put together here
   from pieces, so the repo holds no monitor data), HOME as ~, also in the journal lines (with a bearer token).
3. Scopes: shell, units (a coredump matched by the ExecMainPID of a failed caelestia4-* unit), all; another uid's
   coredump and one older than --since are dropped in every scope; a unit that failed before --since is left out.
   coredumpctl is never asked for info, dump or debug.
4. --max-bytes: journal lines go first, oldest first, then stack lines; the output fits and says "cut".
5. hyprctl failing or hanging: the bundle is still made, with "monitorsRedacted": false. No events: hyprctl is not
   asked. Wrong usage exits 2.
"""
import json
import os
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
SCRIPT = REPO / "dots/.config/quickshell/ii/scripts/caelestia4/crash-report.py"
UID = os.getuid()
MARK = "QZXmark"

fails = 0


def ok(msg):
    print(f"ok: {msg}")


def bad(msg):
    global fails
    fails += 1
    print(f"FAIL: {msg}")


def check(cond, msg, detail=""):
    if cond:
        ok(msg)
    else:
        bad(msg + (f": {detail}" if detail else ""))


# Every stub: logs "<name> <argv as JSON>" to $C4T_LOG, then acts on $C4T_DIR/stubs.json
STUB = r'''#!{py} -I
import json, os, sys, time
name = os.path.basename(sys.argv[0])
args = sys.argv[1:]
with open(os.environ["C4T_LOG"], "a") as f:
    f.write(name + " " + json.dumps(args) + "\n")
conf = json.load(open(os.path.join(os.environ["C4T_DIR"], "stubs.json")))
mode = conf.get(name + "_mode", "ok")
if mode == "fail":
    sys.exit(1)
if mode == "hang":
    time.sleep(30)
if name == "coredumpctl":
    if any(a in ("info", "dump", "debug", "gdb") for a in args):
        sys.exit(99)
    if args[:1] == ["list"]:
        rows = conf["coredumps"]
        if not rows:
            print("No coredumps found.", file=sys.stderr)
            sys.exit(1)
        print(json.dumps(rows))
elif name == "systemctl":
    if "list-units" in args:
        print(json.dumps([{{"unit": u, "load": "loaded", "active": "failed", "sub": "failed",
                           "description": "x"}} for u in conf["units"]]))
    elif "show" in args:
        unit = args[args.index("show") + 1]
        info = conf["unit_info"].get(unit, [0, ""])
        print("StateChangeTimestamp=" + info[1])
        print("ExecMainPID=%d" % info[0])
elif name == "journalctl":
    unit = args[args.index("-u") + 1]
    n = int(args[args.index("-n") + 1])
    lines = conf["journal"].get(unit, [])
    print("\n".join(lines[-n:]))
elif name == "hyprctl":
    if args == ["monitors", "all", "-j"] and "monitors_all" in conf:
        print(json.dumps(conf["monitors_all"]))
    elif args == ["monitors", "-j"]:
        print(json.dumps(conf["monitors"]))
    else:
        sys.exit(98)
'''


class Env:
    def __init__(self, tmp):
        self.tmp = Path(tmp)
        self.home = self.tmp / "home" / "crashuser"
        self.bin = self.tmp / "bin"
        self.cwd = self.tmp / "cwd"
        self.log = self.tmp / "stub.log"
        for d in (self.home, self.bin, self.cwd):
            d.mkdir(parents=True)
        for name in ("coredumpctl", "systemctl", "journalctl", "hyprctl"):
            p = self.bin / name
            p.write_text(STUB.format(py=sys.executable))
            p.chmod(0o755)

    def write_conf(self, conf):
        (self.tmp / "stubs.json").write_text(json.dumps(conf))

    def run(self, *args, extra_env=None):
        self.log.write_text("")
        env = {"HOME": str(self.home), "PATH": str(self.bin), "C4T_LOG": str(self.log), "C4T_DIR": str(self.tmp),
               "LANG": "C.UTF-8"}
        env.update(extra_env or {})
        start = time.monotonic()
        res = subprocess.run([sys.executable, "-I", str(SCRIPT), *args], cwd=self.cwd, env=env,
                             capture_output=True, timeout=60, check=False)
        took = time.monotonic() - start
        out = res.stdout.decode("utf-8", "replace")
        try:
            data = json.loads(out)
        except ValueError:
            data = None
        return res.returncode, out, data, res.stderr.decode("utf-8", "replace"), took

    def calls(self):
        out = []
        for line in self.log.read_text().splitlines():
            name, _, argv = line.partition(" ")
            out.append((name, json.loads(argv)))
        return out


def main():
    with tempfile.TemporaryDirectory() as tmp:
        e = Env(tmp)
        home = str(e.home)
        now = time.time()
        since = int(now) - 3600
        new_t, old_t = since + 600, since - 600

        # Planted things: a key, an e-mail address, a MAC address, monitor words (from pieces), a bearer token
        key = "sk" + "-ant-" + MARK + "AbCdEf0123456789"
        email = "crash.user" + "@" + "mail.example.org"
        mac = ":".join(["0a", "1b", "2c", "3d", "4e", "5f"])
        mon_name = "ZQ" + "X-9"
        mon_desc = "Zorblax " + "Vision 27 " + "0xC4C4"
        mon_make, mon_model, mon_serial = "Zorblax" + "Corp", "Vision" + "27Q", "SN" + "77" + "4411"
        bearer = "Bearer " + MARK + "jrn0123456789"
        monitors = [{"id": 0, "name": mon_name, "description": mon_desc, "make": mon_make, "model": mon_model,
                     "serial": mon_serial, "width": 1, "height": 1},
                    {"id": 1, "name": "ab", "description": "", "make": "", "model": "", "serial": ""}]
        mon_words = [mon_name, mon_desc, mon_make, mon_model, mon_serial]

        # Two Quickshell crash folders: one newer than --since, one older
        crashes = e.home / ".cache/quickshell/crashes"
        stack = [f"#{i:<2} 0x00007f00000{i:05d} in Frame{i}() at /usr/lib/libQt6Qml.so.6" for i in range(80)]
        tail = [f"  INFO tail line {i} from {home}/.config/quickshell/ii/x.qml" for i in range(60)]
        tail[-1] = f"  WARN last tail line {email} {mac} {mon_name} {mon_desc}"
        report = "\n".join([
            "===== Version Information =====", "Quickshell: 0.0.0-test", "Qt: 6.0.0-test", "",
            "===== Build Information =====", "Configuration: BUILDMARK build only", "",
            "===== System Information =====", "Hostname: SYSMARK-host", f"Display: {mon_name} {mon_desc}", "",
            "===== Environment (trimmed) =====", f"ANTHROPIC_API_KEY={key}", f"EMAIL={email}", f"MAC={mac}",
            "ENVMARK=1", "",
            "===== Instance Information =====", "Signal: 11 (SIGSEGV)", "Crashed process ID: 4321",
            "Run ID: run123", "Shell ID: shell456", f"Config Path: {home}/.config/quickshell/ii/shell.qml",
            "Secret Thing: INSTMARK", "",
            "===== Stacktrace =====", *stack, "",
            "===== Log Tail =====", *tail, "",
        ])
        for name, t in (("new1", new_t), ("old0", old_t)):
            d = crashes / name
            d.mkdir(parents=True)
            (d / "report.txt").write_text(report.replace("Quickshell: 0.0.0-test", f"Quickshell: 0.0.0-{name}"))
            (d / "log.qslog.log").write_text("QSLOGMARK whole log\n")
            os.utime(d / "report.txt", (t, t))

        def us(t):
            return int(t * 1e6)
        coredumps = [
            {"time": us(new_t), "pid": 1001, "uid": UID, "gid": UID, "sig": 11, "corefile": "present",
             "exe": "/usr/bin/quickshell", "size": 1},
            {"time": us(new_t + 1), "pid": 4242, "uid": UID, "gid": UID, "sig": 6, "corefile": "present",
             "exe": "/usr/bin/unitprog", "size": 1},
            {"time": us(new_t + 2), "pid": 5555, "uid": UID, "gid": UID, "sig": 11, "corefile": "present",
             "exe": "/usr/bin/otherapp", "size": 1},
            {"time": us(new_t + 3), "pid": 6666, "uid": UID + 1, "gid": UID + 1, "sig": 11, "corefile": "present",
             "exe": "/usr/bin/quickshell", "size": 1},
            {"time": us(new_t + 4), "pid": 5556, "uid": UID, "gid": UID, "sig": 6, "corefile": "present",
             "exe": f"/opt/{mon_make}/{mon_model}", "size": 1},
            {"time": us(old_t), "pid": 7777, "uid": UID, "gid": UID, "sig": 11, "corefile": "present",
             "exe": "/usr/bin/qs", "size": 1},
        ]
        journal_lines = [f"jline {i} plain" for i in range(70)]
        journal_lines[0] = "jline OLDEST plain"
        journal_lines[-1] = f"jline NEWEST {bearer} at {home}/.local/state/x mail {email}"
        conf = {
            "coredumps": coredumps,
            "units": ["caelestia4-shell.service", "caelestia4-x.service", "other.service", "caelestia4-old.service",
                      "bad name;rm.service"],
            "unit_info": {
                "caelestia4-shell.service": [2001, f"@{new_t}"],
                "caelestia4-x.service": [4242, f"@{new_t + 5}"],
                "other.service": [3001, f"@{new_t + 6}"],
                "caelestia4-old.service": [8888, f"@{old_t}"],
            },
            "journal": {u: list(journal_lines) for u in ("caelestia4-shell.service", "caelestia4-x.service",
                                                       "other.service", "caelestia4-old.service")},
            "monitors": monitors,
        }
        e.write_conf(conf)
        big = ["--max-bytes", "10000000"]

        # ---- 1, 2: the shell scope, no cap
        rc, out, data, err, _ = e.run("--since", str(since), *big)
        check(rc == 0 and isinstance(data, dict), "runs under -I from another folder, prints JSON", err[-400:])
        if not isinstance(data, dict):
            print("crash-report tests: FAILED (no JSON)")
            return 1
        check(data.get("version") == 1 and isinstance(data.get("until"), (int, float))
              and abs(data["until"] - now) < 120, "version 1 and until")
        check(data.get("monitorsRedacted") is True and data.get("cut") is False, "monitorsRedacted true, not cut")
        evs = data["events"]
        kinds = sorted(x["kind"] for x in evs)
        check(kinds == ["coredump", "qs-crash", "unit-failed"], "shell scope: one of each kind", kinds)
        qs = [x for x in evs if x["kind"] == "qs-crash"]
        qs = qs[0] if qs else {"lines": [], "title": ""}
        check("Quickshell: 0.0.0-new1" in qs["lines"] and "0.0.0-old0" not in out,
              "only the crash folder newer than --since")
        check(qs["title"] == "Quickshell crashed (11 (SIGSEGV))", "crash title from the Signal line", qs["title"])
        for marker in ("BUILDMARK", "SYSMARK", "ENVMARK", "INSTMARK", "QSLOGMARK", "ANTHROPIC_API_KEY",
                       "System Information", "Environment"):
            check(marker not in out, f"left out: {marker}")
        stack_kept = [l for l in qs["lines"] if l.startswith("#")]
        check(len(stack_kept) == 60 and stack_kept[0].startswith("#0 ") and "Frame59()" in stack_kept[-1],
              "the first 60 stack lines", len(stack_kept))
        tail_kept = [l for l in qs["lines"] if "tail line" in l]
        check(len(tail_kept) == 40 and "tail line 20 " in tail_kept[0] and "last tail line" in tail_kept[-1],
              "the last 40 log tail lines", len(tail_kept))
        check("Config Path: ~/.config/quickshell/ii/shell.qml" in qs["lines"], "Instance lines kept, HOME as ~")
        check("Run ID: run123" in qs["lines"] and "Signal: 11 (SIGSEGV)" in qs["lines"], "Instance keys kept")
        check(MARK not in out, "no planted key or bearer token")
        check(email not in out and "mail.example.org" not in out and "[email]" in out, "no e-mail address")
        check(mac not in out.lower() and "[mac]" in out, "no MAC address")
        leaked = [w for w in mon_words if w.lower() in out.lower()]
        check(not leaked and "[monitor]" in out, "no monitor word", leaked)
        check(home not in out and "~/" in out, "HOME reads ~")
        unit = [x for x in evs if x["kind"] == "unit-failed"]
        unit = unit[0] if unit else {"lines": [], "title": ""}
        check(unit["title"] == "caelestia4-shell.service failed" and len(unit["lines"]) == 50
              and unit["lines"][-1].startswith("jline NEWEST Bearer <removed>"),
              "the shell unit's last 50 journal lines, redacted", unit["lines"][-1:])
        core = [x for x in evs if x["kind"] == "coredump"]
        check(len(core) == 1 and core[0]["title"] == "quickshell dumped core (SIGSEGV)"
              and core[0]["at"] == int(new_t), "the shell's own coredump only", [c["title"] for c in core])
        calls = e.calls()
        cd = [a for n, a in calls if n == "coredumpctl"]
        check(cd == [["list", "--json=short", "--no-pager", f"--since=@{since}"]], "coredumpctl: list only", cd)
        jr = [a for n, a in calls if n == "journalctl"]
        check(jr == [["--user", "-u", "caelestia4-shell.service", "-n", "50", "-o", "cat", "--no-pager"]],
              "journalctl: the shell unit only, by argv", jr)
        check(not any("bad name" in json.dumps(a) for _, a in calls), "a unit name that is not one is never passed")

        # ---- 3: scopes
        rc, out, data, err, _ = e.run("--since", str(since), "--scope", "units", *big)
        evs = data["events"] if data else []
        cores = sorted(x["title"].split()[0] for x in evs if x["kind"] == "coredump")
        units = sorted(x["title"].split()[0] for x in evs if x["kind"] == "unit-failed")
        check(cores == ["quickshell", "unitprog"], "units scope: coredump by a failed unit's ExecMainPID", cores)
        check(units == ["caelestia4-shell.service", "caelestia4-x.service"], "units scope: caelestia4-* units",
              units)
        rc, out, data, err, _ = e.run("--since", str(since), "--scope", "all", *big)
        evs = data["events"] if data else []
        cores = sorted(x["title"].split()[0] for x in evs if x["kind"] == "coredump")
        units = sorted(x["title"].split()[0] for x in evs if x["kind"] == "unit-failed")
        check(cores == ["[monitor]", "otherapp", "quickshell", "unitprog"],
              "all scope: every own coredump, no other uid's, none older than --since", cores)
        check(units == ["caelestia4-shell.service", "caelestia4-x.service", "other.service"],
              "all scope: every failed unit since --since", units)
        leaked = [w for w in mon_words if w.lower() in out.lower()]
        check(not leaked, "all scope: no monitor word, also in titles", leaked)
        check(not any("bad name" in json.dumps(a) for _, a in e.calls()) and "bad name" not in out,
              "all scope: a unit name that is not one is never passed or shown")
        ats = [x["at"] for x in evs]
        check(ats == sorted(ats), "events oldest first")
        check(all(n != "coredumpctl" or a[0] == "list" for n, a in e.calls()), "never info, dump or debug")

        # ---- 4: the size cap
        rc, out, data, err, _ = e.run("--since", str(since), "--scope", "all", *big)
        full = len(out.rstrip("\n").encode())
        cap = full - 600
        rc, out, data, err, _ = e.run("--since", str(since), "--scope", "all", "--max-bytes", str(cap))
        size = len(out.rstrip("\n").encode())
        check(rc == 0 and data and size <= cap and data.get("cut") is True, f"cap {cap}: {size} bytes, cut")
        if data:
            evs = data["events"]
            q = [x for x in evs if x["kind"] == "qs-crash"][0]["lines"]
            check(len([l for l in q if l.startswith("#")]) == 60, "journal lines go before stack lines")
            jl = [x["lines"] for x in evs if x["kind"] == "unit-failed"]
            check(all(l and l[-1].startswith("jline NEWEST") for l in jl), "the newest journal lines stay")
            last50 = journal_lines[-50:]
            check(any(len(l) < 50 for l in jl) and all(l[:-1] == last50[50 - len(l):-1] for l in jl),
                  "the oldest journal lines go first", [len(l) for l in jl])
        rc, out, data, err, _ = e.run("--since", str(since), "--scope", "all", "--max-bytes", "1500")
        size = len(out.rstrip("\n").encode())
        check(rc == 0 and data and size <= 1500 and data.get("cut") is True, f"cap 1500: {size} bytes, cut")
        if data:
            q = [x for x in data["events"] if x["kind"] == "qs-crash"]
            n_stack = len([l for l in q[0]["lines"] if l.startswith("#")]) if q else 0
            check(n_stack < 60, "stack lines go when journal lines were not enough", n_stack)

        # ---- 5: hyprctl failing or hanging, no events, wrong usage
        for mode in ("fail", "hang"):
            e.write_conf(dict(conf, hyprctl_mode=mode))
            rc, out, data, err, took = e.run("--since", str(since), *big, extra_env={"C4_CRASH_TIMEOUT": "1"})
            check(rc == 0 and data and data.get("monitorsRedacted") is False and len(data["events"]) == 3
                  and took < 20, f"hyprctl {mode}: bundle made, monitorsRedacted false ({took:.1f} s)")
            check(MARK not in out and email not in out, f"hyprctl {mode}: the rest is still redacted")
        # A monitor disabled or unplugged since the crash: only `monitors all` lists it, and the log may name it
        gone = "Gone" + "Mon-77"
        shell_journal = list(journal_lines)
        shell_journal[-1] = f"jline NEWEST output {gone} lost"
        e.write_conf(dict(conf, monitors_all=monitors + [{"id": 2, "name": gone, "description": "", "make": "",
                                                          "model": "", "serial": "", "disabled": True}],
                          journal=dict(conf["journal"], **{"caelestia4-shell.service": shell_journal})))
        rc, out, data, err, _ = e.run("--since", str(since), *big)
        hy = [a for n, a in e.calls() if n == "hyprctl"]
        check(rc == 0 and data and gone not in out and data.get("monitorsRedacted") is True
              and hy[:1] == [["monitors", "all", "-j"]], "a disabled monitor is redacted too (monitors all)", hy)
        # A hyprctl without `monitors all`: `monitors -j` after it
        e.write_conf(conf)
        rc, out, data, err, _ = e.run("--since", str(since), *big)
        hy = [a for n, a in e.calls() if n == "hyprctl"]
        check(data and data.get("monitorsRedacted") is True
              and hy == [["monitors", "all", "-j"], ["monitors", "-j"]], "fallback to monitors -j", hy)
        rc, out, data, err, _ = e.run("--since", str(int(now) + 86400), *big)
        check(rc == 0 and data and data["events"] == [] and data.get("monitorsRedacted") is True,
              "nothing new: no events")
        check(not any(n == "hyprctl" for n, _ in e.calls()), "nothing new: hyprctl not asked")
        e.write_conf(dict(conf, coredumpctl_mode="fail", systemctl_mode="fail"))
        rc, out, data, err, _ = e.run("--since", str(since), *big)
        check(rc == 0 and data and [x["kind"] for x in data["events"]] == ["qs-crash"],
              "coredumpctl and systemctl failing: the crash folder still read")
        shutil.rmtree(e.home / ".cache")
        e.write_conf(conf)
        rc, out, data, err, _ = e.run("--since", str(since), *big)
        check(rc == 0 and data and "qs-crash" not in [x["kind"] for x in data["events"]], "no crash folder: fine")
        for args in ([], ["--since", "x"], ["--since", "1", "--scope", "bogus"], ["--since", "1", "--max-bytes", "10"],
                     ["--since", "-5"]):
            rc, out, data, err, _ = e.run(*args)
            check(rc == 2 and not out, f"wrong usage {args}: exit 2")

        # The script never changes sys.path (it loads redact.py by path)
        src = SCRIPT.read_text()
        check("sys.path" not in src and "spec_from_file_location" in src, "redact.py loaded by path, no sys.path")

    print("crash-report tests: " + ("OK" if not fails else f"{fails} FAILED"))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
