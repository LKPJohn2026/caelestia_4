#!/usr/bin/env python3
"""caelestia4: read and change the shell's settings from a terminal (for agents and scripts).

The options are the ones Nexus (the settings app, Super+I) shows, by the same ids, read from settings-catalogue.json
beside this file (generated from the Nexus registry by tools/nexus-coverage.py --emit-catalogue). Two stores can be
changed here; the running shell watches both files and applies a change without a restart:
  c:<key>    ~/.config/caelestia/shell.json           sparse: it holds only the values that differ from the default
  e4:<key>   ~/.config/illogical-impulse/config.json  every value, written by the shell
  h:<key>    a Hyprland option, x:<name> a value a Nexus page works out: listed and described, read-only here
Per-screen settings (~/.config/caelestia/monitors/) are not touched.

Refused, with the Nexus page to use instead: keys that hold a command, a path, an address or a safeguard (locking,
idle, suspend on low battery, volume protection; the rule of services/ai/safety.js configKeyProblem, and
tools/tests/settings-cli keeps the copy here equal to it), options whose Nexus row is another entry with limits of
its own, and types other than bool, int, real, string, enum, duration. End-4 keys the shell copies from a Caelestia
key are refused too, naming the id to use.

Usage: settings.py list [--json] [--changed] [TEXT]
       settings.py describe ID [--json]
       settings.py get ID [--json]
       settings.py set ID VALUE [--dry-run]
       settings.py reset ID [--dry-run]
       settings.py COMMAND --help
Exit codes: 0 done, 1 refused or failed (one line on stderr says why), 2 wrong usage.
Honours XDG_CONFIG_HOME and HOME. Needs no other file than the catalogue.
"""
import argparse
import difflib
import fnmatch
import json
import math
import os
import re
import signal
import sys
import tempfile
import time
from pathlib import Path

CATALOGUE = Path(__file__).resolve().parent / "settings-catalogue.json"
SETTABLE_TYPES = ("bool", "int", "real", "string", "enum", "duration")
APPLIES = {
    "now": "applies now",
    "nextLock": "applies at the next lock",
    "appRestart": "applies after app restart",
    "relogin": "applies after logging in again",
    "rebuild": "applies after a rebuild",
}
STORE_NAMES = {"c": "shell.json", "e4": "config.json"}

# --- The protected keys. A copy of services/ai/safety.js (PROTECTED_KEYS, PROTECTED_LEAF, configKeyProblem): this
# script is deployed without node, so it cannot ask that file. tools/tests/settings-cli/run.py runs both over every
# catalogue id and a list of hostile keys, and fails when they differ: change the two together.
PROTECTED_KEYS = (
    "apps", "ai", "policies", "search", "networking", "overlay.floatingImage", "lock", "caelestia.idle",
    "caelestia.games", "caelestia.session",
    "battery.automaticSuspend", "battery.suspend", "audio.protection", "profile",
    "language.translator", "caelestia.randomWallpaper", "caelestia.backgroundMute",
    "background.wallpaperPath", "background.thumbnailPath", "background.lockWall",
)
# \Z, not $: JavaScript's $ does not match before a final newline, Python's does
PROTECTED_LEAF = re.compile(
    r"(^|[a-z])(path|Path|dir|Dir|folder|Folder|url|Url|URL|uri|Uri|imageSource|command|Command|cmd|Cmd|exec|Exec"
    r"|script|Script|program|Program|endpoint|Endpoint|userAgent)\Z")
KEY_PART = re.compile(r"[A-Za-z_][A-Za-z0-9_]*\Z")
# The Caelestia store has no rule in safety.js (the assistant cannot write it). Keys under these run a command, name
# an app or a file, hold VPN providers, or belong to locking and idle; the leaf rule above applies too.
C_PROTECTED_KEYS = (
    "session.commands", "general.apps", "launcher.actions", "launcher.enableDangerousActions", "paths",
    "utilities.vpn", "lock", "general.idle",
)
SECRET_LEAF = re.compile(r"token|secret|password|apikey", re.I)
MAX_SAFE_INT = 2 ** 53 - 1


def config_key_problem(key):
    """safety.js configKeyProblem: "" when an end-4 key may be set, else "empty key", "invalid key", "protected key"."""
    k = "" if key is None else str(key)
    if not k:
        return "empty key"
    parts = k.split(".")
    for p in parts:
        if not KEY_PART.match(p) or p in ("__proto__", "constructor", "prototype"):
            return "invalid key"
    if any(k == p or k.startswith(p + ".") for p in PROTECTED_KEYS):
        return "protected key"
    if PROTECTED_LEAF.search(parts[-1]):
        return "protected key"
    return ""


