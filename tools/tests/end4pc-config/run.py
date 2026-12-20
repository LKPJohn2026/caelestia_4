#!/usr/bin/env python3
"""caelestia4: checks Config.qml's end4pc block against the end4-pC fork's bar and dock blocks. Offline, reads files.

  python3 -I tools/tests/end4pc-config/run.py                  run the checks
  python3 -I tools/tests/end4pc-config/run.py --fork CONFIG    also check the vendored copy against a fork checkout's
                                                               modules/common/Config.qml (refreshing it after a bump)
  python3 -I tools/tests/end4pc-config/run.py --emit-defaults  print the end4pc leaf defaults as nested JSON

end4pc { bar, dock } holds the applied preset's end-4 bar and dock (written by preset-import, read by the end-4 bar
and dock port). A preset is written for the fork, so the block must keep the fork's key names, types and defaults:
  1. every end4pc key has the same name in the fork's bar or dock block, the same QML type and the same default
  2. every fork key is in end4pc, except the keys left out on purpose (EXCLUDED), and none of those is in end4pc
  3. bar.borderless is a string and bar.cornerStyle an int with a default in 0-6 (presets hold them that way; the
     owner's own bar.borderless is a bool), and every leaf has a literal default (so end4pc_defaults() is complete)
  4. the block sits right after panelFamily, whose default is "caelestia"
The fork's blocks are vendored in fixtures/fork-config-fdbcc08.qml, so CI needs no fork checkout.

end4pc_defaults() is for other code: preset-import writes every end4pc leaf with its default filled in (a key left
out of the file would keep its last value in the running shell's JsonAdapter, so one preset's values would leak into
the next), and a test can import this function instead of keeping a second copy of the defaults.
"""
import argparse
import importlib.util
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
CONFIG_QML = REPO / "dots/.config/quickshell/ii/modules/common/Config.qml"
FORK_COPY = HERE / "fixtures/fork-config-fdbcc08.qml"

# Fork keys the shell takes from the owner's own settings or keeps as constants, and that presets never set. A path
# matches itself and everything under it. leftWidgets/rightWidgets are not in the fork's Config.qml (some presets carry
# them as lists); they are listed so they are never added.
EXCLUDED = (
    "bar.screenList",  # monitor names: which screens get a bar is the shell's choice
    "bar.weather",  # the owner's weather settings and location (services/Weather.qml)
    "bar.media.preferredPlayer",  # the owner's player (MprisController.qml)
    "bar.utilButtons.isRecording",  # runtime state, not a setting (the recorder adapter knows)
    "bar.topLeftIcon",  # loads an icon file by name from a preset
    "bar.aiUsage",  # usage meter for outside AI services
    "bar.dynamicIsland.leftWidgets",
    "bar.dynamicIsland.rightWidgets",
    "dock.ignoredAppRegexes",  # regexes from a preset (catastrophic backtracking)
)
# QML types a preset value of one type still fits in, as (fork type, end4pc type); empty while the types are copied as
# they are
COMPATIBLE_TYPES = set()


