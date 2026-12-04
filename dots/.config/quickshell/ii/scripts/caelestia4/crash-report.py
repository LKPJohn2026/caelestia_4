#!/usr/bin/env python3
"""caelestia4: a short, redacted report of what crashed since a time, for the shell's crash hand-off.

  crash-report.py --since EPOCH [--scope shell|units|all] [--max-bytes 16384] [--journal-lines 50]

Prints one JSON object and writes nothing:
  {"version": 1, "events": [{"kind", "at", "title", "lines": [...]}, ...], "until": EPOCH,
   "monitorsRedacted": bool, "cut": bool}
kind is "qs-crash" (a Quickshell crash folder), "coredump" or "unit-failed"; at is epoch seconds; until is the time
this run started, the --since of the next one. Read-only sources, each command with argv and a 10 s limit:
  1. ~/.cache/quickshell/crashes/<id>/report.txt newer than --since: only the Version and Instance sections (known
     keys), the first 60 Stacktrace lines and the last 40 Log Tail lines. Never the System Information or Environment
     sections, never the log file beside it.
  2. coredumpctl list --json=short: exe (the name only), signal and time of our own uid's dumps. Scope shell: only
     quickshell/qs; units: also the main pid of a failed caelestia4-* unit; all: every one of ours. Never coredumpctl
     info, dump or debug (core files and command lines stay out).
  3. systemctl --user list-units --state=failed: the units of the scope (shell: caelestia4-shell.service; units:
     caelestia4-*; all: every one) that failed since --since, each with its last --journal-lines journal lines.
  4. hyprctl monitors -j: the screen names, descriptions, makes, models and serials, only to remove them from the
     text ([monitor]). When it can't be read the report is still made, with "monitorsRedacted": false.
Every text goes through redact.py (secrets, e-mail and MAC addresses, $HOME as ~). Over --max-bytes, journal and log
tail lines go first (oldest first), then stack lines (from the bottom), and "cut" is true.

Exit codes: 0 printed (also when a source could not be read), 2 wrong usage.
"""
import argparse
import importlib.util
import json
import os
import re
import select
import signal
import stat
import subprocess
import sys
import time

COMMAND_TIMEOUT = 10.0
# The most read from one command or one file
OUTPUT_CAP = 4 * 1024 * 1024
MAX_FOLDERS = 10
MAX_COREDUMPS = 20
MAX_UNITS = 10
TITLE_CUT = 200
LINE_CUT = 400
STACK_LINES = 60
LOG_TAIL_LINES = 40
VERSION_LINES = 6
MIN_MAX_BYTES = 1024
MIN_WORD = 3
SHELL_UNIT = "caelestia4-shell.service"
SHELL_EXES = ("quickshell", "qs")
# The Instance lines kept, by key; any other line there is left out
INSTANCE_KEYS = ("Signal", "Crashed process ID", "Run ID", "Shell ID", "Config Path")
UNIT_NAME = re.compile(r"^[A-Za-z0-9:_.\\@-]+\.[a-z]+$")
SECTION = re.compile(r"^=====\s*(.+?)\s*=====\s*$")
# C0 controls but tab, and DEL: a log line may hold colour codes
CONTROL = re.compile(r"[\x00-\x08\x0a-\x1f\x7f]")


def load_redact():
    # python3 -I leaves this folder off the import path, so the sibling is loaded by its path
    path = os.path.join(os.path.dirname(os.path.realpath(__file__)), "redact.py")
    spec = importlib.util.spec_from_file_location("c4redact", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


REDACT = load_redact()
HOME = os.environ.get("HOME") or os.path.expanduser("~")


def timeout_seconds():
    # C4_CRASH_TIMEOUT only shortens the wait (the test uses it); 10 seconds is the most a command ever gets
    try:
        return min(COMMAND_TIMEOUT, max(0.05, float(os.environ.get("C4_CRASH_TIMEOUT", COMMAND_TIMEOUT))))
    except ValueError:
        return COMMAND_TIMEOUT


def run(*argv):
    """(exit code, stdout) of a command, or None when it is missing, too slow, too loud or cannot be started."""
    env = dict(os.environ, LC_ALL="C", SYSTEMD_COLORS="0", SYSTEMD_PAGER="", PAGER="cat")
    try:
        # Its own session, so that a child it left behind is stopped with it and cannot hold the pipe open
        proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                env=env, start_new_session=True)
    except OSError:
        return None
    deadline = time.monotonic() + timeout_seconds()
    chunks, size, done = [], 0, False
    try:
        fd = proc.stdout.fileno()
        while size <= OUTPUT_CAP:
            left = deadline - time.monotonic()
            if left <= 0 or not select.select([fd], [], [], left)[0]:
                break
            chunk = os.read(fd, 65536)
            if not chunk:
                done = True
                break
            size += len(chunk)
            chunks.append(chunk)
        if done:
            proc.wait(timeout=max(0.05, deadline - time.monotonic()))
    except (OSError, ValueError, subprocess.TimeoutExpired):
        done = False
    if not done:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            pass
    try:
        proc.stdout.close()
        proc.wait(timeout=1)
    except (OSError, subprocess.TimeoutExpired):
        pass
    if not done or size > OUTPUT_CAP:
        return None
    return proc.returncode, b"".join(chunks).decode("utf-8", "replace")