def c_key_problem(key):
    """The same answer for a Caelestia (shell.json) key."""
    k = "" if key is None else str(key)
    if not k:
        return "empty key"
    parts = k.split(".")
    for p in parts:
        if not KEY_PART.match(p) or p in ("__proto__", "constructor", "prototype"):
            return "invalid key"
    if any(k == p or k.startswith(p + ".") for p in C_PROTECTED_KEYS):
        return "protected key"
    if PROTECTED_LEAF.search(parts[-1]):
        return "protected key"
    return ""


class Refused(Exception):
    """The command stops with this one line and exit code 1."""


# --- Files

def config_home():
    # (a value that is not an absolute path is ignored, as the XDG base directory rules say)
    xdg = os.environ.get("XDG_CONFIG_HOME")
    if xdg and os.path.isabs(xdg):
        return Path(xdg)
    return Path(os.environ.get("HOME") or Path.home()) / ".config"


def store_path(store):
    if store == "c":
        return config_home() / "caelestia" / "shell.json"
    return config_home() / "illogical-impulse" / "config.json"


def shown(path):
    """A path with the home folder as ~ (the output may be pasted into a report)."""
    home = os.environ.get("HOME") or str(Path.home())
    s = str(path)
    return "~" + s[len(home):] if home and (s == home or s.startswith(home.rstrip("/") + "/")) else s


def not_json(name):
    # NaN and Infinity are not JSON: the shell's parser refuses them, and a write here would put them back
    raise ValueError(f"{name} is not a JSON value")


def read_store(store):
    """The file's object, or None when there is no file."""
    path = store_path(store)
    try:
        data = json.loads(path.read_text(encoding="utf-8"), parse_constant=not_json)
    except FileNotFoundError:
        return None
    except OSError as e:
        raise Refused(f"cannot read {shown(path)}: {e.strerror}") from None
    except UnicodeDecodeError:
        raise Refused(f"{shown(path)} is not valid JSON (it is not UTF-8 text): {fix_first(path)}") from None
    except RecursionError:
        raise Refused(f"{shown(path)} is not valid JSON (it is nested too deeply): {fix_first(path)}") from None
    except ValueError as e:
        raise Refused(f"{shown(path)} is not valid JSON ({e}): {fix_first(path)}") from None
    if not isinstance(data, dict):
        raise Refused(f"{shown(path)} does not hold a JSON object: {fix_first(path)}")
    return data


def fix_first(path):
    """caelestia4: the end of a refusal of a file that does not parse. A write killed half way (write_bytes_safely)
    leaves a backup beside the file, which holds it as it was before that write: the newest is named."""
    real = Path(os.path.realpath(path))
    try:
        found = [p for p in real.parent.glob(f".{glob_escape(real.name)}.*.bak") if p.is_file()]
        found.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    except OSError:
        found = []
    if not found:
        return "fix the file first"
    more = f" (and {len(found) - 1} older)" if len(found) > 1 else ""
    return (f"fix the file first; a write that was stopped half way kept the file as it was before it in "
            f"{shown(found[0])}{more}")


def glob_escape(name):
    return "".join(f"[{c}]" if c in "*?[" else c for c in name)


# the signals a Stop, the time limit or a closed session sends: held back while a file is written
STOP_SIGNALS = {signal.SIGTERM, signal.SIGINT, signal.SIGHUP}


def fsync_dir(folder):
    try:
        fd = os.open(folder, os.O_RDONLY | os.O_DIRECTORY)
    except OSError:
        return
    try:
        os.fsync(fd)
    except OSError:
        pass
    finally:
        os.close(fd)


def write_over(f, data):
    """data over the file f (opened unbuffered) from its start, then the file cut to its length and fsynced."""
    f.seek(0)
    view = memoryview(data)
    while view:
        view = view[f.write(view):]
    f.truncate(len(data))
    os.fsync(f.fileno())