def _coverage():
    """tools/nexus-coverage.py as a module: its QML scanner reads Config.qml for E4Defaults.js the same way."""
    spec = importlib.util.spec_from_file_location("nexus_coverage", REPO / "tools/nexus-coverage.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _adapter_options(path):
    """{dotted path: (QML type, default or Ellipsis when computed)} for the JsonAdapter in a QML file."""
    nc = _coverage()
    text = Path(path).read_text()
    m = re.search(r"JsonAdapter\s*\{", text)
    if not m:
        raise SystemExit(f"end4pc-config: no JsonAdapter in {path}")
    sc = nc.Scanner(text)
    sc.i = m.end()
    out = {}
    nc.parse_e4_block(sc, "", out)
    return out


def end4pc_options(config_qml=None):
    """{"bar.x.y": (QML type, default)} for every leaf of Config.qml's end4pc block (JsonObject nodes left out)."""
    return {k[len("end4pc."):]: v for k, v in _adapter_options(config_qml or CONFIG_QML).items()
            if k.startswith("end4pc.") and v[0] != "JsonObject"}


def fork_options(fork_qml=None):
    """The same for the fork's bar and dock blocks (the vendored copy, or a fork checkout's Config.qml)."""
    return {k: v for k, v in _adapter_options(fork_qml or FORK_COPY).items()
            if k.split(".", 1)[0] in ("bar", "dock") and v[0] != "JsonObject"}


def end4pc_defaults(config_qml=None):
    """The end4pc leaf defaults as nested dicts, {"bar": {...}, "dock": {...}}, read from Config.qml.
    Raises ValueError when a leaf has no literal default (check 3 keeps that from landing)."""
    tree = {}
    for path, (ptype, default) in sorted(end4pc_options(config_qml).items()):
        if default is Ellipsis or default is None:
            raise ValueError(f"end4pc.{path} ({ptype}) has no literal default")
        node = tree
        *parents, leaf = path.split(".")
        for p in parents:
            node = node.setdefault(p, {})
        node[leaf] = default
    return tree


def is_excluded(path):
    return any(path == e or path.startswith(e + ".") for e in EXCLUDED)


def same_default(a, b):
    if isinstance(a, bool) or isinstance(b, bool):
        return a is b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return float(a) == float(b)
    return a == b


def run_checks(fork_qml):
    fails = []

    def check(cond, msg):
        print(("ok: " if cond else "FAIL: ") + msg)
        if not cond:
            fails.append(msg)

    ours = end4pc_options()
    fork = fork_options(fork_qml)
    check(bool(ours), f"Config.qml has an end4pc block ({len(ours)} leaves)")
    check(bool(fork), f"the fork's bar and dock blocks were read ({len(fork)} leaves, {fork_qml.name})")

    print("== 1. every end4pc key matches the fork")
    for path, (ptype, default) in sorted(ours.items()):
        if path not in fork:
            check(False, f"end4pc.{path}: not in the fork's Config.qml")
            continue
        ftype, fdefault = fork[path]
        check(ptype == ftype or (ftype, ptype) in COMPATIBLE_TYPES,
              f"end4pc.{path}: type {ptype} (fork {ftype})")
        check(same_default(default, fdefault),
              f"end4pc.{path}: default {json.dumps(default)} (fork {json.dumps(fdefault)})")

    print("== 2. the fork's keys are all there, except the excluded ones")
    missing = sorted(p for p in fork if p not in ours and not is_excluded(p))
    check(not missing, "no fork key left out by accident" + (": " + ", ".join(missing) if missing else ""))
    leaked = sorted(p for p in ours if is_excluded(p))
    check(not leaked, "no excluded key in end4pc" + (": " + ", ".join(leaked) if leaked else ""))
    for e in EXCLUDED:
        in_fork = any(p == e or p.startswith(e + ".") for p in fork)
        if e.startswith("bar.dynamicIsland.") and e.endswith("Widgets"):
            continue  # preset-only lists, not in the fork's Config.qml
        check(in_fork, f"{e}: excluded, and still a fork key (else drop it from EXCLUDED)")

    print("== 3. types presets rely on, and literal defaults")
    t, d = ours.get("bar.borderless", (None, None))
    check(t == "string" and isinstance(d, str), f"end4pc.bar.borderless is a string ({t}, {d!r})")
    t, d = ours.get("bar.cornerStyle", (None, None))
    check(t == "int" and isinstance(d, int) and not isinstance(d, bool) and 0 <= d <= 6,
          f"end4pc.bar.cornerStyle is an int in 0-6 ({t}, {d!r})")
    computed = sorted(p for p, (_, v) in ours.items() if v is Ellipsis or v is None)
    check(not computed, "every end4pc leaf has a literal default" + (": " + ", ".join(computed) if computed else ""))
    try:
        tree = end4pc_defaults()
        check(set(tree) == {"bar", "dock"}, "end4pc_defaults() gives bar and dock")
        check(tree["bar"]["layouts"]["middleLayout"] == fork["bar.layouts.middleLayout"][1],
              "end4pc_defaults() nests by path (bar.layouts.middleLayout)")
    except (ValueError, KeyError) as e:
        check(False, f"end4pc_defaults(): {e}")

    print("== 4. placement and panelFamily")
    text = CONFIG_QML.read_text()
    all_opts = _adapter_options(CONFIG_QML)
    check(all_opts.get("panelFamily") == ("string", "caelestia"), 'panelFamily is a string, default "caelestia"')
    # the block follows panelFamily with only comments and blank lines between, so a rebase sees one hunk
    m = re.search(r"property string panelFamily:[^\n]*\n((?:[ \t]*(?://[^\n]*)?\n)*)[ \t]*property JsonObject end4pc:",
                  text)
    check(m is not None, "end4pc comes right after panelFamily")

    print("end4pc-config: " + ("OK" if not fails else f"{len(fails)} failed"))
    return 1 if fails else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("--fork", type=Path, help="a fork checkout's modules/common/Config.qml")
    ap.add_argument("--emit-defaults", action="store_true", help="print the end4pc leaf defaults as nested JSON")
    a = ap.parse_args()
    if a.emit_defaults:
        print(json.dumps(end4pc_defaults(), indent=2, ensure_ascii=False))
        return 0
    rc = run_checks(FORK_COPY)
    if a.fork:
        print(f"== the vendored copy against {a.fork}")
        copy, real = fork_options(FORK_COPY), fork_options(a.fork)
        same = copy == real
        print(("ok: " if same else "FAIL: ") + f"{FORK_COPY.name} matches the fork's bar and dock blocks")
        if not same:
            for k in sorted(set(copy) | set(real)):
                if copy.get(k) != real.get(k):
                    print(f"  {k}: copy {copy.get(k)} fork {real.get(k)}")
            rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main())