def run_json(*argv):
    res = run(*argv)
    if res is None or res[0] != 0:
        return None
    try:
        return json.loads(res[1])
    except (ValueError, RecursionError):
        return None


def clean(text, cut=LINE_CUT):
    text = CONTROL.sub(" ", str(text)).rstrip()
    return text if len(text) <= cut else text[:cut] + "…"


def cache_dir():
    value = os.environ.get("XDG_CACHE_HOME") or ""
    return value if value.startswith("/") else os.path.join(HOME, ".cache")


def read_file(path):
    """The text of a regular file of ours, at most OUTPUT_CAP bytes; None for anything else."""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
    except OSError:
        return None
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
            return None
        return os.read(fd, OUTPUT_CAP).decode("utf-8", "replace")
    except OSError:
        return None
    finally:
        os.close(fd)


def sections(text):
    out, name = {}, None
    for line in text.splitlines():
        m = SECTION.match(line)
        if m:
            name = m.group(1)
            out.setdefault(name, [])
        elif name is not None:
            out[name].append(line)
    return out


def section(parts, prefix):
    for name, lines in parts.items():
        if name.lower().startswith(prefix):
            return lines
    return []


def qs_crashes(since):
    base = os.path.join(cache_dir(), "quickshell", "crashes")
    found = []
    try:
        entries = list(os.scandir(base))
    except OSError:
        return []
    for entry in entries:
        try:
            if not entry.is_dir(follow_symlinks=False):
                continue
            st = os.lstat(os.path.join(entry.path, "report.txt"))
        except OSError:
            continue
        if stat.S_ISREG(st.st_mode) and st.st_mtime >= since:
            found.append((st.st_mtime, entry.path))
    found.sort()
    events = []
    for mtime, path in found[-MAX_FOLDERS:]:
        text = read_file(os.path.join(path, "report.txt"))
        if text is None:
            continue
        parts = sections(text)
        version = [clean(l) for l in section(parts, "version") if l.strip()][:VERSION_LINES]
        instance, sig = [], ""
        for line in section(parts, "instance"):
            key, sep, value = line.partition(":")
            if sep and key.strip() in INSTANCE_KEYS:
                instance.append(clean(key.strip() + ": " + value.strip()))
                if key.strip() == "Signal":
                    sig = value.strip()
        stack = [clean(l) for l in section(parts, "stacktrace") if l.strip()][:STACK_LINES]
        tail = [clean(l) for l in section(parts, "log tail") if l.strip()][-LOG_TAIL_LINES:]
        title = "Quickshell crashed" + (f" ({sig})" if sig else "")
        events.append({
            "kind": "qs-crash", "at": int(mtime), "title": title,
            "parts": [("keep", "== Version", version), ("keep", "== Instance", instance),
                      ("stack", "== Stacktrace", stack), ("log", "== Log tail", tail)],
        })
    return events


def signal_name(sig):
    try:
        return signal.Signals(int(sig)).name
    except (ValueError, TypeError):
        return clean(sig, 20)


def coredump_list(since):
    data = run_json("coredumpctl", "list", "--json=short", "--no-pager", f"--since=@{int(since)}")
    return data if isinstance(data, list) else []


def failed_units():
    data = run_json("systemctl", "--user", "list-units", "--state=failed", "-o", "json", "--no-pager")
    if not isinstance(data, list):
        return []
    names = []
    for row in data:
        name = row.get("unit") if isinstance(row, dict) else None
        if isinstance(name, str) and UNIT_NAME.match(name) and name not in names:
            names.append(name)
    return names


def unit_info(name):
    """(main pid, epoch seconds of its last state change) of a unit; either may be None."""
    res = run("systemctl", "--user", "show", name, "-p", "ExecMainPID", "-p", "StateChangeTimestamp",
              "--timestamp=unix", "--no-pager")
    pid = when = None
    if res is None or res[0] != 0:
        return pid, when
    for line in res[1].splitlines():
        key, _, value = line.partition("=")
        if key == "ExecMainPID" and value.strip().isdigit() and int(value) > 0:
            pid = int(value)
        elif key == "StateChangeTimestamp" and re.fullmatch(r"@\d+", value.strip()):
            when = int(value.strip()[1:])
    return pid, when


def in_scope(unit, scope):
    if scope == "shell":
        return unit == SHELL_UNIT
    if scope == "units":
        return unit.startswith("caelestia4-")
    return True


def unit_events(since, scope, journal_lines):
    events, main_pids = [], set()
    for unit in failed_units():
        if not in_scope(unit, scope):
            continue
        pid, when = unit_info(unit)
        if pid is not None and unit.startswith("caelestia4-"):
            main_pids.add(pid)
        # A unit that failed before --since was told about already (or is older than the watch)
        if when is None or when < since or len(events) >= MAX_UNITS:
            continue
        res = run("journalctl", "--user", "-u", unit, "-n", str(journal_lines), "-o", "cat", "--no-pager")
        lines = [clean(l) for l in res[1].splitlines() if l.strip()] if res and res[0] == 0 else []
        events.append({"kind": "unit-failed", "at": when, "title": f"{unit} failed",
                       "parts": [("log", "", lines[-journal_lines:] if journal_lines else [])]})
    return events, main_pids


