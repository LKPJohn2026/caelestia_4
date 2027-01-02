#!/usr/bin/env python3
"""caelestia4: checks that preset-import.py takes only what a preset may set, from any repo.

  python3 -I tools/tests/preset-import/run.py [GALLERY_DIR...]

1. WIDGET_FIELDS (what a preset's widget may set) has the same fields, of the same kinds, as background.widgets in
   modules/common/Config.qml, so a field added to the shell isn't left out of every preset without anyone noticing.
   Each number with a range in WIDGET_FIELDS has the min and max of that field in Nexus's registry, and each number
   Nexus gives a range has one in WIDGET_FIELDS (a preset's cookie with a million sides would hang the shell).
2. The fixtures are applied for real, in a fake HOME with stub commands (hyprctl, qs, notify-send, gsettings, ...: they
   only log their arguments): fixtures/benign is taken whole; fixtures/malicious (commands, markup, shell characters,
   paths out of its folder, links to a file outside, NaN, a number too big for a float) is left out and said, and
   nothing of it reaches the config, the lock screen, ~/.face, the pictures or a command's arguments. A number out of
   its field's range is brought to the nearest end and said.
3. --sync on a fake clone with links in it (a wallpaper, a preset folder, a file in a preset, a sibling folder a preset
   could find pictures in, the presets folder itself): nothing a link points at reaches the library or Pictures.
4. end4pc, the preset's end-4 bar and dock: END4PC_DEFAULTS is Config.qml's end4pc (through
   tools/tests/end4pc-config) and END4PC_FIELDS has its keys with fitting kinds; the cleaners run through the imported
   module with every bar id ported, and with the real SUPPORTED_ITEMS (what apply, a subprocess, uses)
   on fixtures/benign (taken whole), fixtures/malicious (paths, shell characters, markup, unknown ids, huge numbers,
   NaN: none of it kept) and fixtures/nobar (Caelestia's bar). Applied for real: the whole tree written every time
   (a preset after another keeps nothing of the first), panelFamily "ii" for a preset with ported ids (the others
   dropped and said), its dock with it when dock.enable is set (none for a preset that gets Caelestia's bar, and kept
   pins winning over the preset's own),
   the owner's own bar keys untouched, --disable / --enable / --undo, the dock pins kept per preset (--set-pins,
   --reset-pins, --uninstall dropping them; bad pins and stores edited by hand refused), and --list's bar and ownPins
   flags. SUPPORTED_ITEMS is pinned equal
   to BarControl.qml's itemFiles map (both bars' only id -> file map) and to End4PcState.supportedItems (plan D4), each
   id with its own file. The dynamic island: a preset of the island alone gets end-4's bar ("ii"); the island anywhere
   but a horizontal bar's middle layout (left, right, a vertical bar) is left out and said, and MIDDLE_ONLY_ITEMS is
   pinned to BarControl.middleOnlyItems, which both bar contents filter through.
5. --undo takes back what the preset changed and nothing else (out of the table presets off goes by: OWN_II, PRESET_BAR,
   OWN_SHELL; each backup's preset-changed.json says which): a setting changed after the preset stays, in both settings
   files, over several undo steps and with a backup made by an older version (all of the table goes back then); so do a
   colour, banner, wallpaper or avatar the preset didn't change. The preset's own things go back (widgets, colours, bar,
   banner, lock wallpaper, avatar, wallpaper, the workspaces' presets), also one changed again after the preset, as
   presets off does, and what a workspace switch's preset changed since; a widget turned on since is turned off and
   kept; a wallpaper that is gone isn't put back, and none before is none again; a settings file that can't be read
   changes nothing, and a backup cut off halfway is none.
6. "Use its layout too" (background.usePresetLayout): --settle-layout decides it once, from what an older version left
   (on when a preset's bar is in use, would come back with presets on, or is another workspace's; off otherwise, also
   for an end-4 user's config.json, whose panelFamily "ii" is end-4's default and no preset's) and changes nothing else.
   After that it is the person's: no preset command touches it, and a preset's bar is written either way.
7. ~/.face set by the person after a preset (or before a workspace switch, which makes no backup) is never lost: an undo,
   presets off and a switch that replace or remove it leave a file that holds it, also when it is a link. A preset's own
   avatar isn't kept that way, and the same picture isn't kept again each time.
8. Each GALLERY_DIR given (a folder of preset folders: the library, ~/.local/share/caelestia4/presets, or a clone of
   pctrade/end4-pCpresets/presets, read only) is checked: a real preset must lose no value, only fields this shell
   hasn't got (and no number brought into its range), nor any bar or dock value but the known losses (KNOWN_LOSSES).

Never touches the desktop, the real HOME or the network.
"""
import importlib.util
import json
import math
import os
import re
import resource
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
SCRIPT = REPO / "dots/.config/quickshell/ii/scripts/presets/preset-import.py"
CONFIG_QML = REPO / "dots/.config/quickshell/ii/modules/common/Config.qml"
REGISTRY = REPO / "dots/.config/quickshell/ii/modules/caelestia/nexus/registry"
STUBS = ("hyprctl", "qs", "notify-send", "gsettings", "xdg-user-dir", "magick", "ffmpeg", "gh", "curl", "git")
PNG = b"\x89PNG\r\n\x1a\n"
USE, DECIDED = "usePresetLayout", "usePresetLayoutDecided"  # "Use its layout too", in config.json's background

failures = []


def check(ok, what):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what)


def sandbox():
    """A fake HOME and the environment that points the script into it (and stub commands first in PATH)"""
    root = Path(tempfile.mkdtemp(prefix="c4presettest."))
    home = root / "home"
    env = {"HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config"), "XDG_STATE_HOME": str(home / ".local/state"),
           "XDG_DATA_HOME": str(home / ".local/share"), "XDG_CACHE_HOME": str(home / ".cache"),
           "PRESET_IMPORT_PICTURES": str(home / "Pictures"), "PRESET_IMPORT_FACE": str(home / ".face"),
           "LANG": "C.UTF-8"}
    stubs = root / "stubs"
    stubs.mkdir(parents=True)
    log = root / "commands.log"
    for name in STUBS:
        (stubs / name).write_text(f'#!/bin/sh\nprintf "%s\\0" {name} "$@" >> "{log}"\nprintf "\\n" >> "{log}"\n')
        (stubs / name).chmod(0o755)
    env["PATH"] = f"{stubs}:/usr/bin:/bin"
    (home / ".config/illogical-impulse").mkdir(parents=True)
    (home / ".config/illogical-impulse/config.json").write_text('{"apps": {"terminal": "kitty"}}\n')
    return root, home, env, log