def write_bytes_safely(path, raw):
    """Puts raw into path and never leaves it cut short. An existing file is written in place (the same inode, so the
    shell's file watcher fires, as nexus-profile.sh write_file does; it keeps its mode and stays a symlink if it is
    one), but first its old bytes go to a backup beside the real file (.NAME.*.bak, same mode, fsynced), and the file
    is never truncated before the new bytes are in: written over from the start, then cut to their length. When that
    fails (a full disk, a quota, a file size limit) the old bytes are put back and the backup removed. TERM, INT and HUP
    wait until the write is done; only a KILL in the middle leaves the backup behind (read_store names it). A missing
    file is made as a temporary file, fsynced, then renamed into place. OSError when nothing was changed; Refused when
    the old bytes could not be put back."""
    real = Path(os.path.realpath(path))  # through a symlink: the link stays, the file it names is written
    folder = real.parent
    try:
        old = real.read_bytes()
        mode = real.stat().st_mode & 0o777
    except FileNotFoundError:
        old = None
    if old is None:
        # caelestia4: a new file has no inode to keep: write it beside, then rename, so it is whole or not there
        umask = os.umask(0)
        os.umask(umask)
        fd, tmp = tempfile.mkstemp(prefix=f".{real.name}.", suffix=".tmp", dir=folder)
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(raw)
                f.flush()
                os.fsync(f.fileno())
                os.fchmod(f.fileno(), 0o666 & ~umask)
            os.replace(tmp, real)
        except BaseException:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise
        fsync_dir(folder)
        return
    # caelestia4: opened for writing before the backup is made: a file that can't be (read-only, a folder) is refused
    # with nothing changed and no backup left. "r+b", not "wb": opening does not empty the file
    # Unbuffered, so a write that failed leaves nothing in a buffer that the put-back would have to flush first
    with open(real, "r+b", buffering=0) as f:
        # Stop, the time limit or a closed session (TERM, INT, HUP) waits until the file is whole again: only a KILL
        # can leave it half written, and then the backup is kept and named by read_store
        blocked = signal.pthread_sigmask(signal.SIG_BLOCK, STOP_SIGNALS)
        try:
            # the backup; a failure here changes nothing
            fd, backup = tempfile.mkstemp(prefix=f".{real.name}.", suffix=".bak", dir=folder)
            try:
                with os.fdopen(fd, "wb") as b:
                    os.fchmod(b.fileno(), mode)
                    b.write(old)
                    b.flush()
                    os.fsync(b.fileno())
            except BaseException:
                try:
                    os.unlink(backup)
                except OSError:
                    pass
                raise
            fsync_dir(folder)
            try:
                # over the old bytes, then cut to the new length
                write_over(f, raw)
            except OSError as e:
                try:
                    write_over(f, old)
                except OSError:
                    raise Refused(f"cannot write {shown(path)}: {e.strerror}; the old file could not be put back "
                                  f"either: it is kept in {shown(backup)}") from None
                os.unlink(backup)
                raise
            os.unlink(backup)
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK, blocked)


def write_store(store, data):
    """Writes the file in place without ever leaving it cut short (write_bytes_safely)."""
    path = store_path(store)
    # the bytes first: a value JSON cannot keep is refused before the file is touched
    try:
        raw = (json.dumps(data, indent=4, ensure_ascii=False, allow_nan=False) + "\n").encode("utf-8")
    except UnicodeError:
        raise Refused(f"cannot write {shown(path)}: it holds text that is not valid Unicode (half of a \\ud... "
                      "pair): fix the file first") from None
    except (ValueError, RecursionError):
        raise Refused(f"cannot write {shown(path)}: it holds a value JSON cannot keep, or is nested too deeply: "
                      "fix the file first") from None
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        write_bytes_safely(path, raw)
    except OSError as e:
        raise Refused(f"cannot write {shown(path)}: {e.strerror}; the file was left as it was") from None


MISSING = object()


def lookup(data, key):
    node = data
    for part in key.split("."):
        if not isinstance(node, dict) or part not in node:
            return MISSING
        node = node[part]
    return node


def assign(data, key, value, where):
    parts = key.split(".")
    node = data
    for i, part in enumerate(parts[:-1]):
        if part not in node:
            node[part] = {}
        if not isinstance(node[part], dict):
            raise Refused(f"{where}: {'.'.join(parts[:i + 1])} is not an object in the file: fix the file first")
        node = node[part]
    node[parts[-1]] = value


def remove(data, key):
    """Takes the key out, and the objects this leaves empty. False when it was not there."""
    parts = key.split(".")
    chain = [data]
    for part in parts[:-1]:
        if not isinstance(chain[-1], dict) or part not in chain[-1]:
            return False
        chain.append(chain[-1][part])
    if not isinstance(chain[-1], dict) or parts[-1] not in chain[-1]:
        return False
    del chain[-1][parts[-1]]
    for i in range(len(parts) - 2, -1, -1):
        if chain[i + 1] == {}:
            del chain[i][parts[i]]
    return True


def same(a, b):
    """Equal as JSON values: true is not 1, but 1 is 1.0."""
    if isinstance(a, bool) or isinstance(b, bool):
        return isinstance(a, bool) and isinstance(b, bool) and a == b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return a == b
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(same(x, y) for x, y in zip(a, b))
    if isinstance(a, dict) and isinstance(b, dict):
        return a.keys() == b.keys() and all(same(a[k], b[k]) for k in a)
    return type(a) is type(b) and a == b


# --- The catalogue