def coredump_events(since, scope, main_pids):
    uid = os.getuid()
    events = []
    for row in coredump_list(since):
        if not isinstance(row, dict):
            continue
        try:
            if int(row.get("uid")) != uid:
                continue
            at = int(row.get("time")) / 1e6
            pid = int(row.get("pid"))
        except (TypeError, ValueError):
            continue
        if at < since:
            continue
        exe = os.path.basename(str(row.get("exe") or ""))
        if scope == "shell" and exe not in SHELL_EXES:
            continue
        if scope == "units" and exe not in SHELL_EXES and pid not in main_pids:
            continue
        sig = signal_name(row.get("sig"))
        events.append({"kind": "coredump", "at": int(at), "title": clean(f"{exe} dumped core ({sig})"),
                       "parts": [("keep", "", [clean(f"Program: {exe}"), clean(f"Signal: {sig}")])]})
    return events[-MAX_COREDUMPS:]


def monitor_words():
    """The words of `hyprctl monitors all -j` to remove (also monitors disabled or unplugged since: the log may name
    them), else of `hyprctl monitors -j`; None when neither could be read."""
    data = run_json("hyprctl", "monitors", "all", "-j")
    if not isinstance(data, list):
        data = run_json("hyprctl", "monitors", "-j")
    if not isinstance(data, list):
        return None
    words = set()
    for mon in data:
        if not isinstance(mon, dict):
            continue
        for key in ("name", "description", "make", "model", "serial"):
            value = mon.get(key)
            if isinstance(value, str) and len(value.strip()) >= MIN_WORD:
                words.add(value.strip())
    return sorted(words)


def flatten(event):
    lines = []
    for _, head, part in event["parts"]:
        if part:
            lines += ([head] if head else []) + part
    return {"kind": event["kind"], "at": event["at"], "title": event["title"], "lines": lines}


def dump(report):
    return json.dumps(report, ensure_ascii=False, separators=(",", ":"))


def size_of(events, head):
    return len(dump(dict(head, events=[flatten(e) for e in events])).encode())


def line_cost(line):
    return len(json.dumps(line, ensure_ascii=False).encode()) + 1


def fit(events, head, max_bytes):
    """Drop lines (log and journal from the oldest, then stack from the bottom), then whole events, until it fits."""
    size = size_of(events, head)
    if size <= max_bytes:
        return events, False
    for kind, take in (("log", 0), ("stack", -1)):
        while size > max_bytes:
            parts = [p for e in events for p in e["parts"] if p[0] == kind and p[2]]
            if not parts:
                break
            # From the longest one, so that every event keeps some of its lines as long as it can
            part = max(parts, key=lambda p: len(p[2]))
            size -= line_cost(part[2].pop(take))
            if size <= max_bytes:
                size = size_of(events, head)
    while size > max_bytes and events:
        events.pop(0)
        size = size_of(events, head)
    return events, True


def main(argv):
    parser = argparse.ArgumentParser(prog="crash-report.py", add_help=True)
    parser.add_argument("--since", type=float, required=True)
    parser.add_argument("--scope", choices=("shell", "units", "all"), default="shell")
    parser.add_argument("--max-bytes", type=int, default=16384)
    parser.add_argument("--journal-lines", type=int, default=50)
    args = parser.parse_args(argv)
    if args.since < 0 or args.journal_lines < 0 or args.max_bytes < MIN_MAX_BYTES:
        parser.error(f"--since and --journal-lines are not negative, --max-bytes is at least {MIN_MAX_BYTES}")
    journal_lines = min(args.journal_lines, 1000)
    until = round(time.time(), 3)

    units, main_pids = unit_events(args.since, args.scope, journal_lines)
    events = qs_crashes(args.since) + coredump_events(args.since, args.scope, main_pids) + units
    events.sort(key=lambda e: e["at"])

    words, monitors_ok = [], True
    if events:
        found = monitor_words()
        if found is None:
            monitors_ok = False
        else:
            words = found
    for event in events:
        event["title"] = clean(REDACT.redact(event["title"], words), TITLE_CUT)
        event["parts"] = [(kind, head, [REDACT.redact(line, words) for line in part])
                          for kind, head, part in event["parts"]]

    head = {"version": 1, "until": until, "monitorsRedacted": monitors_ok, "cut": False}
    events, cut = fit(events, head, args.max_bytes)
    report = dict(head, cut=cut, events=[flatten(e) for e in events])
    sys.stdout.write(dump(report) + "\n")
    return 0


if __name__ == "__main__":
    os.umask(0o077)
    try:
        sys.exit(main(sys.argv[1:]))
    except BrokenPipeError:
        sys.exit(0)
