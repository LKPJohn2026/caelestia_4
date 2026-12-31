#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/system-check.py, what Nexus > System check shows.

  python3 -I tools/tests/system-check/run.py

The script runs as `python3 -I` with an environment built from nothing: a made-up HOME, C4_CHECK_ROOT for the system's
files and a PATH that holds only stubs (systemctl, qs, pacman, hyprctl, df, ...), each logging its argv and answering
from a table. Nothing of the real system is read or asked. Checked:
1. Everything in order: every check says ok. For each check a broken case: the state, and exactly what it names.
2. A command that is missing, fails or never answers makes its own check "unknown" or "skipped", and no other.
3. Only commands that look are run, and the home folder is as it was, down to the times.
4. A secret in another program's text doesn't come out. A folder that is mounted on demand isn't touched.
5. --repair: the exact commands of each repair, and what is refused: a finding that isn't there any more, a unit that isn't
   the shell's, a process that is the unit's own, its child, another program's or not a copy of the shell. A unit that
   starts but ends again isn't called repaired, nor is anything the next check can't tell.
6. The page has a sentence for every check and every reason the script can give, and no other. The lists of packages and
   units are the installer's, and the page offers the script's repairs, each for its check.
7. One heavy app at a time (Nexus > Power & idle): nothing is said with its switch off or a settings file that can't be
   read, the watcher that doesn't run with the switch on, and the fans' root part only with the fans' switch on too.
"""
import json
import os
import re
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

REPO = Path(__file__).resolve().parents[3]
II = REPO / "dots/.config/quickshell/ii"
SCRIPT = II / "scripts/caelestia4/system-check.py"
PAGE = II / "modules/caelestia/nexus/pages/SystemCheckPage.qml"
GIB = 1024 ** 3

fails = 0


def check(cond, msg, detail=""):
    global fails
    print(f"ok: {msg}" if cond else f"FAIL: {msg}" + (f": {detail}" if detail != "" else ""))
    fails += not cond


# Every stub: logs its argv as one JSON line, then answers with the first row of its table that its arguments start with. A
# list of texts is one for each call, the last of them for all that follow
STUB = """#!{py} -I
import json, os, sys, time
name, args = os.path.basename(sys.argv[0]), sys.argv[1:]
with open(os.environ["SC_DIR"] + "/log", "a") as f:
    f.write(json.dumps([name, *args]) + "\\n")
for start, code, text in json.load(open(os.environ["SC_DIR"] + "/table.json")).get(name, []):
    if args[:len(start)] == start:
        if code == "hang":
            time.sleep(600)
        if isinstance(text, list):
            asked = [json.loads(l) for l in open(os.environ["SC_DIR"] + "/log")]
            text = text[min(sum(a[0] == name and a[1:][:len(start)] == start for a in asked), len(text)) - 1]
        sys.stdout.write(text)
        sys.exit(code)