class Catalogue:
    def __init__(self):
        try:
            data = json.loads(CATALOGUE.read_text(encoding="utf-8"))
        except OSError as e:  # strerror, not str(e): that one repeats the path in full, home folder included
            raise Refused(f"cannot read the settings catalogue {shown(CATALOGUE)}: {e.strerror}") from None
        except (ValueError, RecursionError):
            raise Refused(f"the settings catalogue {shown(CATALOGUE)} is not valid JSON: install the shell again") from None
        self.entries = {e["id"]: e for e in data.get("entries", [])}
        self.mirrored = data.get("mirrored", {})
        self.ignored = data.get("ignored", {})
        self.files = {}

    def data(self, store):
        if store not in self.files:
            self.files[store] = read_store(store)
        return self.files[store]

    def entry(self, sid):
        """The entry, or Refused with what the id is instead (a copied key, an option Nexus leaves out, a typo)."""
        if sid in self.entries:
            return self.entries[sid]
        if sid in self.mirrored:
            raise Refused(f"{sid} is not a setting of its own: the shell copies it from {self.mirrored[sid]}, "
                          "so use that id")
        # the id is the caller's text: anything but plain id characters is shown escaped, so the refusal stays one line
        name = sid if re.fullmatch(r"[A-Za-z0-9_.:-]+", sid) else repr(sid)
        for pattern, reason in self.ignored.items():
            if not pattern.startswith("_") and fnmatch.fnmatchcase(sid, pattern):
                raise Refused(f"{name} is not offered as a setting: {reason}")
        close = [i for i in ("c:" + sid, "e4:" + sid) if i in self.entries]
        close += [i for i in difflib.get_close_matches(sid, list(self.entries), n=5, cutoff=0.6) if i not in close]
        hint = "Close: " + ", ".join(close) if close else "Search with: settings.py list TEXT"
        raise Refused(f"unknown id {name}. {hint}")

    def value(self, entry):
        """(value, source): source is "file", "default" (not in the file; the catalogue's default), "unknown" (not in
        the file and the default is not in the catalogue) or "unreadable" (an h: or x: id)."""
        if entry["store"] not in STORE_NAMES:
            return None, "unreadable"
        data = self.data(entry["store"])
        v = lookup(data, entry["key"]) if data is not None else MISSING
        if v is not MISSING:
            return v, "file"
        if "default" in entry:
            return entry["default"], "default"
        return None, "unknown"

    def changed(self, entry):
        v, source = self.value(entry)
        return source == "file" and not ("default" in entry and same(v, entry["default"]))

    def why_not(self, entry):
        """Why this command does not change the option, or "" when it does."""
        store, key = entry["store"], entry["key"]
        if store == "h":
            return "it is a Hyprland option, which this command does not write"
        if store == "x":
            return "it is a value a Nexus page works out, not a key in a file"
        if (config_key_problem(key) if store == "e4" else c_key_problem(key)):
            return "it is protected (it holds a command, a path, an address or a security setting)"
        if entry.get("type") not in SETTABLE_TYPES:
            return f"its type ({entry.get('type', 'none')}) can only be edited in Nexus"
        if entry.get("shownBy"):
            # the row is another entry (a percentage, a pattern): its range and checks are in the page, not here
            return f"its Nexus row ({entry['shownBy']}) applies limits this command does not know"
        if entry["type"] == "enum" and not entry.get("options"):
            return "the catalogue has no list of its values"
        return ""


def nexus(entry):
    return f"Change it in Nexus (Super+I), page {entry['route']}."


def is_secret(entry, value):
    leaf = re.split(r"[.:]", entry["key"])[-1]
    return bool(SECRET_LEAF.search(leaf)) and not isinstance(value, (bool, int, float)) and value not in (None, "")


def show(entry, value, source="file"):
    if source == "unreadable":
        return "-"
    if source == "unknown":
        return "(default)"
    if is_secret(entry, value):
        return "(hidden)"
    return json.dumps(value, ensure_ascii=False)


# --- Values

