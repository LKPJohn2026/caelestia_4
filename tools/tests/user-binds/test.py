#!/usr/bin/env python3
"""caelestia4: the cases of run.sh. Each one is a user's custom/keybinds.lua (and what Nexus changed) and what must run on
the keys; and each time Nexus's list, and its marks, must agree with what runs."""
import json
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
SCRIPT = os.path.join(ROOT, "dots/.config/quickshell/ii/scripts/caelestia4/nexus-keybinds.py")
T = sys.argv[1]
HOME = os.path.join(T, "home")
HYPR = os.path.join(HOME, ".config/hypr")
ENV = {"PATH": os.environ["PATH"], "HOME": HOME, "LANG": "C.UTF-8"}
fails = 0


def check(ok, what, more=""):
    global fails
    print(("ok: " if ok else "FAIL: ") + what + ("" if ok or not more else f": {more}"))
    fails += not ok


def nexus(*args):
    r = subprocess.run([sys.executable, "-I", SCRIPT, "--hypr", HYPR, *args], env=ENV, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    return r.stdout


def norm(keys):
    """One spelling of a combination, made here on its own: modifiers sorted, all lower case"""
    parts = [p.strip().lower() for p in keys.split("+")]
    alias = {"control": "ctrl", "win": "super", "mod4": "super", "mod1": "alt"}
    return "+".join(sorted(alias.get(p, p) for p in parts[:-1]) + parts[-1:])


def load(user="", changes=(), files=None):
    """The config with this user's file: (what is bound, the mistakes, Nexus's list)"""
    shutil.rmtree(HOME, ignore_errors=True)
    os.makedirs(os.path.dirname(HYPR))
    shutil.copytree(os.path.join(ROOT, "dots/.config/hypr"), HYPR)
    for name, text in {"custom/keybinds.lua": user, **(files or {})}.items():
        with open(os.path.join(HYPR, name), "w", encoding="utf-8") as f:
            f.write(text)
    for args in changes:
        nexus(*args)
    r = subprocess.run(["lua", os.path.join(ROOT, "tools/tests/user-binds/hypr.lua"), HYPR], env=ENV, capture_output=True,
                       text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    lines = [line.split("\t") for line in r.stdout.splitlines()]
    binds = [dict(zip(("submap", "keys", "action", "opts"), line[1:])) for line in lines if line[0] == "BIND"]
    listed = json.loads(nexus("list"))
    assert listed["errors"] == [], listed["errors"]
    return binds, [line[1] for line in lines if line[0] == "MISTAKE"], listed["shortcuts"]


def on(binds, keys, submap=""):
    """The actions on these keys"""
    return [b["action"] for b in binds if b["submap"] == submap and norm(b["keys"]) == norm(keys)]


def agrees(what, binds, listed):
    """Nexus lists as many binds, on each combination, as there are"""
    runs, says = {}, {}
    for b in binds:
        k = (b["submap"], norm(b["keys"]))
        # (the window resizer's two, which aren't in the files Nexus reads, and the submap Nexus itself makes)
        if k[1] not in ("alt+super+backslash", "alt+ctrl+super+backslash") and b["submap"] != "nexus-capture":
            runs[k] = runs.get(k, 0) + 1
    for s in listed:
        if s["status"] == "disabled":
            continue
        k = (s["submap"], norm(s["currentKeys"]))
        twin = s["status"] != "changed" and s.get("twinKeys")
        if twin:  # the digit's key code, one bind
            says[(s["submap"], norm(twin))] = 1
        says[k] = says.get(k, 0) + s["count"] - (1 if s.get("twinKeys") else 0)
    diff = {k: (runs.get(k, 0), says.get(k, 0)) for k in {**runs, **says} if runs.get(k, 0) != says.get(k, 0)}
    check(not diff, f"{what}: Nexus lists what runs", str(diff))


def run(cmd, opts=""):
    return f'hl.dsp.exec_cmd("{cmd}"){", { " + opts + " }" if opts else ""}'


def bind(keys, cmd, opts=""):
    return f'hl.bind("{keys}", {run(cmd, opts)})\n'


def entry(listed, keys, source):
    found = [s for s in listed if s["source"] == source and norm(s["keys"]) == norm(keys) and s["submap"] == ""]
    assert len(found) <= 1, found
    return found[0] if found else None


SNIP = "SUPER + SHIFT + S"  # a default with a twin: the shell's shortcut, and a command for when the shell doesn't run
base, _, base_list = load("")
check(len(on(base, SNIP)) == 2 and entry(base_list, SNIP, "default")["count"] == 2, "the defaults as they are: a pair")
agrees("the defaults", base, base_list)

# ---- one of the user's own
binds, _, listed = load(bind(SNIP, "mine", 'description = "Mine: Snip"'))
check(on(binds, SNIP) == ["mine"], "the user's bind takes the place of both of a pair", on(binds, SNIP))
check(len(binds) == len(base) - 1, "and of nothing else", f"{len(base)} -> {len(binds)}")
mine = entry(listed, SNIP, "custom")
check(mine and mine["title"] == "Snip" and mine["replaces"]["title"] == "Screen snip" and "conflict" not in mine
      and entry(listed, SNIP, "default") is None, "Nexus lists the user's, says what it took the place of, no conflict", mine)
agrees("one of the user's own", binds, listed)

for spelling in ("shift+super+s", "Win + SHIFT + S", "SHIFT + MOD4 + s", "  SUPER+SHIFT  +  S "):
    binds, _, listed = load(bind(spelling, "mine"))
    check(on(binds, SNIP) == ["mine"], f"written as {spelling!r}", on(binds, SNIP))
    agrees(f"written as {spelling!r}", binds, listed)
binds, _, listed = load(bind("CONTROL + super + ALT + prior", "mine") + bind("SUPER + SHIFT + Prior", "mine"))
check(on(binds, "SUPER + SHIFT + Page_Up") == [] and on(binds, "SUPER + SHIFT + Prior") == ["mine"], "the other name of a key")
agrees("the other name of a key", binds, listed)

binds, _, listed = load(bind(SNIP, "one") + bind(SNIP, "two"))
check(on(binds, SNIP) == ["one", "two"], "two of the user's own on the same keys both stay", on(binds, SNIP))
check(entry(listed, SNIP, "custom")["count"] == 2, "and are one shortcut in Nexus")
agrees("two of the user's own", binds, listed)

binds, _, listed = load(bind("SUPER + 1", "mine"))
check(on(binds, "SUPER + 1") == ["mine"] and on(binds, "SUPER + code:10") == [] and len(on(binds, "SUPER + code:87")) == 1,
      "a digit: its key code's twin goes too, the number pad's stays")
agrees("a digit", binds, listed)
binds, _, listed = load(bind("SUPER + code:10", "mine"))
check(on(binds, "SUPER + 1") == [] and on(binds, "SUPER + code:10") == ["mine"], "a digit's key code: the digit goes too")
agrees("a digit's key code", binds, listed)

helpers = len(on(base, "SUPER_L"))
for tap in ("SUPER + SUPER_L", "SUPER_L"):
    binds, _, listed = load(bind(tap, "mine", "release = true"))
    left = on(binds, "SUPER + SUPER_L") + [a for a in on(binds, "SUPER_L") if a == "mine"]
    check(sorted(set(left)) == ["mine"] and len([a for a in on(binds, "SUPER_L") if a != "mine"]) == helpers,
          f"{tap}: the tap is the user's, the helpers that see Super let go stay")
    agrees(tap, binds, listed)

binds, _, listed = load(bind("SUPER + S + D", "mine") + bind("SUPER_L + Q", "mine"))
check(len(on(binds, "SUPER + D")) == len(on(base, "SUPER + D")) and len(on(binds, "SUPER + Q")) == 1,
      "keys pressed together, or one side's Super, aren't the same keys")
check(not any(s.get("conflict") for s in listed if s["source"] == "custom"), "nor a conflict in Nexus")

# ---- beside the default
binds, mistakes, listed = load(bind(SNIP, "mine", 'keep_default = true, description = "Mine: Too"'))
check(on(binds, SNIP)[-1] == "mine" and len(on(binds, SNIP)) == 3 and not mistakes, "keep_default: beside the default", on(binds, SNIP))
check(entry(listed, SNIP, "custom").get("conflict") == entry(listed, SNIP, "default")["id"], "and Nexus shows that both run")
agrees("keep_default", binds, listed)
binds, _, listed = load(bind(SNIP, "one", "keep_default = true") + bind(SNIP, "two"))
check(on(binds, SNIP) == ["one", "two"], "one beside it and one in its place: in its place", on(binds, SNIP))
agrees("one beside it and one in its place", binds, listed)
binds, _, listed = load(bind(SNIP, "mine", 'device = { list = { "a-mouse" } }'))
check(len(on(binds, SNIP)) == 3, "a bind for one device leaves the default to the others")
agrees("a bind for one device", binds, listed)

binds, _, listed = load(bind("SUPER_L", "mine", "ignore_mods = true, transparent = true"))
check(on(binds, "SUPER + SUPER_L") == on(base, "SUPER + SUPER_L") and len(on(binds, "SUPER + SUPER_L")) > 0
      and "mine" in on(binds, "SUPER_L"), "a bind of the user's that listens beside others: tapping Super still works")
check(entry(listed, "SUPER + SUPER_L", "default") is not None, "and Nexus still lists the default")
agrees("one that listens beside others", binds, listed)
binds, _, listed = load(bind(SNIP, "mine", "ignore_mods = true"))
check(on(binds, SNIP) == ["mine"], "ignore_mods alone: a shortcut like any other", on(binds, SNIP))
check(entry(listed, SNIP, "custom")["internal"] is False and "replaces" in entry(listed, SNIP, "custom"),
      "and Nexus lists it as one, not as a helper")
agrees("ignore_mods alone", binds, listed)

# ---- where it is made
binds, _, listed = load('hl.define_submap("own", function()\n' + bind(SNIP, "mine") + "end)\n")
check(len(on(binds, SNIP)) == 2 and on(binds, SNIP, "own") == ["mine"], "in a submap of the user's: the default stays in the main one")
agrees("in a submap of the user's", binds, listed)
binds, _, listed = load('hl.define_submap("virtual-machine", function()\n' + bind("ALT + SUPER + F1", "mine") + "end)\n")
check(on(binds, "SUPER + ALT + F1", "virtual-machine") == ["mine"], "in a submap of the defaults': there")
agrees("in a submap of the defaults'", binds, listed)
binds, _, _ = load(bind("SUPER + ALT + Backslash", "mine"))
check(on(binds, "SUPER + ALT + Backslash") == ["mine"], "a default that isn't in keybinds.lua (the window resizer's)")
binds, _, _ = load(bind(SNIP, "two"), files={"custom/general.lua": bind(SNIP, "one")})
check(on(binds, SNIP) == ["one", "two"], "a bind in another of the user's files is theirs too, and stays")

# ---- a mistake
binds, mistakes, _ = load("-- a line\n" + bind(SNIP + " + Bogus", "mine") + bind(SNIP, "mine", "no_such = true"))
check(len(on(binds, SNIP)) == 2, "a bind Hyprland refuses takes nothing away")
check([m.split(": ")[0] for m in mistakes] == ["custom/keybinds.lua:2", "custom/keybinds.lua:3"], "and is reported with its line", mistakes)

# ---- with changes made in Nexus
FREE = "SUPER + CTRL + ALT + F9"
snip = entry(base_list, SNIP, "default")["id"]
binds, _, listed = load(bind(SNIP, "mine"), [("remap", snip, FREE)])
check(on(binds, SNIP) == ["mine"] and len(on(binds, FREE)) == 2, "a default moved in Nexus: it stays there, the user's has the keys")
check(entry(listed, SNIP, "default")["currentKeys"] == "SUPER + CTRL + ALT + F9" and entry(listed, SNIP, "custom")["status"] == "default",
      "and Nexus lists both")
agrees("a default moved in Nexus", binds, listed)
binds, _, listed = load(bind(SNIP, "mine"), [("disable", snip)])
check(on(binds, SNIP) == ["mine"], "a default turned off in Nexus: the user's works")
agrees("a default turned off in Nexus", binds, listed)

mine_id = "custom:" + snip
binds, _, listed = load(bind(SNIP, "mine"), [("remap", mine_id, FREE)])
check(on(binds, SNIP) == [] and on(binds, FREE) == ["mine"], "the user's own moved in Nexus")
check(entry(listed, SNIP, "custom")["status"] == "changed", "and Nexus says so")
agrees("the user's own moved in Nexus", binds, listed)
binds, _, listed = load(bind(SNIP, "mine"), [("disable", mine_id)])
check(on(binds, SNIP) == [] and entry(listed, SNIP, "custom")["status"] == "disabled", "the user's own turned off in Nexus")
agrees("the user's own turned off in Nexus", binds, listed)
binds, _, listed = load(bind(SNIP, "mine"), [("disable", mine_id), ("reset", mine_id)])
check(on(binds, SNIP) == ["mine"], "and reset")
binds, _, listed = load("", [("disable", mine_id)])
check(len(on(binds, SNIP)) == 2 and entry(listed, SNIP, "custom") is None and entry(listed, SNIP, "other") is None,
      "its line gone from the file: the default is back, nothing left over in the list")
agrees("its line gone from the file", binds, listed)
binds, _, listed = load(bind(FREE, "mine"), [("remap", "|" + FREE.replace(" ", "").lower().replace("super", "SUPER")
                                              .replace("ctrl", "CTRL").replace("alt", "ALT"), "SUPER + CTRL + ALT + F10")])
check(on(binds, "SUPER + CTRL + ALT + F10") == ["mine"], "the user's on keys of its own, moved in Nexus, as before")
agrees("the user's on keys of its own", binds, listed)
binds, _, listed = load(bind(FREE, "mine"), [("remap", snip, FREE)])
check(sorted(on(binds, FREE))[-1:] == ["quickshell:regionScreenshot"] and "mine" in on(binds, FREE),
      "a default that Nexus moved onto the user's keys isn't taken away")
check(entry(listed, FREE, "custom").get("conflict") == snip, "and Nexus shows that both run")
agrees("a default that Nexus moved onto the user's keys", binds, listed)
binds, _, listed = load(bind(SNIP, "mine"), [("add", SNIP, "added", "Added", "--replace", mine_id)])
check(on(binds, SNIP) == ["uwsm-app -- added"], "a new one made in Nexus on the user's keys, with Replace", on(binds, SNIP))
agrees("a new one made in Nexus", binds, listed)

# A nexus-keybinds.lua written by an earlier version: its hook doesn't know the prefix
load(bind(SNIP, "mine"), [("disable", snip)])
path = os.path.join(HYPR, "custom/nexus-keybinds.lua")
with open(path, encoding="utf-8") as f:
    text = f.read()
old = re.sub(r"\nlocal own = .*\nif own then .*\n", "\n", text).replace('(own and own.prefix or "") .. ', "")
check(old != text and "own" not in old.split("local bind")[1].split("-- While")[0], "an older file from Nexus, for the test")
binds, _, listed = load(bind(SNIP, "mine"), files={"custom/nexus-keybinds.lua": old})
check(on(binds, SNIP) == ["mine"], "an older file from Nexus: what it turned off is the default, the user's works", on(binds, SNIP))
agrees("an older file from Nexus", binds, listed)

print("user-binds tests: " + ("OK" if not fails else f"FAILED ({fails})"))
sys.exit(1 if fails else 0)