sys.exit(97)
"""
PACKAGES = re.search(r"^for p in (hyprland .*); do$", (REPO / "tools/install-main.sh").read_text(), re.M)[1].split()
SETUP = (REPO / "tools/uwsm-setup.sh").read_text()
UNITS = re.search(r"^enable=\((.*)\)$", SETUP, re.M)[1].split()
OPTIONAL = {m[1]: m[2].split() for m in re.finditer(r"^command -v (\S+) .*enable\+=\((.*)\)$", SETUP, re.M)}
ALL_UNITS = UNITS + [u for units in OPTIONAL.values() for u in units]
MAIN = 4242
WATCHER = "caelestia4-gpu-turn.service"
ASK_WATCHER = ["--user", "show", "-p", "ActiveState,SubState", WATCHER]


class Case:
    """A computer where everything is in order, for a test to break"""

    def __init__(self, tmp):
        self.dir = Path(tempfile.mkdtemp(dir=tmp))
        self.home, self.root, self.bin = self.dir / "home", self.dir / "root", self.dir / "bin"
        self.config, self.clone = self.home / ".config", self.dir / "clone"
        # (a unit that was started again is looked at once, unless a case waits for what it says next)
        self.env = {"HYPRLAND_INSTANCE_SIGNATURE": "test", "C4_CHECK_STAYS": "0"}
        self.bin.mkdir()
        for name in ["systemctl", "qs", "pacman", "hyprctl", "df", "uname", "pacdiff", "coredumpctl", "journalctl", *OPTIONAL]:
            self.stub(name)
        (self.bin / "bash").symlink_to(shutil.which("bash"))
        qml = self.home / ".local/lib/qt6/qml"
        for name in ("Caelestia", "Caelestia4"):
            self.write(qml / name / "caelestia4-build.json", '{"qt": "6.10.0"}')
            (qml / name / "Part").mkdir()
        # (only read, for the Qt version in it)
        self.write(self.bin / "quickshell", "x\0" + "6.10.0\0x").chmod(0o755)
        self.write(self.config / "quickshell/ii/shell.qml", "")
        self.write(self.config / "caelestia/shell.json", "{}")
        # (both switches of One heavy app at a time are on, so that its check has something to look at)
        self.heavy(True, True)
        self.write(self.config / "caelestia4/repo", f"{self.clone}\n")
        self.write(self.clone / "tools/uwsm-setup.sh", "")
        for name in ("aur-update-service.sh", "update-at-shutdown-service.sh", "passwordless-sudo-setup.sh"):
            self.write(self.clone / "tools" / name, 'echo "$SC_HELPER"\n')
        self.write(self.clone / "tools/fans-full-setup.sh", 'echo "$SC_FANS"\n')
        self.stamp = self.write(self.root / "usr/local/lib/caelestia4/fans-full.stamp", "x\n")
        self.env["SC_FANS"] = "on"
        for unit in ALL_UNITS:
            name = re.sub("@.*[.]", "@.", unit)
            for folder in (self.clone / "dots/.config/systemd/user", self.config / "systemd/user"):
                self.write(folder / name, f"[Unit] {name}")
        self.guard = self.home / ".local/lib/caelestia4/shell-guard.sh"
        self.write(self.clone / "dots/.config/quickshell/ii/scripts/caelestia4/shell-guard.sh", 'echo "$SC_GUARD"\n')
        self.write(self.guard, 'echo "$SC_GUARD"\n')
        self.env["SC_GUARD"] = "good=2026-01-02T03:04:05+00:00 version=good returned=never back=no"
        self.env["SC_HELPER"] = "off"
        self.write(self.config / "xdg-desktop-portal/hyprland-portals.conf",
                   "[preferred]\n# a.b = nobody\ndefault = hyprland;gtk\norg.freedesktop.impl.portal.FileChooser = wormhole;gtk\n"
                   "org.freedesktop.impl.portal.Usb = none\n")
        for name in ("hyprland", "gtk"):
            self.write(self.root / f"usr/share/xdg-desktop-portal/portals/{name}.portal", "")
        for name in ("google-sans-flex", "caveat", "pacifico"):
            self.write(self.root / f"usr/local/share/fonts/caelestia4/{name}/a.ttf", "")
        self.write(self.root / "usr/lib/modules/7.0-test/modules.dep", "")
        self.stats = self.root / "sys/fs/btrfs/0000-1111/devinfo/1/error_stats"
        self.write(self.stats, "write_errs 0\ncorruption_errs 0\n")
        self.mounts("/ btrfs", "/boot vfat", "/efi autofs")
        self.table = {
            "systemctl": [
                [["--user", "list-units", "--state=failed"], 0, "[]"], [["list-units", "--state=failed"], 0, "[]"],
                [["--user", "is-enabled", "gnome-keyring-daemon.socket"], 0, "enabled\n"],
                [["--user", "is-enabled"], 0, "enabled\n" * len(ALL_UNITS)],
                [["--user", "show", "-p", "MainPID"], 0, f"{MAIN}\n"], [["--user", "is-failed"], 1, "active\n"],
                [ASK_WATCHER, 0, "ActiveState=active\nSubState=running\n"]],
            "qs": [[["--version"], 0, "Quickshell 0.3 (revision abcdef)"], [["list"], 0, self.instances(MAIN)]],
            "pacman": [[["-Q", "qt6-base"], 0, "qt6-base 6.10.2-1\n"], [["-Qqo"], 0, "caelestia4-quickshell\n"],
                       [["-Q"], 0, "".join(f"{p} 1-1\n" for p in PACKAGES)]],
            "hyprctl": [[["-j", "configerrors"], 0, '[\n\t""\n]\n']],
            "df": [[["-B1", "--output=avail", "--", "/boot"], 0, f"Avail\n{GIB}\n"],
                   [["-B1", "--output=avail", "--", "/"], 0, f"Avail\n{500 * GIB}\n"]],
            "uname": [[["-r"], 0, "7.0-test\n"]],
            "pacdiff": [[["-o"], 0, "/etc/pacman.d/mirrorlist.pacnew\n"]],
            "coredumpctl": [[["list"], 0, "[]"]],
        }

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def heavy(self, one, fans, **more):
        """The two switches of Nexus > Power & idle > One heavy app at a time, as the shell writes them"""
        games = {"oneHeavyApp": one, "fansFull": fans}
        self.write(self.config / "illogical-impulse/config.json", json.dumps({"caelestia": {"games": games}, **more}))

    def stub(self, name):
        self.write(self.bin / name, STUB.format(py=sys.executable)).chmod(0o755)

    def answer(self, name, start, code, text=""):
        self.table[name].insert(0, [start, code, text])

    def mounts(self, *lines):
        rows = [f"{i} 1 0:{i} / {l.split()[0]} rw - {l.split()[1]} none rw\n" for i, l in enumerate(lines, 20)]
        self.write(self.root / "proc/self/mountinfo", "".join(rows))

    def instances(self, *pids, config=None):
        path = str(config or self.config / "quickshell/ii/shell.qml")
        return json.dumps([{"id": "x", "pid": p, "shell_id": "y", "config_path": path, "launch_time": ""} for p in pids])

    def command(self, *args):
        self.write(self.dir / "table.json", json.dumps(self.table))
        env = {"PATH": str(self.bin), "HOME": str(self.home), "LANG": "C.UTF-8", "SC_DIR": str(self.dir),
               "C4_CHECK_ROOT": str(self.root), **self.env}
        return subprocess.run([sys.executable, "-I", str(SCRIPT), *args], env=env, capture_output=True, text=True, timeout=300)

    def run(self):
        p = self.command()
        self.results = {r["id"]: r for r in json.loads(p.stdout)["results"]}
        return self.results

    def log(self):
        return [json.loads(l) for l in (self.dir / "log").read_text().splitlines()]


def tree(folder):
    return {str(p.relative_to(folder)): (p.lstat().st_mtime_ns, p.read_bytes() if p.is_file() else None)
            for p in sorted(folder.rglob("*"))}


def failed(*units):
    return json.dumps([{"unit": u, "load": "loaded", "active": "failed", "sub": "failed", "description": "x"} for u in units])


# What a plain run may ask: each command's first arguments
LOOKS = [["systemctl", "--user", "list-units", "--state=failed"], ["systemctl", "list-units", "--state=failed"],
         ["systemctl", "--user", "is-enabled"], ["systemctl", "--user", "is-failed"],
         ["systemctl", *ASK_WATCHER],
         ["systemctl", "--user", "show", "-p", "MainPID", "--value"], ["qs", "--version"], ["qs", "list", "--all", "--json"],
         ["pacman", "-Q"], ["pacman", "-Qqo"], ["hyprctl", "-j", "configerrors"], ["df", "-B1", "--output=avail", "--"],
         ["uname", "-r"], ["pacdiff", "-o", "--nocolor"], ["coredumpctl", "list"], ["journalctl", "--user", "-u"],
         ["hyprctl", "monitors"], ["systemctl", "--user", "show", "caelestia4-shell.service"],
         ["systemctl", "--user", "show", "-p", "ActiveState,SubState,NRestarts", "--"]]

tmp = tempfile.mkdtemp()
details = set()
try:
    # ---- in order
    c = Case(tmp)
    before = tree(c.home), tree(c.root), tree(c.clone)
    r = c.run()
    states = {i: x["state"] for i, x in r.items()}
    check(set(states.values()) == {"ok"}, f"everything in order: all {len(r)} checks say ok", states)
    check((tree(c.home), tree(c.root), tree(c.clone)) == before, "nothing was written")
    odd = [l for l in c.log() if not any(l[:len(k)] == k for k in LOOKS)]
    check(not odd, "only commands that look were run", odd)
    check(not any("/efi" in l for l in c.log()), "a folder that is mounted on demand isn't asked about")
    text = c.command("--text")
    check(text.returncode == 0 and len(text.stdout.splitlines()) == len(r) and "PROBLEM" not in text.stdout, "--text: a line each")
    check(c.command("--fix").returncode == 2, "wrong usage ends with 2")
    ids = set(r)

    # ---- one thing broken at a time
    def broken(what, name, state, items, change, env=None, skips=()):
        """change breaks a case; then check `name` says `state` with these items ("key" or "key:detail"), and all else ok
        (or skipped, for the checks in `skips`)"""
        case = Case(tmp)
        case.env.update(env or {})
        change(case)
        res = case.run()
        got = [i["key"] + (f":{i['detail']}" if i["detail"] else "") for i in res[name]["items"]]
        details.update(i["detail"] for i in res[name]["items"] if name not in ("disk", "disk-errors", "settings-files"))
        others = {i: x["state"] for i, x in res.items() if i != name and x["state"] != "ok"}
        check((res[name]["state"], got) == (state, items) and others == {i: "skipped" for i in skips},
              f"{name}: {what}", (res[name], others))
        return res[name]

    def gone(path):
        return lambda case: path(case).unlink()

    broken("a unit of an app", "user-units", "notice", ["app@one.service"],
           lambda x: x.answer("systemctl", ["--user", "list-units"], 0, failed("app@one.service")))
    broken("a unit of the shell", "user-units", "problem", ["caelestia4-cliphist@text.service", "b.timer"],
           lambda x: x.answer("systemctl", ["--user", "list-units"], 0, failed("caelestia4-cliphist@text.service", "b.timer")))
    many = [f"u{i}.service" for i in range(30)]
    res = broken("more than fit", "system-units", "notice", many[:20],
                 lambda x: x.answer("systemctl", ["list-units"], 0, failed(*many)))
    check(res["values"]["total"] == 30, "and how many there are")
    broken("a new Qt minor version", "rebuild", "problem", ["Quickshell:rebuild", "Caelestia plugin:rebuild", "Caelestia4 native:rebuild"],
           lambda x: x.answer("pacman", ["-Q", "qt6-base"], 0, "qt6-base 6.11.0-1\n"))
    broken("the native module isn't there", "rebuild", "problem", ["Caelestia4 native:missing"],
           lambda x: shutil.rmtree(x.home / ".local/lib/qt6/qml/Caelestia4"))

    def units_broken(x):
        s = ["enabled"] * len(ALL_UNITS)
        s[0], s[2], s[-1] = "disabled", "not-found", "masked"
        x.answer("systemctl", ["--user", "is-enabled", ALL_UNITS[0]], 1, "\n".join(s) + "\n")
        (x.config / "systemd/user/caelestia4-shell.service").write_text("an older one")
        x.write(x.guard, 'echo "$SC_GUARD" # older')
    broken("off, not there, older", "shell-units", "notice",
           [f"{UNITS[0]}:off", "caelestia4-shell.service:old", f"{UNITS[2]}:missing", f"{ALL_UNITS[-1]}:off", "shell-guard.sh:old"], units_broken)

    def no_programs(x):
        for name in OPTIONAL:
            (x.bin / name).unlink()
        x.answer("systemctl", ["--user", "is-enabled", ALL_UNITS[0]], 0, "enabled\n" * len(UNITS))
    c = Case(tmp)
    no_programs(c)
    check(c.run()["shell-units"]["state"] == "ok", "shell-units: a unit whose program isn't installed isn't missed")
    broken("a second one", "shell-copies", "problem", ["77"], lambda x: x.answer("qs", ["list"], 0, x.instances(77, MAIN)))
    for what, text, pid in (("another config", None, MAIN), ("none", "No running instances.\n", 0), ("only one, by hand", "one", 0)):
        c = Case(tmp)
        text = text if text != "one" else c.instances(77)
        c.answer("qs", ["list"], 0, text or c.instances(MAIN, config="/other/shell.qml"))
        c.answer("systemctl", ["--user", "show", "-p", "MainPID"], 0, f"{pid}\n")
        check(c.run()["shell-copies"]["state"] == "ok", f"shell-copies: {what} is fine")
    broken("one missing", "packages", "problem", [PACKAGES[3]],
           lambda x: x.answer("pacman", ["-Q"], 0, "".join(f"{p} 1-1\n" for p in PACKAGES if p != PACKAGES[3]) + "qt6-base 6.10.0-1\n"))
    df = ["-B1", "--output=avail", "--"]
    broken("little left", "disk", "notice", ["/:4.5"], lambda x: x.answer("df", df + ["/"], 0, f"Avail\n{int(4.5 * GIB)}\n"))
    broken("nearly none", "disk", "problem", ["/:1.0", "/boot:0.1"], lambda x: (
        x.answer("df", df + ["/"], 0, f"Avail\n{GIB}\n"), x.answer("df", df + ["/boot"], 0, f"Avail\n{GIB // 11}\n")))
    broken("what btrfs counted", "disk-errors", "problem", ["corruption_errs:3"],
           lambda x: x.stats.write_text("write_errs 0\ncorruption_errs 3\n"))
    broken("another one is running", "kernel", "notice", ["6.9-old"], lambda x: x.answer("uname", ["-r"], 0, "6.9-old\n"))
    broken("files to merge, without the mirrors", "pacnew", "notice", ["/etc/pacman.conf.pacnew"],
           lambda x: x.answer("pacdiff", ["-o"], 0, "/etc/pacman.conf.pacnew\n/etc/pacman.d/a-mirrorlist.pacnew\n"))
    broken("from another version", "helpers", "notice", ["aur", "shutdown", "sudo"], lambda x: None, {"SC_HELPER": "outdated"})
    broken("a mistake in line 2, and no object", "settings-files", "problem", ["shell.json:2", "config.json"], lambda x: (
        (x.config / "caelestia/shell.json").write_text('{\n"a": ,}'), (x.config / "illogical-impulse/config.json").write_text("[]")),
        skips=["heavy-app"])  # (its switches are in config.json: one that can't be read means off)
    secret = "sk-" + "test0123456789"
    broken("errors, without the secret in them", "hyprland", "problem", ["line 3: api_key=<removed>"],
           lambda x: x.answer("hyprctl", ["-j", "configerrors"], 0, json.dumps([f"line 3: api_key={secret}", ""])))

    def portals_broken(x):
        x.answer("systemctl", ["--user", "is-enabled", "gnome-keyring-daemon.socket"], 1, "masked\n")
        x.answer("systemctl", ["--user", "is-failed"], 0, "failed\n")
        (x.root / "usr/share/xdg-desktop-portal/portals/gtk.portal").unlink()
    broken("masked, failed, nobody answers", "portals", "notice",
           ["gnome-keyring-daemon.socket:masked", "FileChooser:backend", "xdg-desktop-portal.service:failed"], portals_broken)
    broken("no list of them", "portals", "notice", ["hyprland-portals.conf:missing"],
           gone(lambda x: x.config / "xdg-desktop-portal/hyprland-portals.conf"))
    broken("one missing", "fonts", "notice", ["caveat"], lambda x: shutil.rmtree(x.root / "usr/local/share/fonts/caelestia4/caveat"))
    broken("it went back", "last-good", "notice", ["2026-02-03T04:05:06+01:00"], lambda x: None,
           {"SC_GUARD": "good=x version=good returned=2026-02-03T04:05:06+01:00 back=yes"})

    # Two crashes: one with Quickshell's folder and a core dump, one with a core dump alone; another program's isn't ours
    def crashed(x):
        now = int(time.time())
        report = x.write(x.home / ".cache/quickshell/crashes/a/report.txt", "===== Instance Information =====\nSignal: 11\n")
        os.utime(report, (now - 5000, now - 5000))
        rows = [("/usr/bin/qs", now - 4990), ("/usr/bin/qs", now - 90000), ("/usr/bin/other", now - 100)]
        x.answer("coredumpctl", ["list"], 0, json.dumps(
            [{"time": t * 1000000, "pid": 1, "uid": os.getuid(), "gid": 1, "sig": 11, "exe": e} for e, t in rows]))
        x.answer("hyprctl", ["monitors"], 0, "[]")
        crashed.at = now - 5000
    res = broken("two", "crashes", "notice", [], crashed)
    check(res["values"] == {"count": 2, "last": crashed.at, "total": 0}, "crashes: how many, and when the last one was", res["values"])

    # One heavy app at a time. The watcher: what systemd says of its unit. The fans' root part: its stamp, and what the
    # clone's setup tool says of it
    def watcher(state, sub):
        return lambda x: x.answer("systemctl", ASK_WATCHER, 0, f"ActiveState={state}\nSubState={sub}\n")
    # (one that ends by an error at every start never becomes "failed": the unit's 5 s between two starts are too slow for
    # systemd's limit, so it stays in the last two for good)
    for state, sub in (("inactive", "dead"), ("failed", "failed"), ("deactivating", "stop-post"), ("activating", "auto-restart"),
                       ("activating", "auto-restart-queued")):
        broken(f"the watcher is {state} ({sub})", "heavy-app", "problem", ["watcher:stopped"], watcher(state, sub))
    for state, sub in (("activating", "start"), ("reloading", "reload")):
        c = Case(tmp)
        watcher(state, sub)(c)
        check(c.run()["heavy-app"]["state"] == "ok", f"heavy-app: a watcher that is {state} ({sub}) is fine")
    broken("the fans' root part isn't set up", "heavy-app", "notice", ["fans:missing"], lambda x: x.stamp.unlink(), {"SC_FANS": "off"})
    broken("the fans' root part is of another version", "heavy-app", "notice", ["fans:old"], lambda x: None, {"SC_FANS": "outdated"})
    broken("neither is as it should be", "heavy-app", "problem", ["watcher:stopped", "fans:missing"],
           lambda x: (watcher("inactive", "dead")(x), x.stamp.unlink()), {"SC_FANS": "off"})

    def fans_off(x):
        x.heavy(True, False)
        x.stamp.unlink()
    c = Case(tmp)
    fans_off(c)
    c.env["SC_FANS"] = "off"
    check(c.run()["heavy-app"]["state"] == "ok" and not any("fans-full-setup.sh" in " ".join(l) for l in c.log()),
          "heavy-app: with the fans' switch off, their root part isn't looked for")
    c = Case(tmp)
    shutil.rmtree(c.clone)
    r = c.run()
    check(r["heavy-app"]["state"] == "ok", "heavy-app: without the clone the stamp says that the fans are set up", r["heavy-app"])
    c.stamp.unlink()
    check(c.run()["heavy-app"]["items"] == [{"key": "fans", "detail": "missing"}], "heavy-app: and no stamp, that they aren't")
    # Off, in every way the switch can be off: nothing is asked, also not with the fans' switch left on
    for what, change in (("its switch is off", lambda x: x.heavy(False, True)),
                         ("the switch isn't in the file", lambda x: x.write(x.config / "illogical-impulse/config.json", "{}")),
                         ("the switch isn't yes or no", lambda x: x.heavy("true", True)),
                         ("there is no settings file", lambda x: (x.config / "illogical-impulse/config.json").unlink())):
        c = Case(tmp)
        change(c)
        watcher("inactive", "dead")(c)
        c.stamp.unlink()
        got = {i: x["state"] for i, x in c.run().items() if x["state"] != "ok"}
        asked = [l for l in c.log() if WATCHER in l or "fans-full-setup.sh" in " ".join(l)]
        check(got == {"heavy-app": "skipped"} and not asked, f"heavy-app: {what}: nothing is said, and nothing asked", (got, asked))

    # ---- commands that are missing, fail or never answer
    def without(what, change, want):
        case = Case(tmp)
        change(case)
        got = {i: x["state"] for i, x in case.run().items() if x["state"] != "ok"}
        check(got == want, f"{what}: only {', '.join(want)}", got)

    def hangs(x):
        x.env["C4_CRASH_TIMEOUT"] = "5"  # (long enough for the stubs that do answer)
        x.answer("pacman", [], "hang")
        x.answer("systemctl", ["list-units"], "hang")
    without("two that never answer", hangs, {"system-units": "unknown", "rebuild": "unknown", "packages": "unknown"})
    without("no systemctl", gone(lambda x: x.bin / "systemctl"), {i: "unknown" for i in
            ("user-units", "system-units", "shell-units", "shell-copies", "portals", "heavy-app")})
    without("no pacdiff, btrfs, clone, guard", lambda x: (
        (x.bin / "pacdiff").unlink(), shutil.rmtree(x.root / "sys"), shutil.rmtree(x.clone), x.guard.unlink()),
        {i: "skipped" for i in ("disk-errors", "pacnew", "helpers", "last-good")})
    without("outside Hyprland", lambda x: x.env.pop("HYPRLAND_INSTANCE_SIGNATURE"), {"hyprland": "skipped"})
    without("answers in another form", lambda x: (
        x.answer("hyprctl", ["-j", "configerrors"], 0, "no errors"), x.answer("qs", ["list"], 0, '[{"pid": 1}]'),
        x.answer("df", [], 0, "x"), x.answer("systemctl", ["--user", "is-enabled", ALL_UNITS[0]], 1, "enabled\n"),
        x.answer("systemctl", ASK_WATCHER, 0, "")),
        {i: "unknown" for i in ("hyprland", "shell-copies", "disk", "shell-units", "heavy-app")})

    # ---- repairs
    def repaired(what, name, key, change, want, commands=None):
        """change breaks a case; then --repair name key ends with want (code, or (code, words on stderr)); the commands that
        change something are exactly these"""
        case = Case(tmp)
        change(case)
        p = case.command("--repair", name, key)
        code, words = want if isinstance(want, tuple) else (want, "")
        did = [l for l in case.log() if not any(l[:len(k)] == k for k in LOOKS)] if (case.dir / "log").exists() else []
        check(p.returncode == code and words in p.stderr and len(p.stderr.splitlines()) == bool(words) and not p.stdout
              and did == (commands or []), f"--repair {name}: {what}", (p.returncode, p.stderr, did))

    unit = "caelestia4-cliphist@text.service"
    user = ["systemctl", "--user"]

    def unit_failed(name, *answers):
        return lambda x: (x.answer("systemctl", ["--user", "list-units"], 0, failed(name)),
                          [x.answer("systemctl", ["--user", *a[0]], *a[1:]) for a in answers])
    def shows(*states):
        """What systemd says of a unit, one after the other: (ActiveState, SubState, NRestarts)"""
        return ["show", "-p", "ActiveState,SubState,NRestarts", "--", unit], 0, [
            "ActiveState={}\nSubState={}\nNRestarts={}\n".format(*s) for s in states]
    up, again = ("active", "running", 0), ("activating", "auto-restart", 0)
    fine = (["reset-failed"], 0), (["restart"], 0), shows(up)
    both = [[*user, "reset-failed", "--", unit], [*user, "restart", "--", unit]]
    repaired("a unit of the shell is started again", "user-units", unit, unit_failed(unit, *fine), 0, both)
    repaired("one that fails again", "user-units", unit, unit_failed(unit, fine[0], (["restart"], 1)), (1, "systemctl ended with 1"), both)

    # systemd's own tries: `restart` went well, and the unit is only failed some tries later. Nothing here waits for a time:
    # the case ends when the stub says "failed"
    def loops(x):
        x.env["C4_CHECK_STAYS"] = "60"
        unit_failed(unit, *fine[:2], shows(up, again, ("active", "running", 1), ("failed", "failed", 4)))(x)
    ended = (1, "it ended again right after its start")
    repaired("one that ends right after its start, until systemd gives up", "user-units", unit, loops, ended, both)
    repaired("one that systemd is still trying", "user-units", unit, unit_failed(unit, *fine[:2], shows(again)), ended, both)
    repaired("one that ended and is up for now", "user-units", unit, unit_failed(unit, *fine[:2], shows(("active", "running", 2))), ended, both)
    repaired("one that ended well by itself", "user-units", unit, unit_failed(unit, *fine[:2], shows(("inactive", "dead", 0))), 0, both)
    repaired("systemd doesn't say how it is", "user-units", unit, unit_failed(unit, *fine[:2], (["show"], 1)), (1, "can't be told whether"), both)
    repaired("one that runs by now", "user-units", unit, lambda x: None, 3)
    repaired("another program's", "user-units", "app@one.service", unit_failed("app@one.service", *fine), (1, "isn't one of the shell's"))
    repaired("a key like an option", "user-units", "--now", unit_failed(unit, *fine), 3)
    repaired("it can't be told", "user-units", unit, lambda x: x.answer("systemctl", ["--user", "list-units"], 1), (1, "can't be told"))
    repaired("nothing here for that", "disk", "/", lambda x: x.answer("df", df + ["/"], 0, "Avail\n5\n"), (1, "can't be repaired here"))

    def setup_script(text):
        return lambda x: (x.write(x.clone / "tools/uwsm-setup.sh", text), x.write(x.guard, "older"))
    repaired("the clone's script is run", "shell-units", "shell-guard.sh", setup_script("systemctl --user set-up-ran"), (1, "ended with 97"),
             [[*user, "set-up-ran"]])
    repaired("and done", "shell-units", "shell-guard.sh", setup_script("exit 0"), 0)
    repaired("its last line, without a secret", "shell-units", "shell-guard.sh",
             setup_script(f"echo one >&2; echo 'token={secret}' >&2; exit 1"), (1, "token=<removed>"))

    # A process of ours, to be ended or left alone; what /proc says of it is real but for its program's name
    def process(what, want, ends, exe="/usr/bin/quickshell (deleted)", main=MAIN, parent=1, listed=True):
        proc = subprocess.Popen([sys.executable, "-I", "-c", "print('up', flush=True); input()"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        proc.stdout.readline()

        def change(x):
            folder = x.root / f"proc/{proc.pid}"
            x.write(folder / "stat", f"{proc.pid} (a) b) S {parent} 1 1 0")
            (folder / "exe").symlink_to(exe)
            x.write(x.root / f"proc/{MAIN + 1}/stat", f"{MAIN + 1} (qs) S {MAIN} 1 1 0")
            pid = proc.pid if main == "own" else main
            x.answer("systemctl", ["--user", "show", "-p", "MainPID"], 0, f"{pid}\n")
            x.answer("qs", ["list"], 0, x.instances(MAIN, proc.pid) if listed else x.instances(MAIN, 99))
        repaired(what, "shell-copies", str(proc.pid), change, want)
        if not ends:
            check(proc.poll() is None, "and it goes on")
            proc.stdin.close()
        # (left alone, it ends by itself, as its input has ended)
        check(proc.wait(60) == (-15 if ends else 1), "it was ended, by TERM" if ends else "no signal came")
    process("a second shell", 0, True)
    process("the unit's own shell", 3, False, main="own")
    process("a child of the unit's shell", (1, "belongs to caelestia4-shell.service"), False, parent=MAIN + 1)
    process("a process of another program", (1, "isn't a shell of yours"), False, exe="/usr/bin/other")
    process("one that Quickshell doesn't name", 3, False, listed=False)

    # ---- what the page says after a repair: the adapter's own function, run in node
    adapter = (II / "modules/caelestia/adapters/SystemCheck.qml").read_text()
    code = "".join(re.search(rf"^    function {f}\(.*?^    \}}\n", adapter, re.S | re.M)[0] for f in ("bad", "outcome"))
    code = re.sub(r": (var|string|bool)\b", "", code)
    asked = [[[{"id": "fonts", "state": s, "items": [{"key": k, "detail": ""}] if k else []}], "fonts", "caveat"]
             for s, k in (("ok", ""), ("notice", "caveat"), ("notice", "pacifico"), ("unknown", ""), ("skipped", ""))] + [[[], "fonts", "caveat"]]
    p = subprocess.run(["node", "-e", f"{code}\nconsole.log({json.dumps(asked)}.map(a => outcome(...a)).join())"], capture_output=True, text=True)
    check(p.stdout.strip() == "fixed,still,fixed,unknown,fixed,unknown", "after a repair: fixed, still there, or it can't be told", p.stdout + p.stderr)

    # ---- the page's texts
    page = PAGE.read_text()
    block = re.search(r"property var texts: \(\{\n(.*?)\n        \}\)", page, re.S)[1]
    shown = re.findall(r'^            "([\w-]+)": \{\n +name: Tr\.tr\(".+"\),\n +title: Tr\.tr\(".+"\),\n +hint: Tr\.tr\(".+"\)\n', block, re.M)
    check(len(shown) == len(set(shown)) and set(shown) == ids, "the page has a name, a title and a hint for every check", set(shown) ^ ids)
    why = set(re.findall(r'^ +"(\w+)": Tr', re.search(r"const why = \{\n(.*?)\n        \};", page, re.S)[1], re.M))
    check(details - {""} == why, "and words for every reason the script gives", (details - {""}) ^ why)
    said = re.search(r"NexusActions\.toast\(\{\n(.*?)\n +\}\[outcome\]", page, re.S)[1]
    check(set(re.findall(r"^ +(\w+): Tr", said, re.M)) == {"fixed", "still", "gone", "unknown"}, "and for every way a repair can end")
    script = SCRIPT.read_text()
    offered = set(re.findall(r'case "([\w-]+)":', re.search(r"function run\(.*?SystemCheck\.repair\(", page, re.S)[0]))
    check(offered == set(re.findall(r'"([\w-]+)": \w+', re.search(r"^REPAIRS = \{(.*)\}$", script, re.M)[1])),
          "the page offers the script's own repairs, and no other as such", offered)
    names = set(re.findall(r'^ +"([\w ]+)": Tr', re.search(r"const known = \{\n(.*?)\n        \};", page, re.S)[1], re.M))
    check({"watcher"} <= names and re.search(r'id === "heavy-app" && item\.key === "fans"', page),
          "the page has words for the watcher and for the fans' root part", names)
    # What the watcher's absence means, and what starts it again, is no help when only the fans aren't set up
    hint = re.search(r"function hint\(.*?\n    \}\n", page, re.S)
    check(hint and re.search(r'id === "heavy-app" && !\w+\.items\.some\(\w+ => \w+\.key === "watcher"\)', hint[0]) and "Tr.tr(" in hint[0]
          and "subtext: root.hint(finding.modelData)" in page, "a finding about the fans alone has a hint of its own")
    check(re.search(r'case "heavy-app":\n +return nState\.navigate\("power"\);', page) and '"power"' in (
        II / "modules/caelestia/nexus/PageRegistry.qml").read_text(), "and leads to Power & idle, where the two switches are")
    check(re.search(r"\^\((caelestia4-\|xdg-desktop-portal)\)", page) and re.search(r'r"\((caelestia4-\|xdg-desktop-portal)\)', script),
          "and for the same units")
finally:
    shutil.rmtree(tmp, ignore_errors=True)

print("system-check tests: OK" if not fails else f"system-check tests: {fails} FAILED")
sys.exit(1 if fails else 0)