def parse_value(entry, text):
    """The VALUE argument as the JSON value to store, checked against the catalogue. Refused when it does not fit."""
    sid, typ = entry["id"], entry["type"]
    options = entry.get("options") or []

    def bad(why):
        return Refused(f"{sid}: {why}")

    if typ == "enum":
        for o in options:
            if text == o["value"] or text == json.dumps(o["value"]):
                return o["value"]
        fold = [o["value"] for o in options if isinstance(o["value"], str) and o["value"].lower() == text.lower()]
        if len(fold) == 1:
            return fold[0]
        raise bad(f"{text!r} is not one of: " + ", ".join(json.dumps(o["value"], ensure_ascii=False) for o in options))
    if typ == "bool":
        low = text.lower()
        if low in ("true", "on", "yes", "1"):
            return True
        if low in ("false", "off", "no", "0"):
            return False
        raise bad(f"{text!r} is not a bool: use true or false")
    if typ == "string":
        if re.search(r"[\x00-\x1f\x7f]", text):
            raise bad("the value holds a control character (a newline, a tab...)")
        if re.search(r"[\ud800-\udfff]", text):
            # bytes of argv that are not UTF-8 arrive as lone surrogates, which no JSON file can hold
            raise bad("the value is not valid UTF-8 text")
        if "validate" in entry and not re.search(entry["validate"], text):
            raise bad(f"{text!r} does not match {entry['validate']}")
        return text
    # int, real, duration
    try:
        value = int(text)
    except ValueError:
        try:
            value = float(text)
        except ValueError:
            raise bad(f"{text!r} is not a number") from None
        if not math.isfinite(value):
            raise bad(f"{text!r} is not a number") from None
        whole_only = typ == "int" or (typ == "duration" and not isinstance(entry.get("default"), float))
        if whole_only:
            raise bad(f"{text!r} is not a whole number")
    # past 2^53 a JSON number is no longer exact in the shell (JavaScript), which would store another value
    if isinstance(value, int) and abs(value) > MAX_SAFE_INT:
        raise bad(f"{text.strip()} is outside the whole numbers that can be stored exactly "
                  f"(-{MAX_SAFE_INT} to {MAX_SAFE_INT})")
    # an int option is a 32-bit int in the shell (QML, the plugin's IntCodec): a larger one is set aside there
    if typ == "int" and isinstance(value, int) and not -2 ** 31 <= value < 2 ** 31:
        raise bad(f"{text.strip()} is outside the range of a whole-number option (-{2 ** 31} to {2 ** 31 - 1})")
    # a value the row offers by name (0 for Automatic) or the default may sit outside the slider's range
    named = any(same(value, o["value"]) for o in options) or ("default" in entry and same(value, entry["default"]))
    if not named:
        unit = f" {entry['unit']}" if entry.get("unit") and "scale" not in entry else ""
        if "min" in entry and value < entry["min"]:
            raise bad(f"{value} is below the minimum {entry['min']}{unit}")
        if "max" in entry and value > entry["max"]:
            raise bad(f"{value} is above the maximum {entry['max']}{unit}")
    return value


def settle():
    """How long to wait before checking an end-4 write: the shell writes the whole file back from memory 50 ms after
    any change of its own, which can undo a write that lands in that window."""
    try:
        return max(0.0, float(os.environ.get("CAELESTIA4_SETTINGS_WAIT", "0.4")))
    except ValueError:
        return 0.4


def write_e4(cat, key, value, where):
    """Writes one end-4 key and checks it stayed; once more if the shell wrote the old file back."""
    for attempt in (1, 2):
        data = read_store("e4")
        if data is None:
            raise Refused(f"{where}: {shown(store_path('e4'))} is missing: the shell has not created it yet. "
                          "Start the shell once, then try again")
        assign(data, key, value, where)
        write_store("e4", data)
        time.sleep(settle())
        try:
            now = read_store("e4")
        except Refused:
            time.sleep(settle())  # read in the middle of the shell's own write
            now = read_store("e4")
        if now is not None and same(lookup(now, key), value):
            cat.files.pop("e4", None)
            return
    raise Refused(f"{where}: the value did not stay in {shown(store_path('e4'))} (the shell wrote the file back "
                  "twice). Nothing else was changed; try again, or use Nexus")


def requirement_note(cat, entry):
    req = entry.get("requires")
    if not req or req["id"] not in cat.entries:
        return ""
    other = cat.entries[req["id"]]
    try:
        v, source = cat.value(other)
    except Refused:
        return ""
    if source in ("file", "default") and not same(v, req["value"]):
        return f"note: it has no effect until {req['id']} is {json.dumps(req['value'], ensure_ascii=False)}"
    return ""


def c_mirrors(cat, entry):
    """The other shell.json keys the Nexus row writes along with this one (registry `mirrors`), so they stay in step.
    End-4 keys in that list are copied by the shell itself."""
    out = []
    for sid in entry.get("mirrors", []):
        other = cat.entries.get(sid)
        if other and other["store"] == "c" and not c_key_problem(other["key"]) and not other.get("shownBy"):
            out.append(other)
    return out


# --- Commands

def cmd_list(cat, a):
    needle = (a.text or "").lower()
    rows = []
    for sid in sorted(cat.entries):
        e = cat.entries[sid]
        if needle and needle not in " ".join(
                [sid, e.get("title", ""), e.get("desc", ""), e.get("section", ""), " ".join(e.get("keywords", []))]).lower():
            continue
        if a.changed and not cat.changed(e):
            continue
        v, source = cat.value(e)
        rows.append((e, v, source))
    if a.json:
        out = []
        for e, v, source in rows:
            hidden = source in ("file", "default") and is_secret(e, v)
            out.append({"id": e["id"], "type": e.get("type"), "value": "(hidden)" if hidden else v, "source": source,
                        "changed": cat.changed(e), "settable": not cat.why_not(e), "title": e["title"],
                        "route": e["route"]})
        print(json.dumps(out, ensure_ascii=False, indent=1))
        return 0
    if not rows:
        print("No option matches." if needle or a.changed else "The catalogue is empty.")
        return 0
    table = [(e["id"], e.get("type", "-"), show(e, v, source), e["title"], e["route"]) for e, v, source in rows]
    w_id = max(len(r[0]) for r in table)
    w_type = max(len(r[1]) for r in table)
    w_val = min(28, max(len(r[2]) for r in table))
    for sid, typ, val, title, route in table:
        if len(val) > w_val:
            val = val[:w_val - 1] + "…"
        print(f"{sid:<{w_id}}  {typ:<{w_type}}  {val:<{w_val}}  {title}  [{route}]")
    print(f"{len(table)} option(s): id, type, value, title, [Nexus page]. Details: settings.py describe ID")
    return 0