def load_module(env):
    for k, v in env.items():
        os.environ[k] = v
    sys.dont_write_bytecode = True  # no __pycache__ in the dots
    spec = importlib.util.spec_from_file_location("preset_import", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def config_widgets():
    """{widget: {field: QML type, or {...} for a JsonObject}} from background.widgets in Config.qml"""
    lines = CONFIG_QML.read_text(encoding="utf-8").splitlines()
    start = next(i for i, line in enumerate(lines) if re.search(r"property JsonObject widgets: JsonObject \{", line))
    stack, depth = [{}], 1
    root = stack[0]
    for line in lines[start + 1:]:
        code = line.split("//", 1)[0]
        if m := re.search(r"property JsonObject (\w+): JsonObject \{", code):
            stack[-1][m.group(1)] = {}
            stack.append(stack[-1][m.group(1)])
            depth += 1
            if "}" in code.split("{", 1)[1]:  # all on one line
                stack.pop()
                depth -= 1
            continue
        if m := re.search(r"property ([\w<>]+) (\w+):", code):
            stack[-1][m.group(2)] = m.group(1)
        depth -= code.count("}") - code.count("{")
        for _ in range(code.count("}") - code.count("{")):
            stack.pop()
        if depth <= 0:
            break
    return root


KINDS = {"bool": {"bool"}, "real": {"num"}, "int": {"num"}, "string": {"name", "color", "text", "picture"},
         "list<string>": {"zones"}}


def compare(fields, qml, where):
    for k in sorted(set(fields) | set(qml)):
        f, q = fields.get(k), qml.get(k)
        f = f[0] if isinstance(f, tuple) else f
        if isinstance(f, dict) or isinstance(q, dict):
            if isinstance(f, dict) and isinstance(q, dict):
                compare(f, q, f"{where}.{k}")
            else:
                check(False, f"{where}.{k}: an object in one of WIDGET_FIELDS and Config.qml only")
        elif f is None or q is None:
            check(False, f"{where}.{k}: in {'Config.qml' if f is None else 'WIDGET_FIELDS'} only")
        elif f not in KINDS.get(q, set()):
            check(False, f"{where}.{k}: {f} in WIDGET_FIELDS, {q} in Config.qml")


def test_schema(mod):
    print("== WIDGET_FIELDS against Config.qml")
    qml = config_widgets()
    before = len(failures)
    check(set(mod.WIDGETS) == set(mod.WIDGET_FIELDS), "every widget a preset may set has its fields listed")
    for key in mod.WIDGETS:
        if key not in qml:
            check(False, f"{key}: not in Config.qml's background.widgets")
            continue
        compare(mod.WIDGET_FIELDS.get(key, {}), qml[key], key)
    if len(failures) == before:
        check(True, f"{len(mod.WIDGETS)} widgets, the same fields and kinds")


def registry_ranges():
    """{"clock.cookie.sides": (min, max), ...}: the e4:background.widgets.* entries of Nexus's registry with both"""
    ranges = {}
    for qml in sorted(REGISTRY.glob("*.qml")):
        key, lo, hi = None, None, None
        for line in qml.read_text(encoding="utf-8").splitlines() + ['"e4:end": {']:
            if m := re.search(r'"(?:e4|c4|[a-z]+):([\w.]+)":\s*\{', line):
                if key and lo is not None and hi is not None:
                    ranges[key] = (lo, hi)
                full = m.group(1)
                key = full[len("background.widgets."):] if full.startswith("background.widgets.") else None
                lo = hi = None
            elif key and (m := re.match(r"\s*(min|max):\s*(-?[\d.]+)\s*,?\s*$", line)):
                n = float(m.group(2))
                n = int(n) if n.is_integer() else n
                lo, hi = (n, hi) if m.group(1) == "min" else (lo, n)
    return ranges


def num_fields(fields, where=""):
    for k, kind in fields.items():
        if isinstance(kind, dict):
            yield from num_fields(kind, f"{where}{k}.")
        elif kind == "num" or isinstance(kind, tuple):
            yield f"{where}{k}", kind


def test_ranges(mod):
    print("== number ranges against Nexus's registry")
    reg = registry_ranges()
    check(reg.get("clock.cookie.sides") == (3, 40), "the registry is read (clock.cookie.sides is 3 to 40 there)")
    before, n = len(failures), 0
    for key in mod.WIDGETS:
        for field, kind in num_fields(mod.WIDGET_FIELDS.get(key, {})):
            path, have = f"{key}.{field}", reg.get(f"{key}.{field}")
            if isinstance(kind, tuple):
                n += 1
                if kind[1:] != have:
                    check(False, f"{path}: {kind[1]} to {kind[2]} in WIDGET_FIELDS, {have} in the registry")
            elif have:
                check(False, f"{path}: no range in WIDGET_FIELDS, {have[0]} to {have[1]} in the registry")
    if len(failures) == before:
        check(n > 0, f"{n} numbers with a range, each the registry's")


def test_values(mod):
    print("== values")
    good = [("bool", False), ("num", -12.5), ("num", 0), ("name", "Cookie4Sided"), ("color", ""), ("color", "#ffffff"),
            ("color", "primary"), ("text", "Rock & roll, 1 < 2\nsecond line"), ("text", "a > b, b < c"),
            ("zones", ["Etc/GMT+5", "UTC"])]
    bad = [("bool", 1), ("bool", "true"), ("num", True), ("num", "10"), ("num", math.nan), ("num", math.inf),
           ("num", 1e300), ("num", 10**400), ("num", -10**400), ("name", ["x"]), ("name", "a\nb"), ("name", "x" * 201),
           ("color", "red; rm -rf ~"), ("color", "$(id)"), ("text", "<img src=\"https://x.invalid/p.png\">"),
           ("text", "<a href=x>"), ("text", "&lt; < img src=\"https://x.invalid/p.png\">"),
           ("text", "x\n<\timg src=\"https://x.invalid/p.png\">"), ("text", "< img src=x>"),
           ("text", "&#60;b&#62;"), ("text", "bell \x07"), ("zones", ["Asia/Tokyo'; id; '"]),
           ("zones", ["../../etc/passwd"]), ("zones", ["Asia/Tokyo"] * 9), ("zones", "Asia/Tokyo"), ("picture", 5),
           ("unknown", "x")]
    check(all(mod.good_value(k, v) for k, v in good), f"{len(good)} good values taken")
    taken = [(k, v) for k, v in bad if mod.good_value(k, v)]
    check(not taken, f"{len(bad)} bad values refused" + (f" (taken: {taken})" if taken else ""))
    entry, dropped, moved = mod.clean_widget("clock", {"enable": True, "command": "id", "cookie": "x",
                                                       "quote": {"text": "hi", "exec": "id"}})
    check(entry == {"enable": True, "quote": {"text": "hi"}} and dropped == ["clock.cookie"] and not moved,
          "clean_widget keeps the known fields, drops unknown ones quietly and says the bad ones")
    # the finding's preset: a cookie of a million sides (RoundedPolygon.star would build two million vertices)
    entry, dropped, moved = mod.clean_widget("clock", {"enable": True, "style": "cookie",
                                                       "cookie": {"sides": 10**6, "useSineCookie": False}})
    check(entry["cookie"] == {"sides": 40, "useSineCookie": False} and not dropped
          and moved == ["clock.cookie.sides (1000000 is outside 3 to 40: 40 instead)"],
          "a million cookie sides brought down to 40, and said")
    entry, _, moved = mod.clean_widget("clock", {"cookie": {"sides": -5}, "x": -5})
    check(entry == {"cookie": {"sides": 3}, "x": -5} and len(moved) == 1, "-5 sides brought up to 3, a place left as it is")
    edge = {"enable": True, "size": 60, "rotation": -180, "outlineWidth": 24}
    entry, dropped, moved = mod.clean_widget("sticker", edge)
    check(entry == edge and not dropped and not moved, "a sticker at its ends of every range kept as it is")
    entry, _, moved = mod.clean_widget("visualizer", {"sensitivity": 0.1, "height": 4000, "ringSize": 20})
    check(entry == {"sensitivity": 0.3, "height": 600, "ringSize": 200} and len(moved) == 3,
          "visualizer numbers out of range brought to their ends")
    entry, dropped, moved = mod.clean_widget("worldClock", {"clockCount": math.nan, "x": 10**400})
    check(entry == {} and sorted(dropped) == ["worldClock.clockCount", "worldClock.x"] and not moved,
          "NaN and a number too big for a float still left out, not brought into range")


def run(env, *args):
    return subprocess.run([sys.executable, "-I", str(SCRIPT), *args], env=env, capture_output=True, text=True,
                          timeout=60, stdin=subprocess.DEVNULL)


def test_apply():
    print("== fixtures applied in a fake HOME")
    root, home, env, log = sandbox()
    try:
        presets = root / "presets"
        shutil.copytree(HERE / "fixtures", presets)
        for p in ("benign/wall.png", "benign/lock.jpg", "benign/avatar.png", "benign/cat.png"):
            (presets / p).write_bytes(PNG + p.encode())
        secret = root / "secret-key"
        secret.write_text("PRIVATE KEY\n")
        evil = presets / "malicious"
        for name in ("face.png", "secret.png"):  # links out of the preset's folder (names no other preset has)
            (evil / name).symlink_to(secret)
        doc = json.loads((evil / "malicious.json").read_text())
        doc["background"]["widgets"]["clock"]["z"] = math.nan  # json.load reads NaN; the config must never get one
        doc["background"]["widgets"]["worldClock"]["clockCount"] = 10**400  # an int no float can hold
        (evil / "malicious.json").write_text(json.dumps(doc))

        r = run(env, str(presets / "benign"))
        check(r.returncode == 0, f"benign applies (exit {r.returncode}){': ' + r.stderr.strip() if r.returncode else ''}")
        ii = json.loads((home / ".config/illogical-impulse/config.json").read_text())
        w = ii["background"]["widgets"]
        check(w["clock"]["quote"]["text"] == "Rock & roll, 1 < 2\nsecond line" and w["clock"]["x"] == 120.5
              and w["clock"]["cookie"]["sides"] == 12 and w["clock"]["digital"]["font"]["weight"] == 350,
              "benign: the clock, its quote and nested settings taken")
        check(w["worldClock"]["timezones"][0] == "Asia/Ho_Chi_Minh" and len(w["worldClock"]["timezones"]) == 4,
              "benign: the world clock's time zones taken")
        check(w["customImage"]["path"].endswith("/Pictures/Wallpapers/presets/benign/cat.png")
              and w["sticker"]["path"] == w["customImage"]["path"], "benign: pictures found by name in its folder")
        check("items" not in w["sticker"] and "endFourPcOnly" not in w, "benign: end4-pC-only fields left out")
        check(w["customText"]["content"] == "Hey, spaceboy, I'm not\ntalking to myself", "benign: text on two lines kept")
        check(w["sticker"]["outlineWidth"] == 8 and w["customText"]["fontSize"] == 72
              and w["worldClock"]["clockCount"] == 4, "benign: numbers in range kept as they are")
        check("(not a value this shell takes)" not in r.stdout and " instead)" not in r.stdout,
              "benign: nothing said to be left out or changed")
        check((home / ".face").read_bytes().endswith(b"benign/avatar.png"), "benign: avatar set")
        check("lock.jpg" in (home / ".config/hypr/hyprlock/lockwall.conf").read_text(), "benign: lock wallpaper set")

        log.unlink(missing_ok=True)
        (home / ".face").unlink()
        r = run(env, str(presets / "malicious"))
        out = r.stdout + r.stderr
        check(r.returncode == 0, f"malicious applies what's left (exit {r.returncode}){': ' + r.stderr.strip() if r.returncode else ''}")
        ii_text = (home / ".config/illogical-impulse/config.json").read_text()
        ii = json.loads(ii_text)
        w = ii["background"]["widgets"]
        check("PWNED" not in ii_text and "tracker.invalid" not in ii_text and "NaN" not in ii_text,
              "malicious: no command, URL or NaN in the config")
        check(ii["apps"] == {"terminal": "kitty"} and "autostart" not in ii and "hyprland" not in ii,
              "malicious: apps, autostart and Hyprland left alone")
        check(set(w["clock"]) == {"enable", "digital", "quote"} and w["clock"]["digital"] == {"font": {}}
              and w["clock"]["quote"] == {"enable": True}, "malicious: the clock's bad values left out")
        check("timezones" not in w["worldClock"] and "clockCount" not in w["worldClock"],
              "malicious: time zones with shell characters and a huge number left out")
        check("sizeMode" not in w["weather"] and "exec" not in w["weather"], "malicious: weather's object and exec left out")
        check(w["customImage"]["path"] == "" and w["sticker"]["path"] == "" and "outlineColor" not in w["sticker"],
              "malicious: no picture from a path out of its folder or with shell characters")
        check("content" not in w["customText"], "malicious: text with control characters left out")
        check(w["sticker"]["size"] == 800 and w["sticker"]["outlineWidth"] == 0 and w["customText"]["fontSize"] == 400,
              "malicious: a huge sticker, a negative outline and a huge font brought into range")
        for said in ("sticker.size (1000000 is outside 60 to 800: 800 instead)",
                     "sticker.outlineWidth (-5 is outside 0 to 24: 0 instead)",
                     "customText.fontSize (999999 is outside 12 to 400: 400 instead)"):
            check(said in out, f"malicious: {said.split(' ', 1)[0]} said to be brought into range")
        check(not (home / ".face").exists(), "malicious: a link to a file outside isn't the avatar")
        lockwall = (home / ".config/hypr/hyprlock/lockwall.conf").read_text()
        check("secret" not in lockwall and "$background_image" not in lockwall, "malicious: no lock wallpaper")
        pics = home / "Pictures/Wallpapers/presets/malicious"
        copied = [p for p in pics.rglob("*")] if pics.is_dir() else []
        check(not copied, f"malicious: no picture copied{' (' + ', '.join(map(str, copied)) + ')' if copied else ''}")
        leaked = [p for p in home.rglob("*") if p.is_file() and b"PRIVATE KEY" in p.read_bytes()]
        check(not leaked, "malicious: the file outside wasn't copied" + (f" ({', '.join(map(str, leaked))})" if leaked else ""))
        commands = log.read_bytes() if log.is_file() else b""
        check(b"PWNED" not in commands and b"secret" not in commands, "malicious: nothing of it in a command's arguments")
        for said in ("clock.x", "clock.y", "clock.z", "clock.color", "clock.cookie", "clock.quote.text",
                     "worldClock.timezones", "worldClock.clockCount", "weather.sizeMode", "sticker.outlineColor",
                     "customText.content"):
            check(f"{said} (not a value this shell takes)" in out, f"malicious: {said} said to be left out")
        check("command" not in out and "exec (" not in out, "malicious: unknown fields left out without a word")
        check(not any(root.rglob("PWNED")) and not Path("PWNED").exists(), "malicious: nothing ran")
    finally:
        shutil.rmtree(root, ignore_errors=True)


def test_own_avatar():
    """A picture the person put in ~/.face is never replaced or removed without a file left that holds it"""
    print("== ~/.face: one the person set is never lost")
    root, home, env, log = sandbox()
    config = home / ".config/illogical-impulse/config.json"
    face = home / ".face"
    state = home / ".local/state/caelestia4"
    library = home / ".local/share/caelestia4/presets"
    shutil.copytree(HERE / "fixtures", library)
    for pic in ("benign/wall.png", "benign/lock.jpg", "benign/avatar.png", "benign/cat.png"):
        (library / pic).write_bytes(PNG + pic.encode())
    preset_avatar = PNG + b"benign/avatar.png"
    before, mine, mine2 = PNG + b"before any preset", PNG + b"mine, set later", PNG + b"mine, another one"

    def fresh(first=before):
        shutil.rmtree(state, ignore_errors=True)
        shutil.rmtree(home / "Pictures", ignore_errors=True)
        face.unlink(missing_ok=True)
        config.write_text(json.dumps({"background": {"wallpaperPath": "", "widgets": {}}}))
        if first is not None:
            face.write_bytes(first)

    def holders(picture, where=home):
        """The files that hold this picture, whole"""
        return [f for f in where.rglob("*") if f.is_file() and not f.is_symlink() and f.read_bytes() == picture]

    def now():
        return face.read_bytes() if face.exists() else None

    def ran(*results):
        return all(r.returncode == 0 for r in results)

    try:
        # undo: the avatar from before the preset comes back (none: none), over one set after the preset
        for first, what in ((before, "there was one before the preset"), (None, "there was none before the preset")):
            fresh(first)
            r = run(env, "benign")
            put = now() == preset_avatar
            face.write_bytes(mine)
            r2 = run(env, "--undo")
            check(ran(r, r2) and put and now() in (first, mine), f"undo, {what}: it runs")
            check(holders(mine), f"undo, {what}: the one set after the preset is still in a file")

        # presets off: the same
        for first, what in ((before, "there was one before"), (None, "there was none before")):
            fresh(first)
            r = run(env, "benign")
            face.write_bytes(mine)
            r2 = run(env, "--disable")
            check(ran(r, r2) and now() in (first, mine), f"presets off, {what}: it runs")
            check(holders(mine), f"presets off, {what}: the one set after the preset is still in a file")

        # a workspace switch makes no backup, and its preset brings an avatar
        fresh()
        r = run(env, "nobar")
        face.write_bytes(mine)
        (state / "preset-workspaces.json").write_text('{"2": "benign"}\n')
        r2 = run(env, "--workspace", "2")
        check(ran(r, r2) and now() == preset_avatar, "a workspace switch: its preset's avatar is on")
        check(holders(mine), "a workspace switch: the one set before it is still in a file")
        # ... and a second one of the person's, later, doesn't take the first one's place
        face.write_bytes(mine2)
        r = run(env, "--undo")
        check(ran(r) and holders(mine) and holders(mine2), "two pictures set one after the other: both are in a file")

        # a link: what it leads to stays, and so do the contents when that file goes
        fresh(None)
        r = run(env, "benign")
        target = home / "dotfiles/face.png"
        target.parent.mkdir()
        target.write_bytes(mine)
        face.unlink()
        face.symlink_to(target)
        r2 = run(env, "--undo")
        check(ran(r, r2) and target.read_bytes() == mine, "a linked ~/.face: the file behind it is untouched")
        check(face.is_symlink() or holders(mine, state), "a linked ~/.face: it stays, or a file holds its contents")
        shutil.rmtree(target.parent)

        # nothing of the person's is there: nothing to keep. Neither the preset's avatar nor the one it put away
        fresh()
        results = [run(env, *a) for a in (("benign",), ("--undo",), ("benign",), ("--undo",))]
        check(ran(*results) and now() == before, "the person set nothing since: the one from before is back")
        check(not holders(preset_avatar, state), "and the preset's own avatar isn't kept")
        check(len(holders(before, state)) <= 1, "and the one that is back isn't kept again each time")
    finally:
        shutil.rmtree(root, ignore_errors=True)


def test_undo(mod):
    print("== --undo: what the preset changed goes back, every other setting stays")
    root, home, env, log = sandbox()
    config = home / ".config/illogical-impulse/config.json"
    shell_config = home / ".config/caelestia/shell.json"
    lockwall = home / ".config/hypr/hyprlock/lockwall.conf"
    face = home / ".face"
    state = home / ".local/state/caelestia4"
    backups = state / "preset-backups"
    own_wall = home / "Pictures/own wall.png"
    presets = root / "presets"
    shutil.copytree(HERE / "fixtures", presets)
    for pic in ("benign/wall.png", "benign/lock.jpg", "benign/avatar.png", "benign/cat.png"):
        (presets / pic).write_bytes(PNG + pic.encode())
    # the desktop before any preset: what a preset changes (the wallpaper, widgets, colours, banner; Caelestia's
    # visualiser and desktop clock) next to settings no preset touches, some of them in the same objects
    own_ii = {
        "apps": {"terminal": "kitty"},
        "time": {"format": "hh:mm"},
        "background": {"wallpaperPath": str(own_wall), "lockWall": "", "parallax": {"enableWorkspace": True},
                       USE: False, DECIDED: True,  # decided, so that no command below writes the file for that
                       "widgets": {"clock": {"enable": True, "x": 5, "y": 6}, "weather": {"enable": True, "x": 7, "y": 8},
                                   "scale": 1.5, "shadow": True}},
        "sidebar": {"bannerImage": "/own/banner.png", "keepRightSidebarLoaded": True},
        "appearance": {"palette": {"type": "scheme-fidelity", "accentColor": "#112233"}, "fakeScreenRounding": 2},
    }
    own_shell = {"background": {"enabled": True, "visualiser": {"enabled": True}, "desktopClock": {"enabled": True}},
                 "bar": {"persistent": True}}
    own_lockwall = "# my own\n$background_image = /own/lock.png\n"

    def fresh():
        """The desktop before any preset again, and no backup"""
        shutil.rmtree(state, ignore_errors=True)
        shutil.rmtree(home / "Pictures", ignore_errors=True)
        own_wall.parent.mkdir(parents=True)
        own_wall.write_bytes(PNG + b"own wall")
        config.write_text(json.dumps(own_ii))
        shell_config.parent.mkdir(parents=True, exist_ok=True)
        shell_config.write_text(json.dumps(own_shell))
        lockwall.parent.mkdir(parents=True, exist_ok=True)
        lockwall.write_text(own_lockwall)
        face.write_bytes(PNG + b"own face")

    def read(path):
        return json.loads(path.read_text())

    def edit(path, change):
        doc = read(path)
        change(doc)
        path.write_text(json.dumps(doc))

    def apply(name):
        """The preset applied, and the wallpaper it brought named in the config, as switchwall.sh does (there is none
        in the fake HOME: the stub qs only logs)"""
        r = run(env, str(presets / name))
        brought = (state / "preset-wallpaper").read_text().strip() if (state / "preset-wallpaper").is_file() else ""
        if brought:
            edit(config, lambda d: d["background"].update(wallpaperPath=brought))
        return r

    def on(widgets):
        return {k for k, v in widgets.items() if isinstance(v, dict) and v.get("enable")}

    def own_look(ii, sh):
        """What the preset changed is as it was before it"""
        w = ii["background"]["widgets"]
        return (on(w) == {"clock", "weather"} and w["clock"] == own_ii["background"]["widgets"]["clock"]
                and w["weather"] == own_ii["background"]["widgets"]["weather"]
                and w.get("canvas") == {"width": 0, "height": 0}
                and ii["background"]["wallpaperPath"] == str(own_wall) and ii["background"]["lockWall"] == ""
                and ii["sidebar"]["bannerImage"] == "/own/banner.png"
                and ii["appearance"]["palette"] == own_ii["appearance"]["palette"]
                and ii["panelFamily"] == "caelestia" and ii["end4pc"] == mod.END4PC_DEFAULTS
                and sh["background"]["visualiser"] == {"enabled": True}
                and sh["background"]["desktopClock"] == {"enabled": True})

    # settings changed after a preset, none of them a preset's: in objects a preset writes into too (background, its
    # widgets (their size and shadow, in the file before or not), sidebar, appearance), in ones it never touches, and
    # one that wasn't in the file before
    def change_ii(d):
        d["apps"]["terminal"] = "foot"
        d["time"]["format"] = "h:mm ap"
        d["background"]["parallax"]["enableWorkspace"] = False
        d["background"]["widgets"].update(scale=2, shadow=False, blurWidgets=True)
        d["sidebar"]["keepRightSidebarLoaded"] = False
        d["appearance"]["fakeScreenRounding"] = 0
        d["calendar"] = {"showWeekNumbers": True}

    def changed_ii(ii):
        w = ii["background"]["widgets"]
        return ((w.get("scale"), w.get("shadow"), w.get("blurWidgets")) == (2, False, True)
                and ii.get("apps") == {"terminal": "foot"} and ii.get("time") == {"format": "h:mm ap"}
                and ii["background"].get("parallax") == {"enableWorkspace": False}
                and ii["sidebar"].get("keepRightSidebarLoaded") is False
                and ii["appearance"].get("fakeScreenRounding") == 0 and ii.get("calendar") == {"showWeekNumbers": True})

    def change_shell(d):
        d["bar"]["persistent"] = False
        d["background"]["enabled"] = False
        d["launcher"] = {"maxShown": 5}

    def changed_shell(sh):
        return (sh.get("bar") == {"persistent": False} and sh["background"].get("enabled") is False
                and sh.get("launcher") == {"maxShown": 5})

    try:
        # one preset, settings changed after it, undo
        fresh()
        r = apply("benign")
        ii, sh = read(config), read(shell_config)
        check(r.returncode == 0 and ii["panelFamily"] == "ii" and ii["appearance"]["palette"]["accentColor"] == "#7aa2f7"
              and ii["sidebar"]["bannerImage"] == "" and "worldClock" in on(ii["background"]["widgets"])
              and sh["background"]["visualiser"]["enabled"] is False and face.read_bytes().endswith(b"benign/avatar.png")
              and "lock.jpg" in lockwall.read_text() and len(list(backups.iterdir())) == 1,
              "undo: the preset is on first (its bar, colours, widgets, avatar and lock wallpaper), with one backup")
        edit(config, change_ii)
        edit(shell_config, change_shell)
        # and two things a preset does set, changed again after it: the accent colour, and a widget turned on
        edit(config, lambda d: d["appearance"]["palette"].update(accentColor="#abcdef"))
        edit(config, lambda d: d["background"]["widgets"].update(notes={"enable": True, "x": 40, "y": 50}))
        (state / "preset-workspaces.json").write_text('{"2": "benign"}\n')
        log.unlink(missing_ok=True)
        r = run(env, "--undo")
        ii, sh = read(config), read(shell_config)
        check(r.returncode == 0 and not any(backups.iterdir()),
              f"undo: done, its backup used up (exit {r.returncode}){': ' + r.stderr.strip() if r.returncode else ''}")
        check(changed_ii(ii), "undo: the settings changed after the preset stay as they were set (config.json)")
        check(changed_shell(sh), "undo: the settings changed after the preset stay as they were set (shell.json)")
        check(own_look(ii, sh), "undo: what the preset changed is back: widgets, wallpaper, colours, banner, bar, "
              "Caelestia's visualiser and clock (the accent colour changed again after it too, as presets off does)")
        check(ii["background"]["widgets"].get("notes") == {"enable": False, "x": 40, "y": 50},
              "undo: a widget turned on after the preset is turned off and kept where it is, as presets off does "
              "(the running shell keeps a key that is gone from the file)")
        commands = log.read_bytes() if log.is_file() else b""
        check(lockwall.read_text() == own_lockwall and face.read_bytes() == PNG + b"own face"
              and not (state / "preset-current").exists() and not (state / "preset-wallpaper").exists()
              and read(state / "preset-workspaces.json") == {} and str(own_wall).encode() in commands,
              "undo: the lock wallpaper, avatar, preset-current, preset-wallpaper and the workspaces' presets from "
              "before it, and the wallpaper put on again")

        # two presets, a setting changed after each, two undo steps in a row
        fresh()
        apply("benign")
        edit(config, lambda d: d["time"].update(format="first"))
        apply("nobar")
        edit(config, lambda d: d["apps"].update(terminal="second"))
        edit(shell_config, lambda d: d["bar"].update(persistent="second"))
        r = run(env, "--undo")
        ii, sh = read(config), read(shell_config)
        check(r.returncode == 0 and ii["panelFamily"] == "ii" and ii["background"]["widgets"]["clock"]["x"] == 120.5
              and "worldClock" in on(ii["background"]["widgets"]) and ii["appearance"]["palette"]["accentColor"] == "#7aa2f7"
              and (state / "preset-current").read_text() == "benign\n" and len(list(backups.iterdir())) == 1,
              "two undo steps, the first: the preset before the last one is on again")
        check(ii["time"] == {"format": "first"} and ii["apps"] == {"terminal": "second"}
              and sh["bar"] == {"persistent": "second"},
              "two undo steps, the first: the settings changed after each preset stay")
        edit(config, lambda d: d.update(calendar={"showWeekNumbers": True}))
        r = run(env, "--undo")
        ii, sh = read(config), read(shell_config)
        check(r.returncode == 0 and own_look(ii, sh) and not (state / "preset-current").exists()
              and not any(backups.iterdir()), "two undo steps, the second: the desktop from before both presets")
        check(ii["time"] == {"format": "first"} and ii["apps"] == {"terminal": "second"}
              and ii.get("calendar") == {"showWeekNumbers": True} and sh["bar"] == {"persistent": "second"},
              "two undo steps, the second: every setting changed since the first preset stays")

        # a preset changes little here: its colours, banner, visualiser and clock are the desktop's already, and it brings
        # no wallpaper and no avatar. All of those picked after it are not the preset's to take back
        def plain(ii_change=None):
            fresh()
            edit(config, lambda d: (d["appearance"]["palette"].update(type="auto", accentColor=""),
                                    d["sidebar"].update(bannerImage="")))
            edit(shell_config, lambda d: d["background"].update(visualiser={"enabled": False},
                                                                desktopClock={"enabled": False}))
            if ii_change:
                edit(config, ii_change)

        new_wall = home / "Pictures/new wall.png"

        def pick_own():
            new_wall.write_bytes(PNG + b"new wall")
            face.write_bytes(PNG + b"new face")
            edit(config, lambda d: (d["background"].update(wallpaperPath=str(new_wall)),
                                    d["sidebar"].update(bannerImage="/new/banner.png"),
                                    d["appearance"]["palette"].update(type="scheme-rainbow", accentColor="#abcdef")))
            edit(shell_config, lambda d: d["background"].update(visualiser={"enabled": True},
                                                                desktopClock={"enabled": True}))

        plain()
        r = apply("nobar")
        clock_on = read(config)["background"]["widgets"]["clock"]["x"] == 200
        pick_own()
        r2 = run(env, "--undo")
        ii, sh = read(config), read(shell_config)
        check(r.returncode == r2.returncode == 0 and clock_on
              and ii["background"]["widgets"]["clock"] == own_ii["background"]["widgets"]["clock"],
              "a preset that changes little: what it did change (the widgets) is back")
        check(ii["appearance"]["palette"] == {"type": "scheme-rainbow", "accentColor": "#abcdef"}
              and ii["sidebar"]["bannerImage"] == "/new/banner.png" and sh["background"]["visualiser"] == {"enabled": True}
              and sh["background"]["desktopClock"] == {"enabled": True},
              "a preset that changes little: colours, banner, visualiser and clock, left as they were by it, stay as "
              "picked after it")
        check(ii["background"]["wallpaperPath"] == str(new_wall) and face.read_bytes() == PNG + b"new face",
              "a preset without a wallpaper or an avatar: the ones picked after it stay")

        # the preset's accent colour is the one there already. A wallpaper picked after it clears the accent
        # (switchwall.sh): back with the wallpaper it belongs to; one picked after it stays
        for after, wanted, what in (("", "#7aa2f7", "cleared by a new wallpaper: back with the old one"),
                                    ("#abcdef", "#abcdef", "picked after it: stays")):
            plain(lambda d: d["appearance"]["palette"].update(accentColor="#7aa2f7"))
            apply("benign")
            edit(config, lambda d: d["appearance"]["palette"].update(accentColor=after))
            r = run(env, "--undo")
            ii = read(config)
            check(r.returncode == 0 and ii["appearance"]["palette"] == {"type": "auto", "accentColor": wanted}
                  and ii["background"]["wallpaperPath"] == str(own_wall),
                  f"an accent colour the preset left as it was, {what}")

        # a preset picked, then a workspace switch puts another one on, which makes no backup of its own: Undo
        # goes back to before the picked one, so what the switch changed goes back too
        library = home / ".local/share/caelestia4/presets"
        shutil.copytree(presets, library)
        plain()
        apply("nobar")
        (state / "preset-workspaces.json").write_text('{"2": "benign"}\n')
        r = run(env, "--workspace", "2")
        ii = read(config)
        switched = ii["appearance"]["palette"]["accentColor"] == "#7aa2f7" and ii["panelFamily"] == "ii"
        edit(config, lambda d: d["background"].update(wallpaperPath=(state / "preset-wallpaper").read_text().strip()))
        r2 = run(env, "--undo")
        ii = read(config)
        check(r.returncode == r2.returncode == 0 and switched and not any(backups.iterdir())
              and ii["appearance"]["palette"] == {"type": "auto", "accentColor": ""} and ii["panelFamily"] == "caelestia"
              and ii["background"]["wallpaperPath"] == str(own_wall) and face.read_bytes() == PNG + b"own face",
              "a workspace switch after the preset: what its preset changed goes back with the undo too")

        # no wallpaper picked before the preset (the shell then shows its own picture): none again after the undo
        for what, change in (("empty", lambda d: d["background"].update(wallpaperPath="")),
                             ("not in the file", lambda d: d["background"].pop("wallpaperPath"))):
            plain(change)
            apply("benign")
            brought = read(config)["background"]["wallpaperPath"]
            r = run(env, "--undo")
            check(r.returncode == 0 and brought and read(config)["background"].get("wallpaperPath") == "",
                  f"no wallpaper before the preset (its path {what}): the preset's doesn't stay on")

        # a backup as older versions made it: a folder named to the second, with no preset-workspaces.json and no
        # preset-wallpaper (and no panelFamily or end4pc in its config.json: the desktop before presets has none)
        fresh()
        apply("benign")
        made = next(backups.iterdir())
        for name in ("preset-workspaces.json", "preset-wallpaper", "preset-current-library", "preset-changed.json"):
            (made / name).unlink(missing_ok=True)
        old = read(made / "config.json")
        made.rename(backups / "20250101-000000")
        (state / "preset-workspaces.json").write_text('{"3": "benign"}\n')
        edit(config, change_ii)
        edit(shell_config, change_shell)
        r = run(env, "--undo")
        ii, sh = read(config), read(shell_config)
        check(r.returncode == 0 and "panelFamily" not in old and "end4pc" not in old and own_look(ii, sh)
              and read(state / "preset-workspaces.json") == {"3": "benign"} and not any(backups.iterdir()),
              "an older version's backup: what the preset changed is back, the bar written out as Caelestia's with the "
              "defaults, the workspaces' presets left")
        check(changed_ii(ii) and changed_shell(sh), "an older version's backup: the settings changed after the preset stay")

        # the wallpaper from before the preset is gone from the disk: not named again, the one on stays (presets off
        # does the same: a wallpaper that isn't there would leave the desktop bare)
        fresh()
        apply("benign")
        brought = read(config)["background"]["wallpaperPath"]
        own_wall.unlink()
        r = run(env, "--undo")
        ii = read(config)
        check(r.returncode == 0 and brought != str(own_wall) and ii["background"]["wallpaperPath"] == brought,
              "a wallpaper that is gone isn't put back: the one on stays")

        # a settings file that can't be read, of the backup or the one in use: nothing reaches the settings, and the
        # backup is still there to look at
        for which, name, text in (("the backup's config.json", "config.json", "{ not json"),
                                  ("the backup's shell.json", "shell.json", "nope"),
                                  ("config.json", config, "{ not json"), ("shell.json", shell_config, "[]")):
            fresh()
            apply("benign")
            edit(config, change_ii)
            made = next(backups.iterdir())
            (made / name).write_text(text)  # (a whole path stays itself)
            before = {f: f.read_bytes() for f in (config, shell_config, lockwall, face)}
            r = run(env, "--undo")
            check(r.returncode != 0 and "nothing changed" in r.stderr and made.is_dir()
                  and all(f.read_bytes() == was for f, was in before.items()),
                  f"{which} can't be read: --undo refuses, the settings, lock wallpaper and avatar are as they were, "
                  "the backup kept")

        # a backup that fails halfway (a full disk; here a limit on a file's size), at the avatar or at config.json: its
        # preset doesn't go on, it is no backup, and the next undo takes the one before it
        def small_files():
            resource.setrlimit(resource.RLIMIT_FSIZE, (100_000, 100_000))

        for what in ("avatar", "config.json"):
            fresh()
            big_face = PNG + b"own face" + b"x" * 200_000
            if what == "avatar":
                face.write_bytes(big_face)
            else:
                edit(config, lambda d: d.update(pad="x" * 200_000))
            was, was_face = config.read_bytes(), face.read_bytes()
            r = subprocess.run([sys.executable, "-I", str(SCRIPT), str(presets / "benign")], env=env, capture_output=True,
                               text=True, timeout=60, stdin=subprocess.DEVNULL, preexec_fn=small_files)
            listed = json.loads(run(env, "--list", "--json").stdout)
            r2 = run(env, "--undo")
            check(r.returncode != 0 and r2.returncode != 0 and listed["canUndo"] is False
                  and config.read_bytes() == was and face.is_file() and face.read_bytes() == was_face,
                  f"a backup cut off at the {what}: nothing to undo, the avatar and settings untouched")
            apply("benign")
            r = run(env, "--undo")
            check(r.returncode == 0 and own_look(read(config), read(shell_config)) and face.read_bytes() == was_face
                  and not any(backups.iterdir()),
                  f"a backup cut off at the {what}: the next preset's backup works, and nothing is left of the cut one")

        # an older version's backup cut off before its config.json (its preset never went on): no desktop to go back to, so the one
        # before it is used, and alone it is none at all
        fresh()
        apply("benign")
        (backups / "99990101-000000-000000").mkdir()
        r = run(env, "--undo")
        check(r.returncode == 0 and own_look(read(config), read(shell_config)) and face.read_bytes() == PNG + b"own face",
              "a backup without a config.json is passed over: the one before it is put back")
        before = {f: f.read_bytes() for f in (config, shell_config, lockwall, face)}
        listed = json.loads(run(env, "--list", "--json").stdout)
        r = run(env, "--undo")
        check(listed["canUndo"] is False and r.returncode != 0
              and all(f.is_file() and f.read_bytes() == was for f, was in before.items()),
              "only a backup without a config.json: nothing to undo (Nexus's button is off too), nothing changed")

        # presets off shares undo's rules but for the bar: always Caelestia's, whatever was kept as your own
        fresh()
        apply("benign")
        made = next(backups.iterdir())
        edit(made / "config.json", lambda d: d.update(panelFamily="ii", end4pc=read(config)["end4pc"]))
        edit(config, change_ii)
        r = run(env, "--disable")
        ii = read(config)
        check(r.returncode == 0 and "from backup" in r.stdout and ii["panelFamily"] == "caelestia"
              and ii["end4pc"] == mod.END4PC_DEFAULTS and ii["apps"] == {"terminal": "foot"},
              "--disable with an end-4 bar kept as your own: Caelestia's bar and the defaults all the same")
    finally:
        shutil.rmtree(root, ignore_errors=True)


def test_sync():
    print("== --sync and apply on a fake clone with links in it")
    root, home, env, _ = sandbox()
    try:
        private = root / "private"  # stands for ~/Pictures/private, ~/.ssh, ...: outside the clone
        private.mkdir()
        (private / "secret.png").write_bytes(PNG + b"PRIVATE KEY")
        (private / "linked.json").write_text('{"background": {"widgets": {}}}')
        clone = root / "clone"
        (clone / "presets/good").mkdir(parents=True)
        (clone / "wall.png").write_bytes(PNG + b"wall")
        (clone / "secret.png").symlink_to(private / "secret.png")  # a wallpaper that is a link
        (clone / "wallpapers.json").write_text(json.dumps([{"filename": "wall.png"}, {"filename": "secret.png"}]))
        (clone / "presets/good/good.json").write_text('{"background": {"widgets": {}, "lockWall": "secret.png"}}')
        (clone / "presets/good/meta.json").write_text('{"avatar": "secret.png"}')
        (clone / "presets/good/preview.png").symlink_to(private / "secret.png")  # a file in a preset that is a link
        (clone / "presets/linked").symlink_to(private)  # a preset folder that is a link
        (clone / "presets/zz").symlink_to(private)  # a sibling folder apply looks for pictures in

        r = run(env, "--sync", str(clone))
        check(r.returncode == 0, f"--sync runs (exit {r.returncode}){': ' + r.stderr.strip() if r.returncode else ''}")
        library = home / ".local/share/caelestia4/presets"
        check((library / "good/good.json").is_file() and (home / "Pictures/Wallpapers/Blapples/wall.png").is_file(),
              "--sync: the clone's own preset and wallpaper copied")
        check(not (library / "linked").exists(), "--sync: a linked preset folder left out")
        check(not (library / "good/preview.png").exists(), "--sync: a linked file in a preset left out")
        check(not (home / "Pictures/Wallpapers/Blapples/secret.png").exists(), "--sync: a linked wallpaper left out")

        # applied straight from the clone: secret.png is in no folder of its own, only behind presets/zz and the
        # top-level link, and neither may be followed
        r = run(env, str(clone / "presets/good"))
        check(r.returncode == 0, f"apply from the clone runs (exit {r.returncode})")
        leaked = [p for p in home.rglob("*") if p.is_file() and b"PRIVATE KEY" in p.read_bytes()]
        check(not leaked, "apply from the clone: nothing behind a link copied"
              + (f" ({', '.join(map(str, leaked))})" if leaked else ""))

        clone2 = root / "clone2"
        clone2.mkdir()
        (clone2 / "presets").symlink_to(private)
        r = run(env, "--sync", str(clone2))
        check(r.returncode != 0 and not (library / "linked").exists(), "--sync: a presets folder that is a link refused")
    finally:
        shutil.rmtree(root, ignore_errors=True)


def test_gallery(mod, dirs):
    for d in dirs:
        print(f"== real presets in {d}")
        n, lost = 0, []  # a value left out, or a number brought into range
        for pdir in sorted(Path(d).iterdir()):
            js = mod.preset_json(pdir) if pdir.is_dir() else None
            if not js:
                continue
            try:
                doc = json.loads(js.read_text(encoding="utf-8"))
            except (OSError, ValueError) as e:
                lost.append(f"{pdir.name}: can't read it ({e})")
                continue
            n += 1
            widgets = (doc.get("background") or {}).get("widgets") or {}
            for key in mod.WIDGETS:
                if isinstance(widgets.get(key), dict):
                    _, bad, moved = mod.clean_widget(key, widgets[key])
                    lost += [f"{pdir.name}: {b}" for b in bad + moved]
        check(n > 0 and not lost, f"{n} presets, no value lost" + "".join(f"\n         {x}" for x in lost[:20]))


# --- end4pc: the preset's end-4 bar and dock ---------------------------------------------------------------------------

END4PC_TEST = REPO / "tools/tests/end4pc-config/run.py"
APPEARANCE_QML = REPO / "dots/.config/quickshell/ii/modules/common/Appearance.qml"
END4PC_BAR_DIR = REPO / "dots/.config/quickshell/ii/modules/end4pc/bar"
END4PC_STATE_QML = REPO / "dots/.config/quickshell/ii/modules/end4pc/End4PcState.qml"
# what the cleaners may lose of a real preset on purpose (the gallery check): one installed preset has a widget style
# for the bar style "false", which end4-pC itself never matches
KNOWN_LOSSES = re.compile(r"bar\.widgetStyles\[\d+\]\.mode")


def end4pc_config():
    """tools/tests/end4pc-config/run.py as a module: end4pc_defaults() and end4pc_options() read Config.qml"""
    spec = importlib.util.spec_from_file_location("end4pc_config", END4PC_TEST)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def leaves(tree, where=""):
    """{"bar.x.y": value} for a nested dict"""
    out = {}
    for k, v in tree.items():
        if isinstance(v, dict):
            out.update(leaves(v, f"{where}{k}."))
        else:
            out[f"{where}{k}"] = v
    return out


def kind_fits(kind, qml_type, default):
    """A field kind in END4PC_FIELDS is one a Config.qml property of this type (and default) holds"""
    if isinstance(kind, tuple) and kind[0] == "enum":
        types = {type(x) for x in kind[1]}
        return (types == {str} and qml_type == "string" or types == {int} and qml_type == "int") and default in kind[1]
    if isinstance(kind, tuple):
        return {"int": "int", "num": "real"}[kind[0]] == qml_type and kind[1] <= default <= kind[2]
    return {"bool": "bool", "ids": "list<string>", "pins": "list<string>", "labels": "list<string>",
            "styles": "list<var>"}.get(kind) == qml_type


def test_end4pc_schema(mod):
    print("== end4pc: END4PC_DEFAULTS and END4PC_FIELDS against Config.qml")
    cfg = end4pc_config()
    check(mod.END4PC_DEFAULTS == cfg.end4pc_defaults(),
          "END4PC_DEFAULTS is Config.qml's end4pc, leaf for leaf (refresh: tools/tests/end4pc-config/run.py "
          "--emit-defaults)")
    opts = cfg.end4pc_options()
    fields = leaves(mod.END4PC_FIELDS)
    check(set(fields) == set(opts), "END4PC_FIELDS has every end4pc key of Config.qml and no other"
          + "".join(f"\n         {k}" for k in sorted(set(fields) ^ set(opts))))
    wrong = [k for k in sorted(set(fields) & set(opts)) if not kind_fits(fields[k], *opts[k])]
    check(not wrong, "each field's kind fits its QML type, and the default is a value the field takes"
          + "".join(f"\n         {k}: {fields[k]} for {opts[k]}" for k in wrong))
    tree, info = mod.clean_end4pc({"bar": mod.END4PC_DEFAULTS["bar"], "dock": mod.END4PC_DEFAULTS["dock"]},
                                  supported=mod.BAR_ITEMS)
    check(not info["bad"] and not info["moved"] and tree == mod.END4PC_DEFAULTS,
          "Config.qml's defaults pass the cleaners whole")
    check(all(dict.get(mod.END4PC_DEFAULTS, p[0]) is not None for p in mod.END4PC_PRESET_DEFAULTS)
          and all(mod.dig(mod.END4PC_FIELDS, p) == "bool" for p in mod.END4PC_PRESET_DEFAULTS),
          "END4PC_PRESET_DEFAULTS names end4pc fields")
    # colour names: the switch in Appearance.getColorFromName, and the col* properties a widget style looks up
    text = APPEARANCE_QML.read_text(encoding="utf-8")
    m = re.search(r"function getColorFromName\(name\) \{(.*?)\n    \}", text, re.S)
    cases = set(re.findall(r'case "(\w+)":', m.group(1))) if m else set()
    check(set(mod.COLOR_NAMES) == cases, f"COLOR_NAMES are getColorFromName's names ({sorted(cases)})")
    props = set(re.findall(r"property color col(\w+)", text))
    missing = [c for c in mod.STYLE_COLORS if c != "transparent" and c[0].upper() + c[1:] not in props
               and c != "black"]
    check(not missing, f"each widget style colour is an Appearance colour ({missing or 'all'})")
    check(mod.SUPPORTED_ITEMS <= mod.BAR_ITEMS - mod.NEVER_ITEMS, "SUPPORTED_ITEMS are known bar ids never left out")
    no_file = [i for i in sorted(mod.SUPPORTED_ITEMS) if not (END4PC_BAR_DIR / f"{i[0].upper()}{i[1:]}.qml").is_file()]
    check(not no_file, "each supported id has its file in modules/end4pc/bar" + (f": {no_file}" if no_file else ""))
    # plan D4: the importer's set, BarControl's id -> file map (the only place a layout id becomes a URL, for the
    # horizontal and the vertical bar alike) and End4PcState.supportedItems (the shell's re-check of a stale config) are
    # one and the same set
    control = (END4PC_BAR_DIR / "BarControl.qml").read_text(encoding="utf-8")
    m = re.search(r"readonly property var itemFiles: \(\{(.*?)\}\)", control, re.S)
    pairs = re.findall(r'^\s*"(\w+)": "(\w+\.qml)",?\s*$', m.group(1), re.M) if m else []
    body_lines = [ln for ln in (m.group(1).splitlines() if m else []) if ln.strip()]
    qml_map = dict(pairs)
    check(m and len(pairs) == len(body_lines) == len(qml_map), "BarControl.qml's itemFiles is a plain id -> file map")
    check(set(qml_map) == mod.SUPPORTED_ITEMS, "BarControl.qml's itemFiles has exactly SUPPORTED_ITEMS"
          + (f": {sorted(set(qml_map) ^ mod.SUPPORTED_ITEMS)}" if set(qml_map) != mod.SUPPORTED_ITEMS else ""))
    wrong = [f"{i}: {f}" for i, f in sorted(qml_map.items()) if f != f"{i[0].upper()}{i[1:]}.qml"
             or not (END4PC_BAR_DIR / f).is_file()]
    check(not wrong, "each itemFiles entry is its id's own file, and it exists" + (f": {wrong}" if wrong else ""))
    nocomment = lambda t: re.sub(r"//[^\n]*", "", t)
    urls = re.findall(r"Qt\.resolvedUrl\(([^)]*)\)", nocomment(control))
    check(urls == ["root.itemFiles[name]"] and re.search(r"if \(!root\.hasItem\(name\)\) \{.*?return \"\";", control, re.S),
          "BarControl.qml builds a URL only from itemFiles, and an unknown id gives none")
    # the two bar contents turn an id into a URL only through BarControl (no path built from an id of their own)
    vertical_dir = END4PC_BAR_DIR.parent / "verticalBar"
    for f in (END4PC_BAR_DIR / "BarContent.qml", vertical_dir / "VerticalBarContent.qml"):
        t = nocomment(f.read_text(encoding="utf-8"))
        check("Qt.resolvedUrl" not in t and "itemFiles" not in t and "BarControl.getWidgetUrl(" in t,
              f"{f.name} gets item URLs only from BarControl.getWidgetUrl")
    vc = nocomment((vertical_dir / "VerticalBarContent.qml").read_text(encoding="utf-8"))
    sources = re.findall(r"(?:source|setSource)\s*[:(]\s*([^\n]*)", vc)
    check(sources == ["BarControl.getWidgetUrl(group.modelData.name),"]
          and "BarControl.verticalProps(group.modelData.name)" in vc,
          "VerticalBarContent loads each item from the map's URL, with vertical: true passed to the item itself")
    # the ids the vertical bar makes with vertical: true are exactly the item files that declare the property (an
    # initial property an item lacks would warn; one left out would draw horizontally in the vertical bar)
    m = re.search(r"readonly property list<string> verticalItems: \[(.*?)\]", control, re.S)
    listed = set(re.findall(r'"(\w+)"', m.group(1))) if m else None
    def has_vertical(path):
        # its own declaration, or its root type's (a file beside it or in modules/end4pc/widgets)
        text = path.read_text(encoding="utf-8")
        if re.search(r"^\s*property bool vertical\s*:", text, re.M):
            return True
        base = re.search(r"^(\w+) \{", text, re.M)
        for d in (path.parent, END4PC_BAR_DIR.parent / "widgets"):
            if base and (d / f"{base.group(1)}.qml").is_file() and d / f"{base.group(1)}.qml" != path:
                return has_vertical(d / f"{base.group(1)}.qml")
        return False
    declares = {i for i, f in qml_map.items() if has_vertical(END4PC_BAR_DIR / f)}
    check(listed == declares and listed <= mod.SUPPORTED_ITEMS,
          "BarControl.verticalItems is exactly the items with a `vertical` property (their own or their root type's)"
          + ("" if listed == declares else f": {sorted((listed or set()) ^ declares)}"))
    state = END4PC_STATE_QML.read_text(encoding="utf-8")
    m = re.search(r"readonly property list<string> supportedItems: \[(.*?)\]", state, re.S)
    listed = re.findall(r'"(\w+)"', m.group(1)) if m else None
    check(listed is not None and len(listed) == len(set(listed)) and set(listed) == mod.SUPPORTED_ITEMS,
          "End4PcState.supportedItems is exactly SUPPORTED_ITEMS"
          + (f": {sorted(set(listed or []) ^ mod.SUPPORTED_ITEMS)}" if set(listed or []) != mod.SUPPORTED_ITEMS else ""))
    # the ids that are not a bar on their own: the importer's and the shell's re-check skip the same ones
    m = re.search(r"readonly property list<string> separatorItems: \[(.*?)\]", state, re.S)
    listed = re.findall(r'"(\w+)"', m.group(1)) if m else None
    check(listed is not None and set(listed) == mod.SEPARATOR_ITEMS == {"divisor"}
          and mod.SEPARATOR_ITEMS <= mod.SUPPORTED_ITEMS and re.search(r"!root\.listHas\(root\.separatorItems, ", state),
          "End4PcState.separatorItems is exactly SEPARATOR_ITEMS (divisor) and hasItems skips them")
    check("docktoPanel" in mod.SUPPORTED_ITEMS and mod.DOCK_SUPPORTED, "the dock and docktoPanel are ported")
    check("dynamicIsland" in mod.SUPPORTED_ITEMS, "the dynamic island is ported")
    check("liveWallpaper" not in mod.SUPPORTED_ITEMS, "not ported: liveWallpaper")
    # the island is drawn in a horizontal bar's middle only: the importer (MIDDLE_ONLY_ITEMS) and the shell's re-check
    # (BarControl.middleOnlyItems, through allowedIn in both bar contents) name the same ids
    m = re.search(r"readonly property list<string> middleOnlyItems: \[(.*?)\]", control, re.S)
    listed = set(re.findall(r'"(\w+)"', m.group(1))) if m else None
    check(listed == mod.MIDDLE_ONLY_ITEMS == {"dynamicIsland"} and "dynamicIsland" not in re.search(
              r"readonly property list<string> verticalItems: \[(.*?)\]", control, re.S).group(1),
          "BarControl.middleOnlyItems is exactly MIDDLE_ONLY_ITEMS (the island), and the vertical bar never makes it")
    for f in (END4PC_BAR_DIR / "BarContent.qml", vertical_dir / "VerticalBarContent.qml"):
        t = nocomment(f.read_text(encoding="utf-8"))
        flag = "false" if f.name == "BarContent.qml" else "true"
        check(f"BarControl.allowedIn(name, section, {flag})" in t
              and all(f'filterLayout(root.conf.layouts.{n}, "{n}")' in t for n in mod.LAYOUTS),
              f"{f.name} filters each section through BarControl.allowedIn (vertical bar: {flag})")
    check(mod.VERTICAL_SUPPORTED is True, "the vertical bar is ported (VERTICAL_SUPPORTED)")
    check(mod.REPEATABLE_ITEMS | mod.MIDDLE_ONLY_ITEMS <= mod.BAR_ITEMS, "the layout rules name known ids")
    check(("panelFamily",) in mod.OWN_II and ("end4pc",) in mod.OWN_II and mod.OWN_DEFAULTS["panelFamily"] == "caelestia"
          and mod.OWN_DEFAULTS["end4pc"] == mod.END4PC_DEFAULTS, "presets off owns panelFamily and end4pc")


def test_end4pc_values(mod):
    print("== end4pc: values")
    corner = ("enum", (0, 1, 2, 3, 4, 5, 6))
    good = [(corner, 0), (corner, 6), (("enum", mod.BORDERLESS), "transparent"), (("int", 1, 20), 5),
            (("int", 1, 20), 10**6), ("ids", ["media"] * 12), ("ids", []), ("pins", ["x"] * 32), ("styles", []),
            ("labels", ["1", "二", "I"]), ("labels", [])]
    bad = [(corner, 99), (corner, 1.0), (corner, True), (corner, "1"), (corner, math.nan), (corner, None),
           (("enum", mod.BORDERLESS), "<img>"), (("enum", mod.BORDERLESS), ["pills"]), (("enum", mod.COLOR_NAMES), "$(id)"),
           (("int", 1, 20), 2.5), (("int", 1, 20), True), (("int", 1, 20), 10**400), (("int", 1, 20), math.inf),
           ("ids", ["media"] * 13), ("ids", "media"), ("pins", ["x"] * 33), ("pins", "kitty"), ("styles", [{}] * 65),
           ("styles", {}), ("labels", ["<img src=x>"]), ("labels", ["&#60;b&#62;"]), ("labels", ["a\nb"]),
           ("labels", ["x" * 17]), ("labels", ["1"] * 21), ("labels", [1]), ("labels", "12"),
           # not one plain line: separators Qt breaks on, a C1 control, a direction override, zero-width characters
           ("labels", ["a\u2028b"]), ("labels", ["a\u2029b"]), ("labels", ["\x85x"]), ("labels", ["\u202eevil"]),
           ("labels", ["\u200b" * 16]), ("labels", ["a\ufeff"]), ("labels", ["a\tb"])]
    check(all(mod.good_value(k, v) for k, v in good), f"{len(good)} good values taken")
    taken = [(k, v) for k, v in bad if mod.good_value(k, v)]
    check(not taken, f"{len(bad)} bad values refused" + (f" (taken: {taken})" if taken else ""))
    kept, wrong = mod.clean_pins(["kitty", "org.kde.dolphin", "../../bin/sh", "poweroff;rm", "$(id)", "/bin/sh",
                                  "a..b", "", "-rf", ".hidden", "x" * 129, 5, None, "kitty", "code-oss", "c++"])
    check(kept == ["kitty", "org.kde.dolphin", "code-oss", "c++"] and wrong == list(range(2, 13)),
          "pins: app ids kept once, paths, shell characters and the rest left out by index")
    check(mod.clean_pins(["kitty"] * 33) == (None, []) and mod.clean_pins("kitty") == (None, []),
          "pins: more than 32, or not a list, refused whole")
    bad_, moved = [], []
    many = [{"widget": "media", "mode": "pills", "color": "primary"}] * 64
    check(len(mod.clean_styles(many, bad_, moved)) == 1 and not bad_, "styles: one entry per widget and bar style")
    _, info = mod.clean_end4pc({"bar": {"widgetStyles": many + [{}]}})
    check(info["bad"] == ["bar.widgetStyles"], "styles: more than 64 refused whole")
    styles = mod.clean_styles([
        {"widget": "powerButton", "mode": "pills", "color": "errorContainer", "radius": 500, "exec": "id"},
        {"widget": "../x", "mode": "pills"}, {"widget": "media", "mode": "false"}, {"widget": "media"},
        {"widget": "aiUsage", "mode": "pills"}, {"widget": ["media"], "mode": "pills"}, "PWNED",
        {"widget": "media", "mode": "pills", "color": "$(id)", "borderColor": "colPrimary", "padding": math.nan}],
        bad_, moved)
    check(styles == [{"widget": "powerButton", "mode": "pills", "color": "errorContainer", "radius": 100},
                     {"widget": "media", "mode": "pills"}],
          "styles: unknown fields dropped quietly, bad colours and numbers dropped, radius brought into range")
    check(bad_ == ["bar.widgetStyles[1].widget", "bar.widgetStyles[2].mode", "bar.widgetStyles[3]",
                   "bar.widgetStyles[5].widget", "bar.widgetStyles[6]", "bar.widgetStyles[7].color",
                   "bar.widgetStyles[7].borderColor", "bar.widgetStyles[7].padding"] and len(moved) == 1,
          "styles: each bad entry said by index, aiUsage's quietly left out")


def fixture(name):
    return json.loads((HERE / "fixtures" / name / f"{name}.json").read_text(encoding="utf-8"))


def test_end4pc_clean(mod):
    print("== end4pc: the cleaners on the fixtures")
    every = mod.BAR_ITEMS - mod.NEVER_ITEMS
    benign = fixture("benign")
    tree, info = mod.clean_end4pc(benign, supported=every)
    check(not info["bad"] and not info["moved"] and not info["unported"], "benign: nothing left out with every id ported")
    lay = tree["bar"]["layouts"]
    check(lay == benign["bar"]["layouts"], "benign: the layouts whole, visualizer and divisor twice")
    expect = leaves(mod.END4PC_DEFAULTS)
    expect["dock.showPreviews"] = False
    for path, value in leaves({"bar": benign["bar"], "dock": benign["dock"]}).items():
        if path in expect:
            expect[path] = value
    expect["bar.widgetStyles"] = benign["bar"]["widgetStyles"][:2]
    got = leaves(tree)
    check(got == expect, "benign: every value it sets taken, every other one the default"
          + "".join(f"\n         {k}: {got.get(k)!r} != {expect.get(k)!r}" for k in sorted(set(got) | set(expect))
                    if got.get(k) != expect.get(k)))
    check("screenList" not in tree["bar"] and "weather" not in tree["bar"] and "aiUsage" not in tree["bar"]
          and "topLeftIcon" not in tree["bar"] and "preferredPlayer" not in tree["bar"]["media"]
          and "isRecording" not in tree["bar"]["utilButtons"] and "ignoredAppRegexes" not in tree["dock"],
          "benign: the keys never taken from presets left out")
    check(mod.bar_family({}, benign, tree, info["unported"]) == ("ii", ""), "benign: end-4's bar once its ids are ported")
    check(mod.bar_family({"background": {"presetsEnabled": False}}, benign, tree, [])[0] == "caelestia",
          "benign: Caelestia's bar with presets off")
    vertical = {**benign, "bar": {**benign["bar"], "vertical": True}}
    vtree, vinfo = mod.clean_end4pc(vertical, supported=every)
    check(vtree["bar"]["vertical"] is True and mod.bar_family({}, vertical, vtree, []) == ("ii", "")
          and mod.bar_family({}, vertical, vtree, [], vertical_supported=False)
          == ("caelestia", "its vertical bar isn't ported yet"),
          "vertical: end-4's (vertical) bar, \"ii\" (and Caelestia's only with the vertical bar switched off)")
    check(mod.bar_family({"background": {"presetsEnabled": False}}, vertical, vtree, [])[0] == "caelestia",
          "vertical: Caelestia's bar with presets off")

    tree, info = mod.clean_end4pc(benign)  # the real SUPPORTED_ITEMS
    check(all(set(tree["bar"]["layouts"][k]) <= mod.SUPPORTED_ITEMS for k in mod.LAYOUTS),
          "benign, real set: no id the shell can't draw reaches the layouts")
    check(set(info["unported"]) == set(sum(benign["bar"]["layouts"].values(), [])) - mod.SUPPORTED_ITEMS,
          "benign, real set: the ids not ported yet said, each once")
    if not mod.SUPPORTED_ITEMS:
        check(mod.bar_family({}, benign, tree, info["unported"]) == ("caelestia", "its bar items aren't ported yet"),
              "benign, real set: Caelestia's bar while nothing is ported")

    evil = fixture("malicious")
    evil["bar"]["cornerStyle"] = math.nan
    tree, info = mod.clean_end4pc(evil, supported=every)
    text = json.dumps(tree)
    check("PWNED" not in text and "tracker.invalid" not in text and "NaN" not in text and "Infinity" not in text
          and "(a+)" not in text, "malicious: no command, path, URL, regex, NaN or inf in end4pc")
    check(tree["bar"]["layouts"] == {"leftLayout": ["media"], "middleLayout": ["clockWidget"], "rightLayout": []},
          "malicious: only known ids, once each, the island nowhere but the middle")
    check(tree["dock"]["pinnedApps"] == ["kitty"] and tree["dock"]["position"] == "bottom"
          and tree["dock"]["style"] == "float" and tree["dock"]["iconSize"] == 33,
          "malicious: dock pins only app ids; top, a style and a size of the wrong kind left at their defaults")
    check(tree["bar"]["cornerStyle"] == 0 and tree["bar"]["borderless"] == "pills" and tree["bar"]["vertical"] is False
          and tree["bar"]["frameColor"] == "black" and tree["bar"]["dynamicIsland"]["leftWidget"] == "none"
          and tree["bar"]["dynamicIsland"]["rightWidget"] == "none" and tree["bar"]["workspaces"]["numberMap"] == ["1", "2"]
          and tree["bar"]["widgetStyles"] == [] and tree["bar"]["frameThickness"] == 4,
          "malicious: bad enums, markup, NaN and inf left at their defaults")
    check(tree["bar"]["workspaces"]["shown"] == 20 and tree["bar"]["media"]["maxWidth"] == 50,
          "malicious: whole numbers out of range brought to their ends")
    check("leftWidgets" not in tree["bar"]["dynamicIsland"] and "centerLayout" not in tree["bar"]["layouts"],
          "malicious: keys end4pc hasn't got left out")
    for said in ("bar.cornerStyle", "bar.borderless", "bar.vertical", "bar.frameColor", "bar.groupColor",
                 "bar.frameThickness", "bar.dynamicIsland.leftWidget", "bar.dynamicIsland.rightWidget",
                 "bar.layouts.leftLayout[0]", "bar.layouts.leftLayout[1]", "bar.layouts.leftLayout[2]",
                 "bar.layouts.leftLayout[3]", "bar.layouts.leftLayout[4]", "bar.layouts.leftLayout[5]",
                 "bar.layouts.middleLayout[2]", "bar.layouts.rightLayout", "bar.widgetStyles",
                 "bar.workspaces.numberMap", "bar.workspaces.style", "bar.workspaces.showNumberDelay",
                 "bar.utilButtons.showScreenRecord", "bar.tooltips.style", "dock.position", "dock.style",
                 "dock.iconSize", "dock.pinnedApps[0]", "dock.pinnedApps[1]", "dock.pinnedApps[2]",
                 "dock.pinnedApps[4]", "dock.pinnedApps[5]", "dock.pinnedApps[6]"):
        check(said in info["bad"], f"malicious: {said} said to be left out")
    check("bar.layouts.leftLayout[6]" not in info["bad"] and not any("PWNED" in b for b in info["bad"]),
          "malicious: the reports name places, never the preset's text")
    check(mod.bar_family({}, evil, tree, info["unported"])[0] == "ii",
          "malicious, every id ported: end-4's bar from what's left (cleaned), as the preset asks")
    tree, info = mod.clean_end4pc(evil)
    check(mod.bar_family({}, evil, tree, info["unported"])[0] == "ii"
          and tree["bar"]["layouts"] == {"leftLayout": ["media"], "middleLayout": ["clockWidget"], "rightLayout": []},
          "malicious, real set: end-4's bar from the two known ids left (media, clockWidget)")
    core = {"panelFamily": "ii", "bar": {"layouts": {"leftLayout": ["workspaces", "divisor", "media"],
                                                       "middleLayout": ["clockWidget"],
                                                       "rightLayout": ["sysTray", "systemIcons", "divisor"]}}}
    tree, info = mod.clean_end4pc(core)
    check(mod.bar_family({}, core, tree, info["unported"]) == ("ii", "") and not info["unported"] and not info["bad"]
          and tree["bar"]["layouts"] == core["bar"]["layouts"], "only ported ids, real set: end-4's bar, every id kept")
    later = {"panelFamily": "ii", "bar": {"layouts": {"leftLayout": [], "middleLayout": ["liveWallpaper"],
                                                        "rightLayout": []}}}
    tree, info = mod.clean_end4pc(later)
    check(mod.bar_family({}, later, tree, info["unported"]) == ("caelestia", "its bar items aren't ported yet")
          and info["unported"] == ["liveWallpaper"],
          "only ids not ported yet, real set: Caelestia's bar, the ids said")
    # the dynamic island (PR9): a preset whose bar is the island alone gets end-4's bar, with the island kept in the
    # middle and its side widgets taken through their enums
    island = {"panelFamily": "ii", "bar": {"layouts": {"leftLayout": [], "middleLayout": ["dynamicIsland"], "rightLayout": []},
                                           "dynamicIsland": {"leftWidget": "clockWidget", "rightWidget": "systemIcons",
                                                             "showMediaControls": False, "visualizerStyle": "dots"}}}
    tree, info = mod.clean_end4pc(island)
    check(mod.bar_family({}, island, tree, info["unported"]) == ("ii", "") and not info["bad"] and not info["unported"]
          and tree["bar"]["layouts"]["middleLayout"] == ["dynamicIsland"]
          and tree["bar"]["dynamicIsland"] == island["bar"]["dynamicIsland"],
          "island preset, real set: end-4's bar (\"ii\"), the island in the middle and its settings taken")
    check(mod.bar_family({"background": {"presetsEnabled": False}}, island, tree, [])[0] == "caelestia",
          "island preset: Caelestia's bar with presets off")
    # anywhere but a horizontal bar's middle the island is left out and said, never moved: then a bar of the island
    # alone is no bar
    for name in ("leftLayout", "rightLayout"):
        doc = {"panelFamily": "ii", "bar": {"layouts": {name: ["dynamicIsland"]}}}
        tree, info = mod.clean_end4pc(doc)
        check(f"bar.layouts.{name}[0]" in info["bad"] and all(not v for v in tree["bar"]["layouts"].values())
              and mod.bar_family({}, doc, tree, info["unported"]) == ("caelestia", "its bar has no items"),
              f"the island in {name}: left out and said, and no end-4 bar from it")
    doc = {"panelFamily": "ii", "bar": {"vertical": True, "layouts": {"middleLayout": ["dynamicIsland", "clockWidget"]}}}
    tree, info = mod.clean_end4pc(doc)
    check("bar.layouts.middleLayout[0]" in info["bad"] and tree["bar"]["layouts"]["middleLayout"] == ["clockWidget"]
          and mod.bar_family({}, doc, tree, info["unported"]) == ("ii", ""),
          "the island in a vertical bar's middle: left out and said (the vertical bar has no island), the rest kept")
    doc = {"panelFamily": "ii", "bar": {"layouts": {"middleLayout": ["dynamicIsland", "dynamicIsland"]}}}
    tree, info = mod.clean_end4pc(doc)
    check(tree["bar"]["layouts"]["middleLayout"] == ["dynamicIsland"] and "bar.layouts.middleLayout[1]" in info["bad"],
          "the island at most once")
    # the island is on every end-4 preset, but the shell adds it at run time (End4PcState.withIsland): the importer
    # never writes it into a middle that lacks it, so the preset's layout stays the preset's
    doc = {"panelFamily": "ii", "bar": {"layouts": {"leftLayout": ["workspaces"], "middleLayout": ["clockWidget", "sysTray"],
                                                    "rightLayout": []}}}
    tree, info = mod.clean_end4pc(doc)
    check(tree["bar"]["layouts"]["middleLayout"] == ["clockWidget", "sysTray"] and not info["bad"]
          and all("dynamicIsland" not in v for v in tree["bar"]["layouts"].values()),
          "a middle without the island: written as the preset has it (the shell adds the island, not the importer)")
    doc = {"panelFamily": "ii", "bar": {"layouts": {"middleLayout": ["dynamicIsland"]},
                                        "dynamicIsland": {"leftWidget": "../x", "rightWidget": "Bar.qml"}}}
    tree, info = mod.clean_end4pc(doc)
    check(tree["bar"]["dynamicIsland"]["leftWidget"] == "none" and tree["bar"]["dynamicIsland"]["rightWidget"] == "none"
          and {"bar.dynamicIsland.leftWidget", "bar.dynamicIsland.rightWidget"} <= set(info["bad"]),
          "the island's side widgets: names outside their enums left at none and said")
    check(mod.clean_end4pc({"bar": "PWNED", "dock": ["x"]})[1]["bad"] == ["bar", "dock"],
          "a bar or dock that isn't an object said, and the defaults written")

    nobar = fixture("nobar")
    tree, info = mod.clean_end4pc(nobar, supported=every)
    check(mod.bar_family({}, nobar, tree, info["unported"]) == ("caelestia", "the preset has no end-4 bar"),
          "nobar: panelFamily waffle gives Caelestia's bar, whatever its bar holds")
    for doc in ({"panelFamily": "ii"}, {"panelFamily": "ii", "bar": []}, {"bar": benign["bar"]}):
        tree, info = mod.clean_end4pc(doc, supported=every)
        check(mod.bar_family({}, doc, tree, info["unported"])[0] == "caelestia",
              f"no end-4 bar: {sorted(doc)} gives Caelestia's bar")
    doc = {"panelFamily": "ii", "bar": {"layouts": {"leftLayout": ["aiUsage"]}}}
    tree, info = mod.clean_end4pc(doc, supported=every)
    check(mod.bar_family({}, doc, tree, info["unported"]) == ("caelestia", "its bar has no items") and not info["bad"],
          "a bar of only aiUsage (never taken) is no bar")
    # divisors draw only the dots between items: a layout of them alone is no bar, with or without unported ids beside
    dots = {"panelFamily": "ii", "bar": {"layouts": {"leftLayout": ["divisor"], "middleLayout": ["divisor", "divisor"]}}}
    tree, info = mod.clean_end4pc(dots, supported=mod.SUPPORTED_ITEMS)
    check(mod.bar_family({}, dots, tree, info["unported"]) == ("caelestia", "its bar has no items")
          and tree["bar"]["layouts"]["middleLayout"] == ["divisor", "divisor"],
          "a bar of only divisors is no bar (the layouts are kept as they are)")
    dots["bar"]["layouts"]["rightLayout"] = ["liveWallpaper"]
    tree, info = mod.clean_end4pc(dots, supported=mod.SUPPORTED_ITEMS)
    check(mod.bar_family({}, dots, tree, info["unported"]) == ("caelestia", "its bar items aren't ported yet"),
          "divisors beside unported ids only: no bar, because the rest isn't ported yet")
    for real in ("visualizer", "sysTray"):
        one = {"panelFamily": "ii", "bar": {"layouts": {"leftLayout": ["divisor", real]}}}
        tree, info = mod.clean_end4pc(one, supported=mod.SUPPORTED_ITEMS)
        check(mod.bar_family({}, one, tree, info["unported"]) == ("ii", ""),
              f"a divisor and {real} is a bar ({real} is a real item, even while it draws nothing)")
    check(mod.preset_bar(benign) == "end4" and mod.preset_bar(vertical) == "end4" and mod.preset_bar(nobar) == "caelestia"
          and mod.preset_bar(doc) == "caelestia" and mod.preset_bar([]) == "caelestia"
          and mod.preset_bar(evil) == "end4",
          "--list's bar: the bar applying the preset gives (end4 / caelestia)")
    # the tag must agree with the apply: a bar whose only real item is never ported (liveWallpaper) gets Caelestia's
    live = {"panelFamily": "ii", "bar": {"layouts": {"leftLayout": ["divisor"], "middleLayout": ["liveWallpaper"]}}}
    check(mod.preset_bar(live) == "caelestia", "--list's bar: only unported items is tagged caelestia, as apply gives")


def install_fixture(home, name, doc=None):
    """A fixture (or doc as its json) installed into the fake HOME's library, so apply finds its kept pins"""
    dst = home / ".local/share/caelestia4/presets" / name
    dst.mkdir(parents=True, exist_ok=True)
    (dst / "meta.json").write_text('{"mode": "dark"}\n')
    (dst / f"{name}.json").write_text(json.dumps(doc if doc is not None else fixture(name)))
    return dst


def test_end4pc_apply(mod):
    print("== end4pc: applied in a fake HOME (apply, presets off and on, undo, kept pins)")
    root, home, env, log = sandbox()
    config = home / ".config/illogical-impulse/config.json"
    pins_file = home / ".local/state/caelestia4/dock-pins.json"
    defaults = mod.END4PC_DEFAULTS
    try:
        # the owner's own bar settings, which no preset may touch
        own = {"apps": {"terminal": "kitty"}, "bar": {"weather": {"city": "Hue", "enable": True}, "borderless": False},
               "media": {"preferredPlayer": "spotify"},
               "background": {USE: True, DECIDED: True}}  # with its layout too: what is said of the bar below is that
        config.write_text(json.dumps(own))
        benign = fixture("benign")
        install_fixture(home, "benign")
        r = run(env, "benign")
        ii = json.loads(config.read_text())
        check(r.returncode == 0, f"benign applies (exit {r.returncode}){': ' + r.stderr.strip() if r.returncode else ''}")
        check(ii["bar"] == own["bar"] and ii["media"] == own["media"], "the owner's bar, weather and player untouched")
        check(set(leaves(ii["end4pc"])) == set(leaves(defaults)),
              "benign: the whole end4pc tree written")
        check(ii["end4pc"]["bar"]["cornerStyle"] == 1 and ii["end4pc"]["dock"]["position"] == "left"
              and ii["end4pc"]["dock"]["pinnedApps"] == benign["dock"]["pinnedApps"], "benign: its values taken")
        lay = benign["bar"]["layouts"]
        check(ii["panelFamily"] == "ii" and ii["end4pc"]["bar"]["layouts"] == lay,
              "benign: end-4's bar with every id (docktoPanel too), in its order")
        check(ii["end4pc"]["dock"]["enable"] is True and ii["end4pc"]["dock"]["showPreviews"] is True,
              "benign: dock.enable with an end-4 bar gives a dock (with the previews it asks for)")
        check("+ end-4 bar (14 items), dock" in r.stdout and "(your pins)" not in r.stdout
              and "not ported yet" not in r.stdout and "(not a value this shell takes)" not in r.stdout,
              "benign: the bar and its dock said, nothing said to be left out or not ported")
        check("bar layout" not in r.stdout and "the dock's ignore list" in r.stdout,
              "the not-taken line names what of the bar stays the owner's")

        # A then B: B sets fewer keys, and gets the defaults for the rest, not A's
        lean = {"panelFamily": "ii", "background": {"widgets": {}},
                "bar": {"layouts": {"leftLayout": ["media"], "middleLayout": [], "rightLayout": []}},
                "dock": {"enable": True}}
        install_fixture(home, "lean", lean)
        r = run(env, "lean")
        ii = json.loads(config.read_text())
        check(ii["end4pc"]["bar"]["cornerStyle"] == defaults["bar"]["cornerStyle"]
              and ii["end4pc"]["dock"]["position"] == "bottom" and ii["end4pc"]["dock"]["showPreviews"] is False
              and ii["end4pc"]["bar"]["widgetStyles"] == [] and ii["end4pc"]["bar"]["showFrame"] is False
              and ii["end4pc"]["dock"]["pinnedApps"] == defaults["dock"]["pinnedApps"],
              "A then B: nothing of A's bar or dock stays (B gets the defaults, and no previews unless it asks)")

        # a vertical preset (11 of the 57 in end4-pCpresets): end-4's vertical bar, panelFamily "ii" like any other
        upright = {"panelFamily": "ii", "background": {"widgets": {}},
                   "bar": {"vertical": True, "bottom": True,
                           "layouts": {"leftLayout": ["workspaces"], "middleLayout": ["clockWidget"], "rightLayout": []}}}
        install_fixture(home, "upright", upright)
        r = run(env, "upright")
        ii = json.loads(config.read_text())
        check(r.returncode == 0 and ii["panelFamily"] == "ii" and ii["end4pc"]["bar"]["vertical"] is True
              and ii["end4pc"]["bar"]["bottom"] is True and "+ end-4 bar (2 items)" in r.stdout
              and "vertical bar isn't ported" not in r.stdout,
              "vertical: applied, it gets end-4's (vertical, right-hand) bar: panelFamily \"ii\"")

        log.unlink(missing_ok=True)
        shutil.copytree(HERE / "fixtures/malicious", root / "presets/malicious")
        r = run(env, str(root / "presets/malicious"))  # from a folder: NaN and the like are the cleaners' tests
        text = config.read_text()
        ii = json.loads(text)
        check(r.returncode == 0 and "PWNED" not in text and "tracker.invalid" not in text and "(a+)" not in text,
              "malicious: nothing of its bar or dock reaches the config")
        check(ii["panelFamily"] == "ii" and ii["end4pc"]["bar"]["layouts"]
              == {"leftLayout": ["media"], "middleLayout": ["clockWidget"], "rightLayout": []}
              and ii["end4pc"]["dock"]["enable"] is True and ii["end4pc"]["dock"]["position"] == "bottom"
              and ii["end4pc"]["dock"]["pinnedApps"] == ["kitty"]
              and "+ end-4 bar (2 items), dock" in r.stdout,
              "malicious: end-4's bar from only its two known ids, and a dock at the bottom with only the app-id pin")
        bar_lines = [ln for ln in r.stdout.splitlines() if re.match(r"  [-+] (bar|dock|Caelestia bar|end-4 bar)", ln)]
        check(bar_lines and not any("PWNED" in ln or "tracker.invalid" in ln for ln in bar_lines),
              "malicious: none of its text in what's said of the bar and dock")

        install_fixture(home, "nobar")
        r = run(env, "nobar")
        ii = json.loads(config.read_text())
        bar_line = next((ln for ln in r.stdout.splitlines() if "Caelestia bar" in ln), "")
        check(ii["panelFamily"] == "caelestia" and ii["end4pc"]["dock"]["enable"] is False
              and "+ Caelestia bar (the preset has no end-4 bar)" in r.stdout and "dock" not in bar_line,
              "nobar: Caelestia's bar and no dock, though it sets dock.enable (never a dock beside Caelestia's bar)")

        # presets off: Caelestia's bar and the defaults, even with a preset's values in the file
        ii["panelFamily"] = "ii"
        ii["end4pc"]["dock"]["position"] = "left"
        config.write_text(json.dumps(ii))
        r = run(env, "--disable")
        ii = json.loads(config.read_text())
        check(r.returncode == 0 and ii["panelFamily"] == "caelestia" and ii["end4pc"] == defaults,
              "--disable: Caelestia's bar and the whole defaults tree")
        check(ii["bar"] == own["bar"] and ii["media"] == own["media"], "--disable: the owner's bar settings untouched")
        r = run(env, "--enable")
        ii = json.loads(config.read_text())
        check(r.returncode == 0 and "nobar again" in r.stdout and ii["end4pc"]["dock"]["pinnedApps"] == ["kitty"],
              "--enable: the preset that was on applied again, its end4pc with it")

        run(env, "benign")
        before = json.loads(config.read_text())
        run(env, "lean")
        r = run(env, "--undo")
        ii = json.loads(config.read_text())
        check(r.returncode == 0 and ii["end4pc"] == before["end4pc"] and ii["panelFamily"] == before["panelFamily"],
              "--undo: the end4pc and panelFamily from before the last apply")
        # a backup from before presets set the bar: the keys come back as Caelestia's bar and the defaults
        backups = sorted((home / ".local/state/caelestia4/preset-backups").iterdir())
        old = json.loads((backups[-1] / "config.json").read_text())
        old.pop("panelFamily", None)
        old.pop("end4pc", None)
        (backups[-1] / "config.json").write_text(json.dumps(old))
        r = run(env, "--undo")
        ii = json.loads(config.read_text())
        check(r.returncode == 0 and ii["panelFamily"] == "caelestia" and ii["end4pc"] == defaults,
              "--undo to a backup without them: Caelestia's bar and the defaults written out")

        # the dock pins kept per preset
        r = run(env, "--set-pins", "benign", "kitty", "org.gnome.Nautilus", "kitty")
        check(r.returncode == 0 and json.loads(pins_file.read_text()) == {
            "version": 1, "presets": {"benign": ["kitty", "org.gnome.Nautilus"]}}, "--set-pins: kept, once each")
        r = run(env, "benign")
        ii = json.loads(config.read_text())
        check(ii["end4pc"]["dock"]["pinnedApps"] == ["kitty", "org.gnome.Nautilus"], "apply: the kept pins over its own")
        check(ii["panelFamily"] == "ii" and ii["end4pc"]["dock"]["enable"] is True and "dock (your pins)" in r.stdout,
              "apply with kept pins: end-4's bar and its dock, said to use your pins")
        run(env, "lean")
        ii = json.loads(config.read_text())
        check(ii["end4pc"]["dock"]["pinnedApps"] == defaults["dock"]["pinnedApps"], "another preset: not those pins")
        kept = pins_file.read_text()
        for bad in (["../../bin/sh"], ["poweroff;rm"], ["kitty", "$(id)"], ["/usr/bin/kitty"], ["a..b"],
                    ["x"] * 33, [""]):
            r = run(env, "--set-pins", "benign", *bad)
            check(r.returncode != 0 and pins_file.read_text() == kept,
                  f"--set-pins refuses {bad[0][:20]!r}{' x33' if len(bad) == 33 else ''}, and keeps the file as it was")
        r = run(env, "--set-pins", "benign", "poweroff;rm")
        check("poweroff" not in r.stdout + r.stderr, "--set-pins: a refused pin isn't echoed")
        for name in ("not-installed", "../benign", ".hidden"):
            r = run(env, "--set-pins", name, "kitty")
            check(r.returncode != 0 and pins_file.read_text() == kept, f"--set-pins refuses preset {name!r}")
        r = run(env, "--set-pins", "benign")
        check(r.returncode == 0 and json.loads(pins_file.read_text())["presets"]["benign"] == [],
              "--set-pins with no app: an empty dock kept")
        run(env, "benign")
        check(json.loads(config.read_text())["end4pc"]["dock"]["pinnedApps"] == [], "apply: the empty dock kept")
        r = run(env, "--reset-pins", "benign")
        run(env, "benign")
        check(r.returncode == 0 and json.loads(config.read_text())["end4pc"]["dock"]["pinnedApps"]
              == benign["dock"]["pinnedApps"], "--reset-pins: its own pins again")
        # kept pins never bring a dock beside Caelestia's bar: nobar keeps them, but still gets no dock
        run(env, "--set-pins", "nobar", "firefox")
        r = run(env, "nobar")
        ii = json.loads(config.read_text())
        check(ii["panelFamily"] == "caelestia" and ii["end4pc"]["dock"]["enable"] is False
              and ii["end4pc"]["dock"]["pinnedApps"] == ["firefox"] and "dock" not in r.stdout.split("Caelestia bar")[1].splitlines()[0],
              "kept pins on a preset without an end-4 bar: written, but no dock")
        run(env, "--reset-pins", "nobar")

        # a store edited by hand: bad entries left out whole, the good ones kept
        pins_file.write_text(json.dumps({"version": 1, "presets": {
            "benign": ["kitty", "../../bin/sh"], "lean": ["firefox"], "../x": ["kitty"], "nobar": "kitty",
            "x" * 300: ["kitty"], "big": ["kitty"] * 33}}))
        r = run(env, "lean")
        ii = json.loads(config.read_text())
        check(ii["end4pc"]["dock"]["pinnedApps"] == ["firefox"] and "entries left out" in r.stderr,
              "a store edited by hand: the good entry used, the bad ones said")
        run(env, "benign")
        check(json.loads(config.read_text())["end4pc"]["dock"]["pinnedApps"] == benign["dock"]["pinnedApps"],
              "a store edited by hand: a preset with a bad pin keeps its own pins")
        for content in ("not json", json.dumps({"version": 2, "presets": {"benign": ["firefox"]}}),
                        json.dumps(["benign"]), " " * (2 << 20),
                        json.dumps({"version": True, "presets": {"benign": ["firefox"]}}),
                        json.dumps({"version": 1.0, "presets": {"benign": ["firefox"]}})):
            pins_file.write_text(content)
            r = run(env, "benign")
            check(r.returncode == 0 and json.loads(config.read_text())["end4pc"]["dock"]["pinnedApps"]
                  == benign["dock"]["pinnedApps"], f"a broken store ({content[:12].strip() or 'huge'!r}): its own pins")
        pins_file.unlink()
        pins_file.symlink_to("/dev/zero")
        r = run(env, "benign")
        check(r.returncode == 0 and json.loads(config.read_text())["end4pc"]["dock"]["pinnedApps"]
              == benign["dock"]["pinnedApps"], "a store that is a link to a device: not read (and no hang)")
        pins_file.unlink()
        os.mkfifo(pins_file)
        r = run(env, "benign")  # opened without waiting for a writer: run()'s timeout would fail this otherwise
        check(r.returncode == 0 and json.loads(config.read_text())["end4pc"]["dock"]["pinnedApps"]
              == benign["dock"]["pinnedApps"], "a store that is a pipe: not read (and no hang)")
        pins_file.unlink()

        # writers never lose another preset's pins: a store that can't be read is refused and left as it is
        run(env, "--set-pins", "benign", "kitty")
        run(env, "--set-pins", "lean", "firefox")
        good = pins_file.read_text()
        check(json.loads(good)["presets"] == {"benign": ["kitty"], "lean": ["firefox"]}, "--set-pins: two presets kept")
        for broken in ("not json", json.dumps({"version": 2, "presets": {}}), " " * (2 << 20)):
            pins_file.write_text(broken)
            for args in (("--set-pins", "benign", "foot"), ("--reset-pins", "lean")):
                r = run(env, *args)
                check(r.returncode != 0 and pins_file.read_text() == broken and "Traceback" not in r.stderr,
                      f"{args[0]} on a broken store ({broken[:10].strip() or 'huge'!r}): refused, the file as it was")
        pins_file.write_text(good)
        if os.geteuid() != 0:  # root reads a mode-000 file anyway
            pins_file.chmod(0)
            r = run(env, "--set-pins", "benign", "foot")
            pins_file.chmod(0o644)
            check(r.returncode != 0 and pins_file.read_text() == good and "Traceback" not in r.stderr,
                  "--set-pins on an unreadable store: refused, the other preset's pins kept")
        # an entry the reader leaves out (edited by hand) is written back as it was, not dropped, by a write for
        # another preset
        pins_file.write_text(json.dumps({"version": 1, "presets": {"lean": ["../x", "firefox"], "benign": ["kitty"]}}))
        r = run(env, "--set-pins", "nobar", "foot")
        check(r.returncode == 0 and json.loads(pins_file.read_text())["presets"] == {
            "lean": ["../x", "firefox"], "benign": ["kitty"], "nobar": ["foot"]},
              "--set-pins: another preset's entry that fails the check stays for the owner to fix")
        r = run(env, "--reset-pins", "nobar")
        check(r.returncode == 0 and json.loads(pins_file.read_text())["presets"] == {
            "lean": ["../x", "firefox"], "benign": ["kitty"]}, "--reset-pins: only that preset's entry goes")
        pins_file.unlink()
        # a folder where the store goes: one line, no traceback, no temp file left behind
        pins_file.mkdir()
        r = run(env, "--set-pins", "benign", "foot")
        left = sorted(p.name for p in pins_file.parent.iterdir() if p.name.endswith(".tmp"))
        check(r.returncode != 0 and "Traceback" not in r.stderr and len(r.stderr.strip().splitlines()) == 1
              and not left and pins_file.is_dir(), f"--set-pins with a folder in the store's place: refused ({left})")
        pins_file.rmdir()

        # a preset folder that is a link out of the library: apply never uses pins for it, so --set-pins refuses it
        outside = root / "linked-src" / "linked"
        shutil.copytree(home / ".local/share/caelestia4/presets/benign", outside)
        (outside / "benign.json").rename(outside / "linked.json")
        (home / ".local/share/caelestia4/presets/linked").symlink_to(outside)
        r = run(env, "--set-pins", "linked", "foot")
        check(r.returncode != 0 and not pins_file.exists(), "--set-pins refuses a preset folder that links elsewhere")
        (home / ".local/share/caelestia4/presets/linked").unlink()

        # which source the preset in use came from (preset-current-library): the dock keeps pins changed by hand only
        # for a library preset, never for a folder given by path that shares an installed preset's name
        state = home / ".local/state/caelestia4"
        current, from_lib = state / "preset-current", state / "preset-current-library"
        r = run(env, "benign")
        check(r.returncode == 0 and current.read_text() == "benign\n" and from_lib.read_text() == "benign\n",
              "a library preset applied: preset-current-library names it too")
        same_name = root / "elsewhere" / "benign"
        shutil.copytree(home / ".local/share/caelestia4/presets/benign", same_name)
        r = run(env, str(same_name))
        check(r.returncode == 0 and current.read_text() == "benign\n" and not from_lib.exists(),
              "a folder named like an installed preset, applied by path: no preset-current-library")
        r = run(env, "--undo")
        check(r.returncode == 0 and from_lib.read_text() == "benign\n",
              "--undo: preset-current-library back with the preset from the library")
        run(env, str(same_name))
        run(env, "benign")
        r = run(env, "--undo")
        check(r.returncode == 0 and current.read_text() == "benign\n" and not from_lib.exists(),
              "--undo to the folder preset: no preset-current-library (its pins are not the library preset's)")
        r = run(env, "--disable")
        check(r.returncode == 0 and not current.exists() and not from_lib.exists(),
              "--disable: neither preset-current nor preset-current-library left")
        run(env, "--enable")

        # the wallpaper the preset in use brought (preset-wallpaper): one that changes by itself leaves that one alone
        # (services/WallpaperShuffle.qml)
        brought = state / "preset-wallpaper"
        lib_benign = home / ".local/share/caelestia4/presets/benign"
        with_wall = root / "elsewhere" / "withwall"
        shutil.copytree(lib_benign, with_wall)
        doc_file = with_wall / "benign.json"
        doc = json.loads(doc_file.read_text())
        doc.setdefault("background", {})["wallpaperPath"] = "/somewhere/wall one.png"
        doc_file.write_text(json.dumps(doc))
        (with_wall / "wall one.png").write_bytes(b"x")
        r = run(env, str(with_wall))
        wall = brought.read_text() if brought.exists() else ""
        check(r.returncode == 0 and wall.endswith("/withwall/wall one.png\n") and Path(wall[:-1]).is_file(),
              "a preset's wallpaper: preset-wallpaper names the copy that is put on")
        doc["background"].pop("wallpaperPath")
        doc_file.write_text(json.dumps(doc))
        r = run(env, str(with_wall), "--dry-run")
        check(r.returncode == 0 and brought.read_text() == wall, "a dry run leaves preset-wallpaper")
        r = run(env, str(with_wall))
        check(r.returncode == 0 and brought.read_text() == "\n", "a preset without one: preset-wallpaper is empty")
        r = run(env, "--undo")
        check(r.returncode == 0 and brought.read_text() == wall, "--undo: the earlier preset's wallpaper is named again")
        brought.unlink()
        run(env, str(with_wall))
        r = run(env, "--undo")
        check(r.returncode == 0 and not brought.exists(), "--undo to a preset from before there was the file: none either")
        run(env, str(with_wall))
        r = run(env, "--disable")
        check(r.returncode == 0 and not brought.exists(), "--disable: no preset-wallpaper left")
        run(env, "--enable")

        empty_xdg = dict(env, XDG_STATE_HOME="")
        r = run(empty_xdg, "--set-pins", "benign", "foot")
        check(r.returncode == 0 and json.loads((home / ".local/state/caelestia4/dock-pins.json").read_text())
              ["presets"]["benign"] == ["foot"] and not (Path.cwd() / "caelestia4").exists(),
              "XDG_STATE_HOME set but empty: the state under ~/.local/state, as the shell reads it")
        run(env, "--reset-pins", "benign")

        # --list's bar flag
        r = run(env, "--list", "--json")
        listed = {p["name"]: p["bar"] for p in json.loads(r.stdout)["presets"]}
        check(listed == {"benign": "end4", "lean": "end4", "nobar": "caelestia", "upright": "end4"},
              f"--list --json: each preset's bar ({listed})")
        # --list's ownPins flag: true only for a preset with kept dock pins (Nexus offers Reset dock pins then)
        own = {p["name"]: p["ownPins"] for p in json.loads(r.stdout)["presets"]}
        check(own == {"benign": False, "lean": False, "nobar": False, "upright": False},
              f"--list --json: no kept pins, no ownPins ({own})")
        run(env, "--set-pins", "lean", "firefox")
        r = run(env, "--list", "--json")
        own = {p["name"]: p["ownPins"] for p in json.loads(r.stdout)["presets"]}
        check(own == {"benign": False, "lean": True, "nobar": False, "upright": False},
              f"--list --json: ownPins for the preset with kept pins only ({own})")
        r = run(env, "--reset-pins", "lean")
        r2 = run(env, "--list", "--json")
        check(r.returncode == 0 and not any(p["ownPins"] for p in json.loads(r2.stdout)["presets"]),
              "--reset-pins: ownPins off again")
        # uninstall drops the preset's kept pins (installed again, it starts from its own), and only its own
        run(env, "--set-pins", "lean", "firefox")
        run(env, "--set-pins", "benign", "kitty")
        r = run(env, "--uninstall", "lean")
        check(r.returncode == 0 and json.loads(pins_file.read_text())["presets"] == {"benign": ["kitty"]},
              "--uninstall: its kept dock pins go with it, another preset's stay")
        pins_file.write_text("not json")
        r = run(env, "--uninstall", "nobar")
        check(r.returncode == 0 and pins_file.read_text() == "not json" and not (home / ".local/share/caelestia4/presets/nobar").exists(),
              "--uninstall with a pin store that can't be read: uninstalled, the store left for the owner to fix")
        pins_file.unlink()
    finally:
        shutil.rmtree(root, ignore_errors=True)


def test_end4pc_gallery(mod, dirs):
    every = mod.BAR_ITEMS - mod.NEVER_ITEMS
    for d in dirs:
        print(f"== end4pc: real presets in {d}")
        n, lost = 0, []
        for pdir in sorted(Path(d).iterdir()):
            js = mod.preset_json(pdir) if pdir.is_dir() else None
            if not js:
                continue
            try:
                doc = json.loads(js.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue  # test_gallery says it
            n += 1
            _, info = mod.clean_end4pc(doc, supported=every)
            lost += [f"{pdir.name}: {b}" for b in info["bad"] + info["moved"] + info["unported"]
                     if not KNOWN_LOSSES.fullmatch(b)]
        check(n > 0 and not lost, f"{n} presets, no bar or dock value lost but the known ones"
              + "".join(f"\n         {x}" for x in lost[:20]))



def test_layout_setting(mod):
    print("== whether a preset's bar and dock are used: decided once from what was there, then the person's")
    lean = {"panelFamily": "ii", "background": {"widgets": {}},
            "bar": {"layouts": {"leftLayout": ["media"], "middleLayout": [], "rightLayout": []}}, "dock": {"enable": True}}

    class Desk:
        """A made-up home with three presets: benign and lean bring a bar, nobar none"""
        def __enter__(self):
            self.root, home, self.env, _ = sandbox()
            self.config = home / ".config/illogical-impulse/config.json"
            self.state = home / ".local/state/caelestia4"
            for name, doc in (("benign", None), ("lean", lean), ("nobar", None)):
                install_fixture(home, name, doc)
            return self

        def __exit__(self, *_):
            shutil.rmtree(self.root, ignore_errors=True)

        def __call__(self, *args):
            return run(self.env, *args)

        def read(self):
            return json.loads(self.config.read_text())

        def setting(self):
            """(used, decided) as the file has them; None: not there"""
            bg = self.read().get("background", {})
            return bg.get(USE), bg.get(DECIDED)

        def put(self, **values):
            ii = self.read()
            ii.setdefault("background", {}).update(values)
            self.config.write_text(json.dumps(ii))

        def older(self):
            """The config as a version without the setting leaves it: the same file, without its two keys"""
            ii = self.read()
            for key in (USE, DECIDED):
                ii.get("background", {}).pop(key, None)
            self.config.write_text(json.dumps(ii))
            return ii

        def decide(self, used, what, family=None):
            """--settle-layout gives `used`, and changes nothing else (but panelFamily, when `family` is given)"""
            want = self.older()
            r = self("--settle-layout")
            want.setdefault("background", {}).update({USE: used, DECIDED: True})
            if family:
                want["panelFamily"] = family
            got = self.read()
            said = "" if r.returncode == 0 else f": exit {r.returncode}, {r.stderr.strip().splitlines()[-1:]}"
            check(r.returncode == 0 and self.setting() == (used, True), f"{what}: {'on' if used else 'off'}{said}")
            check(r.returncode == 0 and got == want, f"{what}: nothing else in the settings changes"
                  + (f" but panelFamily, now {family}" if family else ""))

    with Desk() as d:
        d.decide(False, "a new install")
        # end-4's own config.json: panelFamily "ii" is end-4's default there, and it has no end4pc
        d.config.write_text(json.dumps({"panelFamily": "ii", "bar": {"vertical": False}, "background": {"wallpaperPath": ""}}))
        d.decide(False, "an end-4 user's config.json, no preset ever applied", family="caelestia")
        # the same after this shell wrote its defaults into it
        d.config.write_text(json.dumps({"panelFamily": "ii", "end4pc": mod.END4PC_DEFAULTS, "background": {}}))
        d.decide(False, "an end-4 user's config.json with this shell's defaults in it", family="caelestia")
        # a preset was applied on it by a version from before presets wrote panelFamily: "ii" is still end-4's own then,
        # whatever preset is in use, and no preset arranged a bar
        d.state.mkdir(parents=True, exist_ok=True)
        (d.state / "preset-current").write_text("nobar\n")
        for what, tree in (("no bar settings", {}), ("this shell's defaults", {"end4pc": mod.END4PC_DEFAULTS})):
            d.config.write_text(json.dumps({"panelFamily": "ii", **tree, "background": {"wallpaperPath": ""}}))
            d.decide(False, f"an end-4 user's config.json ({what}), a preset on from before presets set the bar",
                     family="caelestia")
        (d.state / "preset-current").unlink()
        # ticked before anything was decided (the question couldn't be answered at the start): the person's answer stays
        d.config.write_text(json.dumps({"panelFamily": "caelestia", "background": {USE: True}}))
        r = d("--settle-layout")
        check(r.returncode == 0 and d.setting() == (True, True), "turned on by hand before it was decided: it stays on")
    # a settings file kept elsewhere and linked (a dotfiles folder), or closed to others: deciding keeps both, as the
    # shell's own writes do
    with Desk() as d:
        real = d.config.with_name("dotfiles.json")
        real.write_text(json.dumps({"panelFamily": "caelestia"}))
        real.chmod(0o600)
        d.config.unlink(missing_ok=True)
        d.config.symlink_to(real)
        r = d("--settle-layout")
        check(r.returncode == 0 and d.config.is_symlink() and DECIDED in real.read_text()
              and stat.S_IMODE(real.stat().st_mode) == 0o600,
              "a linked config.json: still a link, the decision is in the file it points at, and its mode is kept")
        r = d("benign")
        check(r.returncode == 0 and d.config.is_symlink() and json.loads(real.read_text()).get("panelFamily") == "ii"
              and stat.S_IMODE(real.stat().st_mode) == 0o600, "and a preset applied on it keeps the link and the mode too")
        leftover = [f.name for f in d.config.parent.iterdir() if f.name.endswith(".tmp")]
        check(not leftover, f"no temporary file left next to it{': ' + ', '.join(leftover) if leftover else ''}")
    with Desk() as d:
        d("benign")
        d.decide(True, "a preset's bar in use")
        d.put(**{USE: False})
        before = d.config.read_text()
        r = d("--settle-layout")
        check(r.returncode == 0 and d.config.read_text() == before, "decided already, and turned off since: it stays off")
        d("--uninstall", "benign")
        d.decide(True, "a preset's bar in use whose preset was uninstalled since")
        d("nobar")
        d.decide(False, "a preset without a bar on, after one with a bar")
    with Desk() as d:
        d("benign")
        d("--disable")
        d.decide(True, "presets off, the last preset had a bar")
        r = d("--enable")
        ii = d.read()
        check(r.returncode == 0 and ii["panelFamily"] == "ii" and d.setting() == (True, True),
              "then presets on: that preset with its bar, as it was left")
        d("nobar")
        d("--disable")
        d.decide(False, "presets off, the last preset had no bar")
    with Desk() as d:
        d("benign")
        d("nobar")
        (d.state / "preset-workspaces.json").write_text(json.dumps({"1": "nobar", "2": "benign"}))
        d.decide(False, "another workspace's preset has a bar, but presets per workspace are off")
        d.put(workspacePresets=True)
        d.decide(True, "presets per workspace on, and another workspace's preset has a bar")
        (d.state / "preset-workspaces.json").write_text(json.dumps({"1": "nobar", "2": "gone"}))
        d.decide(False, "presets per workspace on, and no installed one has a bar")
    with Desk() as d:
        d.config.write_text('{"panelFamily": "ii", ')
        r = d("--settle-layout")
        check(r.returncode == 1 and d.config.read_text() == '{"panelFamily": "ii", ' and "Traceback" not in r.stderr,
              "a config.json that can't be read: said, and left as it is")

    # the first thing run after an update may be a preset (Ctrl+Super+P): decided before it changes what it's decided from
    with Desk() as d:
        d("benign")
        d.older()
        d("--dry-run", "nobar")
        check(d.setting() == (None, None), "a dry run decides nothing")
        d("nobar")
        check(d.setting() == (True, True), "a preset with a bar on, then one without before anything was decided: on")
    with Desk() as d:
        r = d("benign")
        check(d.setting() == (False, True), "a new install's first preset: off, its bar stays away")
        check(d.read()["panelFamily"] == "ii" and d.read()["end4pc"]["bar"]["layouts"] == fixture("benign")["bar"]["layouts"],
              "its bar is kept ready in the settings all the same, for turning it on without applying it again")
        check(r.returncode == 0 and "+ end-4 bar" not in r.stdout and "- end-4 bar (14 items), dock" in r.stdout,
              "and apply says the bar and dock weren't used")

    # the person's, not a preset's: nothing a preset does touches it, whichever way it is
    for used in (True, False):
        with Desk() as d:
            d("benign")
            d.put(**{USE: used, DECIDED: True}, workspacePresets=True)
            (d.state / "preset-workspaces.json").write_text(json.dumps({"2": "lean"}))
            kept = []
            for args in (["lean"], ["--next"], ["--previous"], ["--workspace", "2"], ["--undo"], ["--disable"], ["--enable"]):
                r = d(*args)
                if r.returncode or d.setting() != (used, True):
                    kept.append(" ".join(args))
            check(not kept, f"{'on' if used else 'off'}: apply, next, previous, a workspace, undo, presets off and on leave it"
                  + (f" (not {', '.join(kept)})" if kept else ""))

    # undone to before any preset, with a backup that still has end-4's own panelFamily: no preset, so no preset's bar
    with Desk() as d:
        d("benign")
        d.put(**{USE: True, DECIDED: True})
        first = sorted((d.state / "preset-backups").iterdir())[0]
        (first / "config.json").write_text(json.dumps({"panelFamily": "ii"}))
        r = d("--undo")
        check(r.returncode == 0 and not (d.state / "preset-current").exists() and d.read()["panelFamily"] == "caelestia",
              "--undo of the first preset over an end-4 user's config.json: no end-4 bar without a preset")
    # but a preset's bar that was up when its preset was uninstalled comes back with an undo: that backup has no
    # preset's name either, and it holds the bar the preset arranged
    for after in ("nobar", "benign"):
        with Desk() as d:
            d.put(**{USE: True, DECIDED: True})
            d("lean")
            d("--uninstall", "lean")
            d(after)
            r = d("--undo")
            ii = d.read()
            check(r.returncode == 0 and ii["panelFamily"] == "ii" and ii["end4pc"]["bar"]["layouts"]["leftLayout"] == ["media"]
                  and d.setting() == (True, True),
                  f"--undo of {after}, applied over the bar of a preset uninstalled since: that bar again")


def main():
    root, _, env, _ = sandbox()
    try:
        mod = load_module(env)
        test_schema(mod)
        test_ranges(mod)
        test_values(mod)
        test_end4pc_schema(mod)
        test_end4pc_values(mod)
        test_end4pc_clean(mod)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    test_apply()
    test_end4pc_apply(mod)
    test_undo(mod)
    test_layout_setting(mod)
    test_own_avatar()
    test_sync()
    test_gallery(mod, sys.argv[1:])
    test_end4pc_gallery(mod, sys.argv[1:])
    print(f"preset-import tests: {'OK' if not failures else f'{len(failures)} FAILED'}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
