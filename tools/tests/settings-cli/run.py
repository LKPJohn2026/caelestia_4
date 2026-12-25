#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/settings.py (the settings command for agents and scripts) and of
its catalogue (settings-catalogue.json, made by tools/nexus-coverage.py --emit-catalogue).

  python3 -I tools/tests/settings-cli/run.py

Runs the real script against the real catalogue with a fake HOME in a temporary directory: no shell is running, and
nothing outside that directory is read or written. Checked: list, describe, get, set and reset on both stores; every
refusal (protected keys, lock and idle among them, keys copied from a Caelestia key, options shown by another Nexus
row, h: and x: ids, types Nexus must edit, unknown ids, bad values); a settings file that cannot be read or written
back whole is refused in one line and left as it was; a write that fails half way (a file size limit) leaves the old file
whole and no backup; a read-only file is refused with no backup made; a TERM during a write waits for it, and a KILL
leaves a backup that the next refusal names; the night light hours take only HH:MM; --dry-run writes nothing; a write keeps the inode, the mode and a symlink; shell.json stays sparse; an
end-4 write that the shell puts back is written once more, then reported; secrets print as (hidden); the copy of
safety.js configKeyProblem in settings.py gives the same answer as the original (node; skipped without node, a
failure when CI=true); the catalogue is what the generator would write now, and the generator stops on a registry
entry it cannot read instead of leaving it out.
"""
import importlib.util
import json
import os
import resource
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ beside settings.py: that folder is copied to ~/.config on install
REPO = Path(__file__).resolve().parents[3]
II = REPO / "dots/.config/quickshell/ii"
SETTINGS = II / "scripts/caelestia4/settings.py"
CATALOGUE = II / "scripts/caelestia4/settings-catalogue.json"
SAFETY_JS = II / "services/ai/safety.js"
failures = []


def check(ok, what, detail=""):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what + (f": {detail}" if detail else ""))


class Home:
    """A fake home with its own settings files."""

    def __init__(self, root, name, script=SETTINGS, wait="0.05"):
        self.home = root / name
        self.shell = self.home / ".config/caelestia/shell.json"
        self.config = self.home / ".config/illogical-impulse/config.json"
        self.home.mkdir(parents=True)
        self.script = script
        self.env = {"HOME": str(self.home), "PATH": os.environ.get("PATH", ""), "LC_ALL": "C.UTF-8",
                    "CAELESTIA4_SETTINGS_WAIT": wait}

    def run(self, *args):
        p = subprocess.run([sys.executable, "-I", str(self.script), *args], env=self.env, text=True,
                           capture_output=True, timeout=60)
        return p.returncode, p.stdout, p.stderr

    def run_env(self, extra, *args):
        p = subprocess.run([sys.executable, "-I", str(self.script), *args], env={**self.env, **extra}, text=True,
                           capture_output=True, timeout=60)
        return p.returncode, p.stdout, p.stderr

    def run_limited(self, max_bytes, *args):
        """run, with no file this process writes allowed past max_bytes (RLIMIT_FSIZE: a write fails with EFBIG)."""
        def limit():
            resource.setrlimit(resource.RLIMIT_FSIZE, (max_bytes, max_bytes))
        p = subprocess.run([sys.executable, "-I", str(self.script), *args], env=self.env, text=True,
                           capture_output=True, timeout=60, preexec_fn=limit)
        return p.returncode, p.stdout, p.stderr

    def write_config(self, data, mode=0o600):
        self.config.parent.mkdir(parents=True, exist_ok=True)
        self.config.write_text(json.dumps(data, indent=4) + "\n")
        self.config.chmod(mode)


def nested(flat):
    out = {}
    for key, value in flat.items():
        node = out
        parts = key.split(".")
        for p in parts[:-1]:
            node = node.setdefault(p, {})
        node[parts[-1]] = value
    return out


def at(path, key):
    node = json.loads(path.read_text())
    for p in key.split("."):
        node = node[p]
    return node


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def generator_checks(root):
    """tools/nexus-coverage.py against a copy of the registry with one more entry in RegAbout.qml."""
    cov = load("c4_nexus_coverage", REPO / "tools/nexus-coverage.py")
    e4, (c, _) = cov.e4_options(), cov.c_options()
    real = cov.REGISTRY

    def with_entry(body):
        reg = root / "registry"
        shutil.rmtree(reg, ignore_errors=True)
        shutil.copytree(real, reg)
        about = reg / "RegAbout.qml"
        text = about.read_text()
        assert "entries: ({})" in text, "RegAbout.qml has entries now: use another file for this test"
        about.write_text(text.replace("entries: ({})", "entries: ({ " + body + " })"))
        cov.REGISTRY = reg
        try:
            return json.loads(cov.catalogue_text(e4, c)), ""
        except cov.CatalogueError as e:
            return None, str(e)
        finally:
            cov.REGISTRY = real

    out, err = with_entry('"x:test.good": { route: "about", title: Tr.markCtx("Good" + " one", "a context"), '
                          'keywords: [Tr.mark("k")], min: 2 * -3, options: [1, 2].map(n => ({ value: n, label: '
                          'Tr.mark("n") })), default: SomeSingleton.value ?? 3 }')
    good = next((e for e in (out or {}).get("entries", []) if e["id"] == "x:test.good"), {})
    check(good.get("title") == "Good one" and good.get("keywords") == ["k"] and good.get("min") == -6
          and good.get("options") == [{"value": 1, "label": "n"}, {"value": 2, "label": "n"}] and "default" not in good,
          "an entry it can read is in the catalogue: Tr.markCtx() as its English text, no default for a run-time one", err)
    for body, needle, what in (
            ('"x:test.bad": { route: "about", title: SomeSingleton.title }', "x:test.bad.title", "a run-time title"),
            ('"x:test.bad": { route: "about", title: Tr.mark(SomeSingleton.title) }', "string literal", "Tr.mark of a value"),
            ('"x:test.bad": { route: "about", title: Tr.mark("T"), type: "banana" }', "x:test.bad.type", "an unknown type"),
            ('"x:test.bad": { title: Tr.mark("T") }', "needs a route", "no route"),
            ('"x:test.bad": { route: "about", title: Tr.mark("T"), options: [1].filter(n => n) }', ".filter()",
             "a method it does not know"),
            ('"x:test.bad": { route: "about", title: Tr.mark("T"), validate: "(?<n>a)\\\\k<n>" }', "regexp",
             "a pattern Python reads differently"),
            ('"x:test.bad": { route: "about", title: `T ${1}` }', "RegAbout.qml", "a template string"),
            ('"x:test.bad": { route: "about", title: Tr.mark("T"), requires: { id: "c:no.such", value: true } }',
             "c:no.such", "a requirement that is no id"),
            ('"c:bar.persistent": { route: "about", title: Tr.mark("T") }', "declared twice", "an id declared twice"),
            ('"x:test.bad": SomeSingleton.flag ? { route: "about", title: Tr.mark("A"), type: "int", max: 5 } '
             ': { route: "about", title: Tr.mark("B"), max: 10 }', "x:test.bad: the entry depends on",
             "an entry that depends on the machine"),
            ('"x:test.bad": { route: "about", title: Tr.mark("T"), requires: SomeSingleton.flag ? { id: '
             '"c:bar.persistent", value: true } : { id: "c:bar.showOnHover", value: false } }', "x:test.bad.requires",
             "a field that depends on the machine"),
            ('"x:test.bad": { route: "about", title: Tr.mark("T"), min: 1 / 0 }', "/ 0", "a division by zero"),
            ('"x:test.bad": { route: "about", title: Tr.mark("T"), shownBy: "x:no.such" }', "x:no.such",
             "a shownBy that is no id")):
        try:
            out, err = with_entry(body)
        except Exception as e:  # anything but the generator's own one-line error
            out, err = None, f"{type(e).__name__}: {e}"
        check(out is None and needle in err, f"the generator stops on {what}", err or "it wrote a catalogue")
    out, err = with_entry('"x:test.good": { route: "about", title: Tr.mark("T"), advanced: ![], '
                          'shownBy: "c:bar.persistent" }')
    good = next((e for e in (out or {}).get("entries", []) if e["id"] == "x:test.good"), {})
    check(good.get("advanced") is False and good.get("shownBy") == "c:bar.persistent",
          "![] is false, as in JavaScript; shownBy is kept", err or json.dumps(good))


def main():
    cat = json.loads(CATALOGUE.read_text())
    entries = {e["id"]: e for e in cat["entries"]}
    settings = load("c4_settings", SETTINGS)
    # config.json as the shell writes it: every end-4 value (here, the defaults), plus keys Nexus has no row for
    e4_full = nested({e["key"]: e["default"] for e in entries.values() if e["store"] == "e4" and "default" in e})
    e4_full.setdefault("apps", {})["terminal"] = "kitty -1"
    e4_full.setdefault("time", {})["format"] = "hh:mm"

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)

        print("the catalogue")
        p = subprocess.run([sys.executable, "-I", str(REPO / "tools/nexus-coverage.py"), "--check-catalogue"],
                           text=True, capture_output=True, timeout=120)
        check(p.returncode == 0, "settings-catalogue.json is what --emit-catalogue would write", p.stdout + p.stderr)
        check(len(entries) > 500 and cat.get("version") == 1, "it has the registry's entries")
        check(all(e["id"] == f"{e['store']}:{e['key']}" and e.get("route") and e.get("title") for e in entries.values()),
              "every entry has an id, a store, a key, a route and a title")
        check([e["id"] for e in cat["entries"]] == sorted(entries), "entries are sorted by id, none twice")
        check(not any("Tr." in json.dumps(e) for e in entries.values()), "no Tr.mark() left in the text")
        check(all(m.startswith("e4:") and c in entries for m, c in cat["mirrored"].items()) and len(cat["mirrored"]) >= 5,
              "each copied end-4 key names a Caelestia id that has an entry")
        check(not (set(cat["mirrored"]) & set(entries)), "a copied end-4 key has no entry of its own")
        enum_ok = all(isinstance(o["value"], str) for e in entries.values()
                      if e["store"] == "c" and e.get("type") == "enum" for o in e.get("options", []))
        check(enum_ok, "Caelestia enum values are the names shell.json stores")
        check("x:network.ethernet" in entries, "an entry table behind a run-time condition is listed all the same")
        shown_by = {e["id"]: e["shownBy"] for e in entries.values() if "shownBy" in e}
        check(all(v in entries for v in shown_by.values())
              and shown_by.get("c:services.maxVolume") == "x:services.maxVolumePercent"      # from a Reg file
              and shown_by.get("e4:overview.scale") == "x:overview.scalePercent",            # from Registry.qml rowInfo
              "shownBy is carried from the Reg files and from Registry.qml's rowInfo, and names an entry")

        generator_checks(root)

        print("list, describe, get without any settings file")
        h = Home(root, "empty")
        rc, out, err = h.run("list")
        lines = out.splitlines()
        check(rc == 0 and len(lines) == len(entries) + 1, "list prints every option", f"{rc} {len(lines)} {err}")
        check(any(ln.startswith("c:bar.persistent ") and " bool " in ln and " true " in ln and "[panels/taskbar]" in ln
                  for ln in lines), "a line has id, type, value, title and page")
        rc, out, err = h.run("list", "--json")
        listed = json.loads(out) if rc == 0 else []
        check(rc == 0 and {x["id"] for x in listed} == set(entries)
              and all({"id", "type", "value", "title", "route"} <= set(x) for x in listed), "list --json is the same set")
        rc, out, err = h.run("list", "WI-FI RESCAN")
        check(rc == 0 and "c:nexus.networkRescanInterval" in out and len(out.splitlines()) < 10,
              "list TEXT filters, whatever the case")
        rc, out, err = h.run("list", "--changed")
        check(rc == 0 and "c:" not in out and "e4:" not in out, "list --changed is empty with no files")
        rc, out, err = h.run("get", "c:bar.persistent")
        check(rc == 0 and out.strip() == "true", "get gives the default of a key that is not in shell.json", out + err)
        rc, out, err = h.run("get", "e4:time.secondPrecision", "--json")
        check(rc == 0 and json.loads(out) == {"id": "e4:time.secondPrecision", "value": False, "source": "default"},
              "get --json says the value is the default", out + err)
        rc, out, err = h.run("describe", "c:dashboard.dragThreshold")
        check(rc == 0 and all(s in out for s in ("Drag threshold", "panels/dashboard", "int", "min 0", "max 200", "px",
                                                 "c:dashboard.enabled", "can set:   yes", "~/.config/caelestia/shell.json")),
              "describe shows the fields, the file with ~ and that it can be set", out + err)
        check(str(root) not in out, "describe does not print the home folder")
        rc, out, err = h.run("describe", "c:dashboard.dragThreshold", "--json")
        d = json.loads(out) if rc == 0 else {}
        check(d.get("settable") is True and d.get("max") == 200 and d.get("value") == d.get("default")
              and d.get("requires") == {"id": "c:dashboard.enabled", "value": True}, "describe --json has them too")
        rc, out, err = h.run("describe", "h:general:gaps_in")
        check(rc == 0 and "can set:   no" in out and "Super+I" in out and "hyprland/windows" in out,
              "describe says why an h: id cannot be set, and the page")

        print("the Caelestia store (shell.json)")
        rc, out, err = h.run("set", "c:bar.persistent", "false", "--dry-run")
        check(rc == 0 and "true -> false" in out and not h.shell.exists(), "--dry-run prints the change, writes no file",
              out + err)
        rc, out, err = h.run("set", "c:bar.persistent", "false")
        check(rc == 0 and "true -> false" in out and "applies now" in out, "set prints old -> new and when it applies",
              out + err)
        check(h.shell.exists() and json.loads(h.shell.read_text()) == {"bar": {"persistent": False}},
              "a missing shell.json is created with just that key")
        rc, out, err = h.run("get", "c:bar.persistent")
        check(out.strip() == "false", "get reads it back")
        rc, out, err = h.run("list", "--changed", "--json")
        check(rc == 0 and [x["id"] for x in json.loads(out)] == ["c:bar.persistent"], "list --changed has only it")
        h.shell.chmod(0o640)
        before = (h.shell.stat().st_ino, h.shell.read_bytes(), h.shell.stat().st_mtime_ns)
        rc, out, err = h.run("set", "c:bar.persistent", "off")
        check(rc == 0 and "nothing written" in out and before == (h.shell.stat().st_ino, h.shell.read_bytes(),
                                                                h.shell.stat().st_mtime_ns),
              "setting the value it has writes nothing", out + err)
        rc, out, err = h.run("set", "c:dashboard.dragThreshold", "40", "--dry-run")
        check(rc == 0 and before[1] == h.shell.read_bytes() and before[2] == h.shell.stat().st_mtime_ns,
              "--dry-run leaves an existing file alone")
        rc, out, err = h.run("set", "c:dashboard.dragThreshold", "40")
        st = h.shell.stat()
        check(rc == 0 and st.st_ino == before[0] and (st.st_mode & 0o777) == 0o640,
              "set writes in place: same inode, same mode", out + err)
        check(json.loads(h.shell.read_text()) == {"bar": {"persistent": False}, "dashboard": {"dragThreshold": 40}},
              "the file holds only what was set (sparse), the number as a number")
        rc, out, err = h.run("set", "c:services.weatherUnits", "kelvin")
        check(rc == 0 and at(h.shell, "services.weatherUnits") == "Kelvin", "an enum value is stored as the catalogue "
              "spells it", out + err)
        rc, out, err = h.run("set", "c:dashboard.showClockSeconds", "true")
        check(rc == 0 and "note:" not in out, "no note when the option it requires is on", out)
        h.run("set", "c:dashboard.enabled", "false")
        rc, out, err = h.run("set", "c:dashboard.showClockSeconds", "false")
        check(rc == 0 and "no effect until c:dashboard.enabled is true" in out, "a note when what it requires is off", out)
        rc, out, err = h.run("reset", "c:dashboard.dragThreshold", "--dry-run")
        check(rc == 0 and at(h.shell, "dashboard.dragThreshold") == 40, "reset --dry-run keeps the key")
        ino = h.shell.stat().st_ino
        h.run("reset", "c:dashboard.enabled")
        h.run("reset", "c:dashboard.showClockSeconds")
        rc, out, err = h.run("reset", "c:dashboard.dragThreshold")
        data = json.loads(h.shell.read_text())
        check(rc == 0 and "dashboard" not in data and data["bar"] == {"persistent": False} and h.shell.stat().st_ino == ino,
              "reset removes the key and the object it leaves empty, in place", out + err)
        rc, out, err = h.run("reset", "c:dashboard.dragThreshold")
        check(rc == 0 and "already at its default" in out, "reset of a key at its default writes nothing")
        target = root / "elsewhere.json"
        shutil.move(h.shell, target)
        h.shell.symlink_to(target)
        rc, out, err = h.run("set", "c:bar.persistent", "true")
        check(rc == 0 and h.shell.is_symlink() and at(target, "bar.persistent") is True,
              "a symlinked shell.json is written through the link", out + err)
        monitors = h.home / ".config/caelestia/monitors"
        check(not monitors.exists(), "no per-screen file is made")

        print("the end-4 store (config.json)")
        rc, out, err = h.run("set", "e4:time.secondPrecision", "true")
        check(rc == 1 and "has not created it yet" in err and not h.config.exists(),
              "set refuses when config.json is missing", out + err)
        h.write_config(e4_full)
        before = (h.config.stat().st_ino, h.config.read_bytes(), h.config.stat().st_mtime_ns)
        rc, out, err = h.run("set", "e4:time.secondPrecision", "true", "--dry-run")
        check(rc == 0 and "false -> true" in out and before == (h.config.stat().st_ino, h.config.read_bytes(),
                                                                 h.config.stat().st_mtime_ns),
              "--dry-run writes nothing", out + err)
        rc, out, err = h.run("set", "e4:time.secondPrecision", "true")
        st = h.config.stat()
        check(rc == 0 and "false -> true" in out and at(h.config, "time.secondPrecision") is True, "set writes the key",
              out + err)
        check(st.st_ino == before[0] and (st.st_mode & 0o777) == 0o600, "in place: same inode, same mode")
        now = json.loads(h.config.read_text())
        now["time"]["secondPrecision"] = False
        check(now == e4_full, "every other key of config.json is as it was")
        rc, out, err = h.run("list", "--changed")
        check(rc == 0 and "e4:time.secondPrecision" in out and "c:bar.persistent" not in out,
              "list --changed follows both files", out)
        rc, out, err = h.run("reset", "e4:time.secondPrecision")
        check(rc == 0 and "true -> false" in out and at(h.config, "time.secondPrecision") is False,
              "reset writes the catalogue's default", out + err)
        relogin = next(e for e in entries.values() if e["store"] == "e4" and e.get("applies") == "relogin"
                       and e.get("type") == "bool")
        rc, out, err = h.run("set", relogin["id"], json.dumps(not relogin["default"]))
        check(rc == 0 and "after logging in again" in out, "an option that needs a new login says so", out + err)
        real = next(e for e in entries.values() if e["store"] == "e4" and e.get("type") == "real" and "max" in e
                    and "min" in e and e["max"] - e["min"] >= 1 and not settings.config_key_problem(e["key"]))
        mid = e_mid = real["min"] + 0.5
        rc, out, err = h.run("set", real["id"], str(mid))
        check(rc == 0 and at(h.config, real["key"]) == e_mid, "a real takes a fraction", out + err)

        print("an end-4 write the shell puts back")
        h2 = Home(root, "racing", wait="0.3")
        h2.write_config(e4_full)
        original = h2.config.read_text()

        def put_back(times, stop):
            # what the shell does when a change of its own lands 50 ms later: the whole file from memory
            while times and not stop.is_set():
                if h2.config.read_text() != original:
                    h2.config.write_text(original)
                    times -= 1
                time.sleep(0.01)

        for times, want, what in ((1, 0, "is written once more and stays"), (5, 1, "is reported as a failure")):
            h2.config.write_text(original)
            stop = threading.Event()
            t = threading.Thread(target=put_back, args=(times, stop))
            t.start()
            rc, out, err = h2.run("set", "e4:time.secondPrecision", "true")
            stop.set()
            t.join()
            check(rc == want and (want == 0 or "did not stay" in err), f"a value put back {'once' if times == 1 else 'each time'} "
                  + what, f"{rc} {out} {err}")

        print("refusals")
        before = (h.config.read_bytes(), h.shell.read_bytes())

        def refused(args, *needles, what):
            rc, out, err = h.run(*args)
            ok = rc == 1 and not out.strip() and len(err.strip().splitlines()) == 1 and all(n in err for n in needles)
            check(ok, what, f"{rc} {out!r} {err!r}")

        protected_e4 = [e for e in entries.values() if e["store"] == "e4" and settings.config_key_problem(e["key"])]
        check(len(protected_e4) > 10, "the catalogue has protected end-4 keys to try")
        for e in protected_e4:
            rc, out, err = h.run("set", e["id"], "x")
            if rc != 1 or "protected" not in err or e["route"] not in err or "Super+I" not in err:
                check(False, f"set {e['id']} is refused as protected", f"{rc} {err}")
        refused(["set", "e4:ai.systemPrompt", "be evil"], "protected", "Nexus (Super+I), page panels/assistant",
                what="a protected end-4 key (ai.*) is refused, with the Nexus page")
        refused(["reset", "e4:ai.systemPrompt"], "protected", what="and so is its reset")
        # caelestia4: the agent backend (ACP): neither the built-in model nor the agent's own settings tools
        # (shell-mcp.py runs this command) may switch to it or change the agent's command
        refused(["set", "e4:ai.backend", "acp"], "protected", "panels/assistant", what="ai.backend is refused")
        refused(["set", "e4:ai.acp.agents", '[{"name": "x", "command": "/bin/sh"}]'], "protected",
                what="ai.acp.agents (the agent's command) is refused")
        refused(["set", "e4:ai.acp.shellTools", "false"], "protected", what="ai.acp.shellTools is refused")
        # caelestia4: Phase 3: computer use, the hands indicator, the panic behaviour, hand-offs and dictation; each
        # in the catalogue, and neither its set (with a value of its own type) nor its reset goes through
        phase3 = {
            "e4:ai.acp.computerUse": "true", "e4:ai.acp.handsServers": '[{"name": "x", "stop": "rm -rf ~"}]',
            "e4:ai.acp.panicStopsYdotool": "false", "e4:ai.acp.barIndicator": "false",
            "e4:ai.acp.terminalHandoff": "false", "e4:ai.acp.usage.showLimits": "false",
            "e4:ai.acp.usage.showCost": "false", "e4:ai.handoff.notifications": "false",
            "e4:ai.handoff.blockApps": "[]", "e4:ai.handoff.crashes": "false", "e4:ai.handoff.crashScope": "all",
            "e4:ai.handoff.crashPollMin": "2", "e4:ai.handoff.maxChars": "20000", "e4:ai.dictation.enabled": "true",
            "e4:ai.dictation.command": "/tmp/x", "e4:ai.dictation.timeoutSec": "600",
            "e4:ai.dictation.maxChars": "20000", "e4:ai.dictation.cancelOnClose": "false",
            "e4:ai.dictation.holdToTalk": "true",
        }
        missing = [i for i in phase3 if i not in entries]
        check(not missing, "the Phase 3 options are in the catalogue", str(missing))
        for i, v in phase3.items():
            refused(["set", i, v], "protected", "panels/assistant", what=f"{i} is refused")
            refused(["reset", i], "protected", what=f"and so is its reset ({i})")
        for prefix in settings.C_PROTECTED_KEYS:
            for e in entries.values():
                if e["store"] == "c" and (e["key"] == prefix or e["key"].startswith(prefix + ".")):
                    rc, out, err = h.run("set", e["id"], "true")
                    if rc != 1 or "protected" not in err:
                        check(False, f"set {e['id']} is refused as protected", f"{rc} {err}")
        refused(["set", "c:launcher.enableDangerousActions", "true"], "protected", "panels/launcher",
                what="a protected Caelestia key (launcher.enableDangerousActions) is refused")
        refused(["set", "c:utilities.vpn.enabled", "true"], "protected", what="a key under utilities.vpn is refused")
        check(settings.c_key_problem("general.idle.timeouts") == "protected key"
              and settings.c_key_problem("lock.recolourLogo") == "protected key"
              and settings.c_key_problem("paths.wallpaperDir") == "protected key"
              and settings.c_key_problem("bar.somePath") == "protected key"
              and settings.c_key_problem("bar.persistent") == ""
              and settings.c_key_problem("locker.x") == "", "the Caelestia rule: its prefixes and the leaf rule")
        for mirrored, source in sorted(cat["mirrored"].items()):
            for args in (["set", mirrored, "x"], ["reset", mirrored], ["get", mirrored]):
                rc, out, err = h.run(*args)
                if rc != 1 or source not in err:
                    check(False, f"{args[0]} {mirrored} names {source}", f"{rc} {err}")
        refused(["set", "e4:time.format", "h:mm"], "c:services.clockFormat",
                what="an end-4 key copied from a Caelestia key is refused and names that id")
        refused(["set", "h:general:gaps_in", "3"], "Hyprland option", "Super+I", what="an h: id is read-only")
        refused(["get", "h:general:gaps_in"], "cannot be read here", what="and cannot be read")
        refused(["set", "x:network.wifi", "true"], "Nexus", what="an x: id is read-only")
        for typ in ("list", "map", "path", "font", "colour"):
            e = next((e for e in entries.values() if e.get("type") == typ and e["store"] in ("c", "e4")
                      and not (settings.config_key_problem if e["store"] == "e4" else settings.c_key_problem)(e["key"])),
                     None)
            if e is None:
                continue
            rc, out, err = h.run("set", e["id"], "x")
            check(rc == 1 and f"type ({typ})" in err and e["route"] in err, f"a {typ} is refused: edited in Nexus", err)
        refused(["get", "c:bar.persistant"], "unknown id", "c:bar.persistent", what="an unknown id suggests close ones")
        refused(["set", "bar.persistent", "false"], "c:bar.persistent", what="an id without its store prefix too")
        refused(["set", "e4:apps.terminal", "foot"], "not offered", what="an option Nexus leaves out is refused")
        refused(["set", "c:bar.persistent", "maybe"], "not a bool", what="a bool that is not one")
        refused(["set", "c:dashboard.dragThreshold", "4.5"], "whole number", what="a fraction for an int")
        refused(["set", "c:dashboard.dragThreshold", "many"], "not a number", what="a word for an int")
        refused(["set", "c:dashboard.dragThreshold", "201"], "above the maximum 200", what="a number above the maximum")
        refused(["set", "c:dashboard.dragThreshold", "--", "-1"], "below the minimum 0", what="a number below the minimum")
        refused(["set", real["id"], "nan"], "not a number", what="nan for a real")
        refused(["set", "c:services.weatherUnits", "Rankine"], "not one of", "Kelvin", what="a value an enum does not have")
        pattern = next(e for e in entries.values() if e["store"] == "c" and e.get("type") == "string"
                       and e.get("validate") == "^[a-z0-9_]+$")
        refused(["set", pattern["id"], "Not An Icon"], "does not match", what="a string its pattern does not allow")
        rc, out, err = h.run("set", pattern["id"], "door_open")
        check(rc == 0 and at(target, pattern["key"]) == "door_open", "and one it allows is set", out + err)
        h.run("reset", pattern["id"])
        # caelestia4: the night light hours are 24-hour HH:MM (TimeRangeRow's format); Hyprsunset reads "7pm" as NaN
        for sid in ("e4:light.night.from", "e4:light.night.to"):
            check(entries[sid].get("validate") == "^([01][0-9]|2[0-3]):[0-5][0-9]$",
                  f"{sid} has the HH:MM pattern in the catalogue")
            for bad in ("7pm", "7:00", "24:00", "19:60", "19:00 ", "1900", ""):
                refused(["set", sid, bad], sid, "does not match", what=f"{sid} refuses {bad!r}")
            rc, out, err = h.run("set", sid, "19:00")
            check(rc == 0 and at(h.config, entries[sid]["key"]) == "19:00", f"{sid} takes 19:00", out + err)
            h.run("reset", sid)
        text = next(e for e in entries.values() if e["store"] == "e4" and e.get("type") == "string"
                    and "validate" not in e and not e.get("options") and not settings.config_key_problem(e["key"]))
        refused(["set", text["id"], "a\nb"], "control character", what="a string with a newline")
        rc, out, err = h.run("set", text["id"], "true")
        check(rc == 0 and at(h.config, text["key"]) == "true", "a string that reads like a bool stays a string",
              out + err)
        h.run("reset", text["id"])
        # lock, idle, suspend and volume protection: safeguards, protected by the rule shared with the assistant
        for sid, value in (("e4:caelestia.idle.lockMinutes", "0"), ("e4:caelestia.idle.lockBeforeSleep", "false"),
                           ("e4:caelestia.idle.suspendMinutes", "0"), ("e4:lock.launchOnStartup", "false"),
                           ("e4:lock.useHyprlock", "true"), ("e4:battery.automaticSuspend", "false"),
                           ("e4:battery.suspend", "1"), ("e4:audio.protection.enable", "false")):
            refused(["set", sid, value], "protected", "Super+I", entries[sid]["route"],
                    what=f"{sid} is refused as protected")
            refused(["reset", sid], "protected", what="and its reset")
        rc, out, err = h.run("get", "e4:caelestia.idle.lockMinutes")
        check(rc == 0 and out.strip() == json.dumps(entries["e4:caelestia.idle.lockMinutes"]["default"]),
              "a protected option can still be read", out + err)
        rc, out, err = h.run("set", "e4:battery.low", str(entries["e4:battery.low"]["default"] + 1), "--dry-run")
        check(rc == 0, "a key beside a protected one (battery.low) is not protected", out + err)
        # an option whose Nexus row is another entry: that row's range and pattern are not in the catalogue
        for sid, value in (("c:services.maxVolume", "100000"), ("c:services.audioIncrement", "0.5"),
                           ("c:launcher.actionPrefix", ""), ("e4:overview.scale", "9")):
            route = entries[sid]["route"]
            refused(["set", sid, value], "its Nexus row", entries[sid]["shownBy"], "limits this command does not know",
                    f"Nexus (Super+I), page {route}", what=f"set {sid} is refused: shown by another row")
            refused(["reset", sid], "its Nexus row", f"page {route}", what="and its reset")
            rc, out, err = h.run("get", sid)
            rc2, out2, err2 = h.run("describe", sid)
            check(rc == 0 and out.strip() and rc2 == 0 and "can set:   no" in out2 and entries[sid]["shownBy"] in out2,
                  "get and describe still work for it", out + err + out2 + err2)
        rc, out, err = h.run("describe", "c:services.maxVolume", "--json")
        d = json.loads(out) if rc == 0 else {}
        check(d.get("settable") is False and d.get("shownBy") == "x:services.maxVolumePercent" and "limits" in
              (d.get("reason") or ""), "describe --json says so too")
        refused(["set", real["id"], "inf"], "not a number", what="inf for a real")
        refused(["set", real["id"], "1e999"], "not a number", what="a real too large to be finite")
        refused(["set", text["id"], b"caf\xff"], "not valid UTF-8", what="a string that is not UTF-8")
        refused(["set", "c:services.defaultPlayer", b"x\xffy"], "not valid UTF-8", what="and on the Caelestia store")
        refused(["get", "c:bar.persistent\n"], "unknown id", "c:bar.persistent", "\\n",
                what="an unknown id with a newline is one line")
        refused(["get", b"c:bar.\xff"], "unknown id", what="and one that is not UTF-8")
        refused(["set", "c:lock.x\ny", "1"], "not offered", "\\n", what="and an option Nexus leaves out, with a newline")
        check((h.config.read_bytes(), h.shell.read_bytes()) == before, "no refusal wrote anything")
        h.config.write_text("{ not json")
        refused(["get", "e4:time.secondPrecision"], "not valid JSON", what="a broken config.json is reported, not read")
        refused(["set", "e4:time.secondPrecision", "true"], "not valid JSON", what="and not written over")
        check(h.config.read_text() == "{ not json", "it is left as it was")
        # files that cannot be read, or read but not written back whole: one line, and the file is not emptied
        shell_was = h.shell.read_bytes()
        surrogate = b'{"time": {"secondPrecision": false}, "bar": {"persistent": false}, "x": {"y": "hi \\ud83d"}}'
        for raw, needle, what in (
                (b'{"time": {"secondPrecision": false}, "bar": {"persistent": false}, "x": "\xff"}', "not UTF-8",
                 "that is not UTF-8"),
                (b'{"time": {"secondPrecision": NaN}, "bar": {"persistent": Infinity}}', "not a JSON value",
                 "that holds NaN")):
            for path, sid in ((h.config, "e4:time.secondPrecision"), (h.shell, "c:bar.persistent")):
                path.write_bytes(raw)
                for args in (["get", sid], ["set", sid, "true"], ["list", "--changed"]):
                    refused(args, "not valid JSON", needle, "fix the file first",
                            what=f"{args[0]} with a {path.name} {what} is one refusal")
                check(path.read_bytes() == raw, "and the file is left as it was")
                path.write_bytes(shell_was if path == h.shell else b"{}")
        # Nesting past what this Python's parser takes. Where it does parse (the limit differs between versions),
        # the file is a list and not an object: one refusal either way, never a traceback
        deep = b"[" * 100000 + b"]" * 100000
        for path, sid in ((h.config, "e4:time.secondPrecision"), (h.shell, "c:bar.persistent")):
            path.write_bytes(deep)
            for args in (["get", sid], ["set", sid, "true"], ["list", "--changed"]):
                refused(args, "fix the file first", what=f"{args[0]} with a {path.name} nested too deeply is one refusal")
            check(path.read_bytes() == deep, "and the file is left as it was")
            path.write_bytes(shell_was if path == h.shell else b"{}")
        for path, sid in ((h.config, "e4:time.secondPrecision"), (h.shell, "c:bar.persistent")):
            path.write_bytes(surrogate)
            rc, out, err = h.run("get", sid)
            check(rc == 0 and out.strip() == "false", f"{path.name} with half of a \\ud pair can be read", out + err)
            refused(["set", sid, "true"], "cannot write", "fix the file first",
                    what="a set that could not write it back whole is refused")
            check(path.read_bytes() == surrogate, "and the file is not emptied")
            rc, out, err = h.run("list", "--json")
            check(rc == 0 and not err and len(json.loads(out)) == len(entries), "list still prints", err[-200:])
        h.shell.write_bytes(shell_was)
        h.write_config(e4_full)

        # caelestia4: a write that fails half way (here a file size limit, as a full disk or a quota would) leaves
        # the old file whole, in place, and no backup behind; the old code emptied the file first and left it cut
        print("a write that fails")
        w = Home(root, "full")
        w.shell.parent.mkdir(parents=True)
        w.shell.write_text(json.dumps({"zz": "x" * 3000}, indent=4) + "\n")
        w.shell.chmod(0o640)
        old = (w.shell.stat().st_ino, w.shell.read_bytes())
        for limit, what in ((len(old[1]) + 8, "the new bytes do not fit"), (512, "not even the backup fits")):
            rc, out, err = w.run_limited(limit, "set", "c:bar.persistent", "false")
            check(rc == 1 and not out.strip() and len(err.strip().splitlines()) == 1 and "cannot write" in err
                  and "left as it was" in err, f"{what}: set is refused in one line", f"{rc} {out!r} {err!r}")
            st = w.shell.stat()
            check((st.st_ino, w.shell.read_bytes()) == old and (st.st_mode & 0o777) == 0o640,
                  f"{what}: shell.json is whole, in place, with its mode")
            check(sorted(p.name for p in w.shell.parent.iterdir()) == ["shell.json"],
                  f"{what}: no backup or temporary file is left", str(list(w.shell.parent.iterdir())))
        rc, out, err = w.run("set", "c:bar.persistent", "false")
        check(rc == 0 and at(w.shell, "bar.persistent") is False and at(w.shell, "zz") == "x" * 3000
              and w.shell.stat().st_ino == old[0], "without the limit the same set is written in place", out + err)
        check(sorted(p.name for p in w.shell.parent.iterdir()) == ["shell.json"], "and its backup is removed")
        rc, out, err = w.run("set", "c:bar.persistent", "true")
        check(rc == 0 and w.shell.read_bytes().endswith(b"}\n") and json.loads(w.shell.read_text())["bar"]
              == {"persistent": True}, "a shorter file is cut to its new length", out + err)
        w.shell.unlink()
        rc, out, err = w.run_limited(16, "set", "c:bar.persistent", "false")
        check(rc == 1 and "cannot write" in err and not w.shell.exists()
              and not list(w.shell.parent.iterdir()), "a new shell.json that does not fit is not left half made", err)

        # caelestia4: a shell.json that can't be opened for writing (mode 0444) is refused in one line, unchanged, and
        # no backup is made for it (one used to be left at each try, with a message that the put-back failed)
        w.shell.write_text(json.dumps({"zz": "x" * 3000}, indent=4) + "\n")
        w.shell.chmod(0o444)
        before = w.shell.read_bytes()
        for _ in range(2):
            rc, out, err = w.run("set", "c:bar.persistent", "false")
            check(rc == 1 and len(err.strip().splitlines()) == 1 and "cannot write" in err and "left as it was" in err
                  and "could not be put back" not in err, "a read-only shell.json: refused in one line, left as it was",
                  f"{rc} {err!r}")
        check(w.shell.read_bytes() == before and sorted(p.name for p in w.shell.parent.iterdir()) == ["shell.json"],
              "a read-only shell.json: unchanged, and no backup left", str(list(w.shell.parent.iterdir())))
        w.shell.chmod(0o640)

        # caelestia4: a signal between the new bytes and the cut to their length (the new file is shorter, so the
        # old file's tail is still there then). The script is run by a wrapper whose file objects send the signal
        # to their own process at truncate(): TERM (Stop, the time limit) waits until the file is whole and written;
        # a KILL leaves new bytes and old ones, and the next command names the backup that holds the old file
        print("a write stopped half way")
        wrapper = root / "stop-at-truncate.py"
        wrapper.write_text(
            "import importlib.util, os, sys\n"
            "sys.dont_write_bytecode = True\n"
            "script, sig = sys.argv[1], int(sys.argv[2])\n"
            "spec = importlib.util.spec_from_file_location('settings_under_test', script)\n"
            "m = importlib.util.module_from_spec(spec)\n"
            "spec.loader.exec_module(m)\n"
            "real_open = open\n"
            "class Stop:\n"
            "    def __init__(s, f): s.f = f\n"
            "    def __getattr__(s, n): return getattr(s.f, n)\n"
            "    def __enter__(s): return s\n"
            "    def __exit__(s, *a): return s.f.__exit__(*a)\n"
            "    def truncate(s, *a):\n"
            "        os.kill(os.getpid(), sig)\n"
            "        return s.f.truncate(*a)\n"
            "def stopping_open(file, mode='r', *a, **k):\n"
            "    f = real_open(file, mode, *a, **k)\n"
            "    return Stop(f) if '+' in mode else f\n"
            "m.open = stopping_open\n"
            "sys.exit(m.main(sys.argv[3:]))\n")
        long_old = (json.dumps({"zz": "x" * 3000, "bar": {"persistent": True}}, indent=12) + "\n").encode()

        def stopped(sig):
            w.shell.write_bytes(long_old)
            p = subprocess.run([sys.executable, "-I", "-B", str(wrapper), str(w.script), str(int(sig)),
                                "set", "c:bar.persistent", "false"], env=w.env, text=True, capture_output=True,
                               timeout=60)
            return p.returncode, p.stderr

        rc, err = stopped(signal.SIGTERM)
        files = sorted(p.name for p in w.shell.parent.iterdir())
        try:
            now = json.loads(w.shell.read_text())
        except ValueError:
            now = None  # new bytes and old ones: the TERM ended the write half way
        check(rc == -signal.SIGTERM and now == {"zz": "x" * 3000, "bar": {"persistent": False}}
              and files == ["shell.json"], "a TERM during the write: the file is written whole first, no backup left",
              f"{rc} {err!r} {files}")
        rc, err = stopped(signal.SIGKILL)
        baks = [p for p in w.shell.parent.iterdir() if p.name.startswith(".shell.json.") and p.name.endswith(".bak")]
        check(rc == -signal.SIGKILL and len(baks) == 1 and baks[0].read_bytes() == long_old,
              "a KILL during the write: the backup holds the old file", f"{rc} {err!r} {baks}")
        rc, out, err = w.run("get", "c:bar.persistent")
        check(rc == 1 and len(err.strip().splitlines()) == 1 and "not valid JSON" in err
              and baks and ("~/.config/caelestia/" + baks[0].name) in err,
              "and the next command's refusal names that backup", err)
        for p in baks:
            p.unlink()
        rc, out, err = w.run("get", "c:bar.persistent")
        check(rc == 1 and "not valid JSON" in err and ".bak" not in err, "with no backup, the refusal names none", err)
        w.shell.write_bytes(long_old)

        print("output")
        r, w = os.pipe()
        os.close(r)  # the reader has left before the first line (`settings.py list | head` after head ends)
        p = subprocess.run([sys.executable, "-I", str(SETTINGS), "list"], env=h.env, stdout=w, stderr=subprocess.PIPE,
                           text=True, timeout=60)
        os.close(w)
        check(p.returncode == 0 and not p.stderr, "a reader that left ends list quietly", f"{p.returncode} {p.stderr}")
        alone = h.home / "inst"
        alone.mkdir()
        shutil.copy(SETTINGS, alone / "settings.py")
        p = subprocess.run([sys.executable, "-I", str(alone / "settings.py"), "list"], env=h.env, text=True,
                           capture_output=True, timeout=60)
        rc, err = p.returncode, p.stderr
        check(rc == 1 and "~/inst/settings-catalogue.json" in err and len(err.strip().splitlines()) == 1
              and err.count("settings-catalogue.json") == 1 and str(root) not in err,
              "a missing catalogue is one line that names the file once", err)

        print("usage")
        for args in ([], ["frobnicate"], ["set", "c:bar.persistent"], ["get"], ["list", "--nope"]):
            rc, out, err = h.run(*args)
            check(rc == 2 and "usage" in err, f"exit 2 for: settings.py {' '.join(args)}".rstrip(), f"{rc} {err}")
        for args in (["--help"], ["list", "--help"], ["describe", "--help"], ["get", "--help"], ["set", "--help"],
                     ["reset", "--help"]):
            rc, out, err = h.run(*args)
            check(rc == 0 and "exit codes" in out and "shell.json" in out and "refused" in out,
                  f"{' '.join(args)} explains the ids, the refusals and the exit codes")
        xdg = Home(root, "xdg")
        xdg.env["XDG_CONFIG_HOME"] = str(root / "xdgconf")
        rc, out, err = xdg.run("set", "c:bar.persistent", "false")
        check(rc == 0 and (root / "xdgconf/caelestia/shell.json").exists() and not (xdg.home / ".config").exists(),
              "XDG_CONFIG_HOME is honoured", out + err)

        print("a catalogue with cases the real one does not have")
        tree = root / "tree"
        tree.mkdir()
        shutil.copy(SETTINGS, tree / "settings.py")
        extra = [
            {"id": "c:test.alpha", "store": "c", "key": "test.alpha", "route": "test", "title": "Alpha", "type": "bool",
             "default": False, "mirrors": ["c:test.beta", "e4:test.gamma", "c:paths.mirrorDir", "c:test.shown"]},
            {"id": "c:test.beta", "store": "c", "key": "test.beta", "route": "test", "title": "Beta", "type": "bool",
             "default": False},
            {"id": "c:paths.mirrorDir", "store": "c", "key": "paths.mirrorDir", "route": "test", "title": "Dir",
             "type": "bool"},
            {"id": "c:test.kind", "store": "c", "key": "test.kind", "route": "test", "title": "Kind", "type": "enum"},
            {"id": "c:test.nodefault", "store": "c", "key": "test.nodefault", "route": "test", "title": "No default",
             "type": "int", "min": 1, "max": 9},
            {"id": "c:test.free", "store": "c", "key": "test.free", "route": "test", "title": "Free", "type": "int"},
            {"id": "c:test.shown", "store": "c", "key": "test.shown", "route": "test", "title": "Shown", "type": "bool",
             "default": False, "shownBy": "x:network.wifi"},
            {"id": "e4:test.apiToken", "store": "e4", "key": "test.apiToken", "route": "test", "title": "Token",
             "type": "string", "default": ""},
            {"id": "e4:test.size", "store": "e4", "key": "test.size", "route": "test", "title": "Size", "type": "real",
             "min": 0.25, "max": 3, "default": 0, "options": [{"value": -1, "label": "Automatic"}]},
        ]
        doctored = dict(cat, entries=cat["entries"] + extra)
        (tree / "settings-catalogue.json").write_text(json.dumps(doctored))
        d = Home(root, "doctored", script=tree / "settings.py")
        full = json.loads(json.dumps(e4_full))
        full["test"] = {"apiToken": "s3cr3t-value", "size": 1}
        d.write_config(full)
        rc, out, err = d.run("set", "c:test.alpha", "true")
        data = json.loads(d.shell.read_text())
        check(rc == 0 and data == {"test": {"alpha": True, "beta": True}} and "also set c:test.beta" in out,
              "a row's mirrors in shell.json are written with it; a protected or end-4 one, or one shown by another "
              "row, is not", out + err)
        rc, out, err = d.run("reset", "c:test.alpha")
        check(rc == 0 and json.loads(d.shell.read_text()) == {}, "and reset with it", out + err)
        rc, out, err = d.run("set", "c:test.kind", "x")
        check(rc == 1 and "no list of its values" in err, "an enum with no value list is refused", err)
        rc, out, err = d.run("get", "c:test.nodefault")
        check(rc == 0 and out.strip() == "null" and "default is not in the catalogue" in err,
              "get of an unset key with no known default prints null and says so", out + err)
        rc, out, err = d.run("set", "c:test.nodefault", "3")
        check(rc == 0 and "(default) -> 3" in out and at(d.shell, "test.nodefault") == 3, "and it can be set", out + err)
        safe = 2 ** 53 - 1
        for value in (str(safe + 1), str(-safe - 1), "9" * 30):
            rc, out, err = d.run("set", "c:test.free", "--", value)
            check(rc == 1 and "stored exactly" in err and len(err.strip().splitlines()) == 1,
                  f"an int past 2^53 is refused ({value[:20]})", out + err)
        check("free" not in json.loads(d.shell.read_text())["test"], "and not written")
        for value in (str(-safe), str(2 ** 31), str(-2 ** 31 - 1)):
            rc, out, err = d.run("set", "c:test.free", "--", value)
            check(rc == 1 and "whole-number option" in err and len(err.strip().splitlines()) == 1,
                  f"an int past 32 bits is refused ({value})", out + err)
        check("free" not in json.loads(d.shell.read_text())["test"], "and not written")
        rc, out, err = d.run("set", "c:test.free", "--", str(-2 ** 31))
        check(rc == 0 and at(d.shell, "test.free") == -2 ** 31, "the smallest 32-bit int is allowed", out + err)
        rc, out, err = Home(root, "relxdg").run_env({"XDG_CONFIG_HOME": "rel/config"}, "get", "c:bar.persistent")
        check(rc == 0, "an XDG_CONFIG_HOME that is not absolute is ignored", out + err)
        for args in (["get", "e4:test.apiToken"], ["get", "e4:test.apiToken", "--json"], ["describe", "e4:test.apiToken"],
                     ["describe", "e4:test.apiToken", "--json"], ["list", "apiToken"], ["list", "--json", "apiToken"],
                     ["set", "e4:test.apiToken", "n3w-value", "--dry-run"], ["set", "e4:test.apiToken", "n3w-value"],
                     ["reset", "e4:test.apiToken", "--dry-run"]):
            rc, out, err = d.run(*args)
            check(rc == 0 and "(hidden)" in out and "s3cr3t" not in out + err and "n3w-value" not in out + err,
                  f"a value that looks like a secret prints as (hidden): {' '.join(args[:2])}"
                  + (" --json" if "--json" in args else "") + (" --dry-run" if "--dry-run" in args else ""), out + err)
        check(at(d.config, "test.apiToken") == "n3w-value", "it was written all the same")
        rc, out, err = d.run("set", "e4:test.size", "--", "-1")
        check(rc == 0 and at(d.config, "test.size") == -1, "a named value outside min/max is allowed", out + err)
        rc, out, err = d.run("set", "e4:test.size", "0")
        check(rc == 0 and at(d.config, "test.size") == 0, "and so is the default", out + err)
        rc, out, err = d.run("set", "e4:test.size", "0.1")
        check(rc == 1 and "below the minimum" in err, "any other value outside them is not", out + err)

        print("the copy of safety.js configKeyProblem")
        hostile = [
            "", ".", "..", "a..b", ".a", "a.", "a b", "a-b", "a.b\n", "a\n.b", " apps", "apps ", "1a", "a.1b", "a.b1", "_a._b",
            "__proto__", "a.__proto__", "constructor", "a.constructor.b", "prototype", "a.prototype", "Prototype",
            "apps", "apps.terminal", "appsx", "appsx.terminal", "xapps", "Apps", "ai", "ai.model", "aix", "policies.ai",
            "search.prefix.shellCommand", "networking.userAgent", "overlay.floatingImage", "overlay.floatingImage.scale",
            "overlay.floatingImagex", "lock.security", "lock.security.unlockKeyring", "lock.securityx", "lock.blur.radius",
            "profile", "language.translator.engine", "language.ui", "caelestia.randomWallpaper.interval",
            "caelestia.games", "caelestia.games.keepAwake", "caelestia.gamesx", "caelestia.session.holdToConfirm",
            "caelestia.backgroundMute.enable", "background.wallpaperPath", "background.wallpaperPathx",
            "background.thumbnailPath", "background.lockWall", "background.lockWallx",
            "x.path", "x.Path", "x.PATH", "x.xpath", "x.xPath", "x.Xpath", "x.pathx", "x.savePath", "x.save_path", "x._path",
            "x.9path", "path", "path.x", "x.dir", "x.Dir", "x.DIR", "x.outDir", "x.outdir", "x.folder", "x.Folder", "x.url",
            "x.Url", "x.URL", "x.curl", "x.cURL", "x.baseURL", "x.URLx", "x.uri", "x.Uri", "x.URI", "x.imageSource",
            "x.myimageSource", "x.ImageSource", "x.imagesource", "x.command", "x.Command", "x.subcommand", "x.cmd",
            "x.Cmd", "x.exec", "x.Exec", "x.execute", "x.script", "x.Script", "x.program", "x.Program", "x.endpoint",
            "x.Endpoint", "x.userAgent", "x.UserAgent", "x.xuserAgent", "x.useragent", "x.enable", "x.commands",
            "é.path", "x.pathé", "x.épath", "x.path\u0000", "x.Kurl", "a.b.c.d.e.f.g", "a" * 300, "x." + "url" * 50,
            None, 5, True, False, 0, "null", "undefined", "true",
        ]
        keys = sorted({e["key"] for e in entries.values()}) + hostile
        ours = [settings.config_key_problem(k) for k in keys]
        check(ours[len(keys) - len(hostile)] == "empty key" and "protected key" in ours and "invalid key" in ours
              and ours.count("") > 200, "the copy gives all four answers over the catalogue ids and hostile keys")
        node = shutil.which("node")
        if not node:
            if os.environ.get("CI") == "true":
                check(False, "node is installed (CI=true)")
            else:
                print("  skip: node is not installed, safety.js itself was not run")
        else:
            js = ("const fs = require('fs');"
                  "const src = fs.readFileSync(process.argv[1], 'utf8').replace(/^\\s*\\.pragma library\\s*$/m, '');"
                  "const S = new Function(src + '\\nreturn { configKeyProblem };')();"
                  "const keys = JSON.parse(fs.readFileSync(0, 'utf8'));"
                  "process.stdout.write(JSON.stringify(keys.map(k => S.configKeyProblem(k))));")
            p = subprocess.run([node, "-e", js, str(SAFETY_JS)], input=json.dumps(keys), text=True, capture_output=True,
                               timeout=60)
            theirs = json.loads(p.stdout) if p.returncode == 0 else []
            check(p.returncode == 0 and len(theirs) == len(keys), "node runs safety.js configKeyProblem", p.stderr[-300:])
            differ = [f"{k!r}: here {a!r}, safety.js {b!r}" for k, a, b in zip(keys, ours, theirs) if a != b]
            check(not differ, f"settings.py and safety.js agree on all {len(keys)} keys", "; ".join(differ[:5]))

    if failures:
        print(f"\n{len(failures)} check(s) failed:")
        for f in failures:
            print("  FAIL " + f)
        print("settings-cli tests: FAILED")
        sys.exit(1)
    print("settings-cli tests: OK")


if __name__ == "__main__":
    main()