def cmd_describe(cat, a):
    e = cat.entry(a.id)
    v, source = cat.value(e)
    why = cat.why_not(e)
    hidden = source in ("file", "default") and is_secret(e, v)
    if a.json:
        out = dict(e)
        out.update({"value": "(hidden)" if hidden else v, "source": source, "changed": cat.changed(e),
                    "settable": not why, "reason": why or None})
        if e["store"] in STORE_NAMES:
            out["file"] = shown(store_path(e["store"]))
        print(json.dumps(out, ensure_ascii=False, indent=1))
        return 0
    lines = [e["id"], f"  title:     {e['title']}"]
    if e.get("desc"):
        lines.append(f"  desc:      {e['desc']}")
    lines.append(f"  page:      Nexus (Super+I), {e['route']}" + (f", section {e['section']}" if e.get("section") else "")
                 + (" (an advanced row)" if e.get("advanced") else ""))
    typ = e.get("type", "none (an entry point of the page, not a value)")
    for name in ("min", "max", "step"):
        if name in e:
            typ += f", {name} {e[name]}"
    lines.append(f"  type:      {typ}")
    if "unit" in e:
        if "scale" in e:
            lines.append(f"  unit:      Nexus shows the stored value x {e['scale']} in {e['unit']}; "
                         "min, max and VALUE here are the stored value")
        else:
            lines.append(f"  unit:      {e['unit']}")
    if e.get("options"):
        rest = "" if e.get("type") == "enum" else " (named values; others are allowed)"
        lines.append("  options:   " + ", ".join(
            f"{json.dumps(o['value'], ensure_ascii=False)} ({o['label']})" for o in e["options"]) + rest)
    if "validate" in e:
        lines.append(f"  validate:  must match {e['validate']}")
    if "default" in e:
        lines.append(f"  default:   {show(e, e['default'])}")
    elif e["store"] in STORE_NAMES:
        lines.append("  default:   not in the catalogue")
    if e["store"] in STORE_NAMES:
        place = {"file": f"set in {STORE_NAMES[e['store']]}", "default": "the default",
                 "unknown": f"not set in {STORE_NAMES[e['store']]}: the shell's default applies"}[source]
        lines.append(f"  value:     {show(e, v, source) if source != 'unknown' else '-'} ({place})")
        lines.append(f"  file:      {shown(store_path(e['store']))}, key {e['key']}")
    lines.append(f"  applies:   {APPLIES[e.get('applies', 'now')].replace('applies ', '')}")
    if "requires" in e:
        lines.append(f"  requires:  {e['requires']['id']} = {json.dumps(e['requires']['value'], ensure_ascii=False)}")
        note = requirement_note(cat, e)
        if note:
            lines.append(f"             ({note[6:]})")
    if e.get("mirrors"):
        lines.append("  mirrors:   " + ", ".join(e["mirrors"]) + " (kept at the same value)")
    if e.get("shownBy"):
        lines.append(f"  shown by:  {e['shownBy']} (its row in Nexus)")
    lines.append("  can set:   " + (f"no: {why}. {nexus(e)}" if why else "yes (settings.py set / reset)"))
    print("\n".join(lines))
    return 0


def cmd_get(cat, a):
    e = cat.entry(a.id)
    if e["store"] not in STORE_NAMES:
        raise Refused(f"{e['id']} cannot be read here: {cat.why_not(e)}. {nexus(e)}")
    v, source = cat.value(e)
    hidden = source != "unknown" and is_secret(e, v)
    if a.json:
        print(json.dumps({"id": e["id"], "value": "(hidden)" if hidden else v, "source": source},
                         ensure_ascii=False))
    elif source == "unknown":
        print("null")
        print(f"settings.py: {e['id']} is not set in {STORE_NAMES[e['store']]} and its default is not in the "
              "catalogue: the shell's default applies", file=sys.stderr)
    else:
        print(show(e, v, source))
    return 0


def settable(cat, sid, verb):
    e = cat.entry(sid)
    why = cat.why_not(e)
    if why:
        raise Refused(f"cannot {verb} {sid}: {why}. {nexus(e)}")
    return e


def cmd_set(cat, a):
    e = settable(cat, a.id, "set")
    sid, store = e["id"], e["store"]
    new = parse_value(e, a.value)
    old, source = cat.value(e)
    if store == "e4" and cat.data("e4") is None:
        raise Refused(f"cannot set {sid}: {shown(store_path('e4'))} is missing: the shell has not created it yet. "
                      "Start the shell once, then try again")
    extra = c_mirrors(cat, e) if store == "c" else []
    if source in ("file", "default") and same(old, new) and all(same(cat.value(m)[0], new) for m in extra):
        print(f"{sid}: already {show(e, new)}" + (" (the default)" if source == "default" else "") + "; nothing written")
        return 0
    change = f"{sid}: {show(e, old, source)} -> {show(e, new)}"
    if a.dry_run:
        print(f"would set {change} ({APPLIES[e.get('applies', 'now')].replace('applies', 'would apply')}); "
              "nothing written")
        return 0
    if store == "c":
        data = cat.data("c") or {}
        for m in [e] + extra:
            assign(data, m["key"], new, sid)
        write_store("c", data)
        cat.files["c"] = data
    else:
        write_e4(cat, e["key"], new, sid)
    print(f"{change} ({APPLIES[e.get('applies', 'now')]})")
    for m in extra:
        print(f"also set {m['id']} (Nexus keeps it at the same value)")
    note = requirement_note(cat, e)
    if note:
        print(note)
    return 0


def cmd_reset(cat, a):
    e = settable(cat, a.id, "reset")
    sid, store = e["id"], e["store"]
    old, source = cat.value(e)
    if store == "c":
        # the file is sparse: a key that is not there is at its default
        data = cat.data("c")
        targets = [m for m in [e] + c_mirrors(cat, e) if data is not None and lookup(data, m["key"]) is not MISSING]
        if not targets:
            print(f"{sid}: already at its default; nothing written")
            return 0
        to = show(e, e["default"]) if "default" in e else "the default"
        if a.dry_run:
            print(f"would reset {sid}: {show(e, old, source)} -> {to} (by removing the key from shell.json); "
                  "nothing written")
            return 0
        for m in targets:
            remove(data, m["key"])
        write_store("c", data)
        print(f"{sid}: {show(e, old, source)} -> {to} ({APPLIES[e.get('applies', 'now')]})")
        for m in targets:
            if m is not e:
                print(f"also reset {m['id']} (Nexus keeps it at the same value)")
        return 0
    if "default" not in e:
        raise Refused(f"cannot reset {sid}: its default is not in the catalogue. {nexus(e)}")
    if cat.data("e4") is None:
        raise Refused(f"cannot reset {sid}: {shown(store_path('e4'))} is missing: the shell has not created it yet")
    new = e["default"]
    if source == "file" and same(old, new):
        print(f"{sid}: already at its default {show(e, new)}; nothing written")
        return 0
    change = f"{sid}: {show(e, old, source)} -> {show(e, new)}"
    if a.dry_run:
        print(f"would reset {change}; nothing written")
        return 0
    write_e4(cat, e["key"], new, sid)
    print(f"{change} ({APPLIES[e.get('applies', 'now')]})")
    return 0


IDS_HELP = """\
ids:
  c:<key>    a Caelestia option, kept in ~/.config/caelestia/shell.json. The file is sparse: a key that is not in it
             is at its default, and reset removes the key.
  e4:<key>   an end-4 option, kept in ~/.config/illogical-impulse/config.json (every value; the shell writes it).
  h:<key>    a Hyprland option; x:<name> a value a Nexus page works out. Listed and described only.
  Find an id with: settings.py list TEXT. The ids are the ones Nexus (Super+I) uses.

refused by set and reset (exit 1), with the Nexus page to use instead:
  - keys that hold a command, a path or an address, and safeguards: the lock screen (e4:lock.*), idle and
    auto-lock (e4:caelestia.idle.*), suspend on low battery, volume protection
  - types other than bool, int, real, string, enum, duration (lists, maps, fonts, colours, paths, icons)
  - options whose Nexus row is another entry with limits of its own (describe shows "shown by")
  - h: and x: ids
refused, with what to do instead:
  - end-4 keys the shell copies from a Caelestia key (the message names the id to use)
  - an unknown id (close matches are suggested), a value that fails the checks

exit codes: 0 done, 1 refused or failed (one line on stderr), 2 wrong usage
"""


def build_parser():
    raw = argparse.RawDescriptionHelpFormatter
    ap = argparse.ArgumentParser(
        prog="settings.py", formatter_class=raw,
        description="caelestia4: read and change the shell's settings (the options Nexus shows).\n"
                    "The running shell watches its settings files and applies a change without a restart.",
        epilog=IDS_HELP + """
examples:
  settings.py list clock              options whose id, title, description or keywords hold "clock"
  settings.py list --changed          what differs from the defaults
  settings.py describe c:bar.persistent
  settings.py get c:bar.persistent
  settings.py set c:bar.persistent false --dry-run
  settings.py set e4:time.secondPrecision true
  settings.py reset c:bar.persistent
""")
    sub = ap.add_subparsers(dest="command", metavar="COMMAND")

    p = sub.add_parser("list", formatter_class=raw, help="every option: id, type, value, title, Nexus page",
                       description="Lists the options: id, type, current value, title, [Nexus page route].\n"
                                   "The value is the JSON form; '-' for h: and x: ids (not readable here), "
                                   "'(default)' when the\nfile has no value and the default is not in the catalogue, "
                                   "'(hidden)' for a value that looks like a secret.",
                       epilog="--json prints a list of {id, type, value, source, changed, settable, title, route}; "
                              "source is file, default,\nunknown (not in the file, default not in the catalogue) "
                              "or unreadable (h: and x:).\n\n" + IDS_HELP)
    p.add_argument("text", nargs="?", metavar="TEXT",
                   help="only options whose id, title, description, section or keywords hold TEXT (any case)")
    p.add_argument("--changed", action="store_true", help="only options whose value differs from the default")
    p.add_argument("--json", action="store_true", help="machine-readable output")
    p.set_defaults(run=cmd_list)

    p = sub.add_parser("describe", formatter_class=raw, help="everything about one option",
                       description="Shows one option: title, description, Nexus page, type, unit, min/max/step, "
                                   "allowed values, default,\ncurrent value, when a change applies, what it requires, "
                                   "and whether this command can set it (and why not).",
                       epilog="--json prints the catalogue entry plus value, source, changed, settable, reason, "
                              "file.\nWhen a unit comes with a scale, Nexus shows value x scale in that unit; "
                              "VALUE for set is the stored value.\n\n" + IDS_HELP)
    p.add_argument("id", metavar="ID")
    p.add_argument("--json", action="store_true", help="machine-readable output")
    p.set_defaults(run=cmd_describe)

    p = sub.add_parser("get", formatter_class=raw, help="the current value of one option, as JSON",
                       description="Prints the current value as JSON (true, 12, \"text\"). A c: key that is not in "
                                   "shell.json, or any key when\nthe file is missing, gives the default. "
                                   "h: and x: ids are refused.",
                       epilog="--json prints {id, value, source}; source is file, default or unknown (value null: "
                              "the default is not in\nthe catalogue).\n\n" + IDS_HELP)
    p.add_argument("id", metavar="ID")
    p.add_argument("--json", action="store_true", help="machine-readable output")
    p.set_defaults(run=cmd_get)

    p = sub.add_parser("set", formatter_class=raw, help="change one option",
                       description="Checks VALUE (type, allowed values, min/max, the option's pattern), writes it "
                                   "and prints old -> new and\nwhen it applies. Nothing is written when the value "
                                   "is already there.",
                       epilog="""\
VALUE by type (settings.py describe ID shows the type and the limits):
  bool      true or false (on/off, yes/no, 1/0 also work)
  int       a whole number         real      a number (not nan or inf)
  duration  a number in the option's unit
  string    the text as it is (quote it for the shell; no control characters)
  enum      one of the option's values
  A VALUE that starts with a dash goes after "--": settings.py set ID -- -5

An end-4 (e4:) write is read back after a moment and written once more if the shell replaced it; it fails with
exit 1 when the value still did not stay. Setting a c: key creates shell.json when it is missing; an e4: key
needs config.json to exist (the shell creates it at its first start).

""" + IDS_HELP)
    p.add_argument("id", metavar="ID")
    p.add_argument("value", metavar="VALUE")
    p.add_argument("--dry-run", action="store_true", help="check everything and print the change, write nothing")
    p.set_defaults(run=cmd_set)

    p = sub.add_parser("reset", formatter_class=raw, help="put one option back to its default",
                       description="Back to the default: a c: key is removed from shell.json (the file is sparse), "
                                   "an e4: key gets the\ncatalogue's default. The same options are refused as for set.",
                       epilog=IDS_HELP)
    p.add_argument("id", metavar="ID")
    p.add_argument("--dry-run", action="store_true", help="print the change, write nothing")
    p.set_defaults(run=cmd_reset)
    return ap


def main(argv=None):
    ap = build_parser()
    a = ap.parse_args(argv)
    if not a.command:
        ap.print_usage(sys.stderr)
        print("settings.py: a command is needed (settings.py --help)", file=sys.stderr)
        return 2
    # a file may hold half of a \ud... pair: print it as that escape (still JSON) instead of failing
    sys.stdout.reconfigure(errors="backslashreplace")
    try:
        rc = a.run(Catalogue(), a)
        sys.stdout.flush()  # here, so a reader that left (`settings.py list | head`) is caught below, not at exit
        return rc
    except Refused as e:
        print(f"settings.py: {e}", file=sys.stderr)
        return 1
    except RecursionError:
        print("settings.py: a settings file is nested too deeply to read: fix the file first", file=sys.stderr)
        return 1
    except BrokenPipeError:
        # point stdout away so the exit flush stays quiet
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        return 0


if __name__ == "__main__":
    sys.exit(main())
