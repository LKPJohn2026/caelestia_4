#!/usr/bin/env python3
"""caelestia4: the panic key's exec path (Super+Shift+Esc). Stops the sidebar's agent, its computer-use servers and
ydotool, even when the shell itself is stuck.

Usage: python3 -I agent-panic.py   (no arguments; the key bind runs it every time, and it is safe to run twice)

Why a script: a hung shell never handles the bind's `global`, so the bind pairs it with an exec of this file. The
shell's own panic() stops its agent too; this one does not rely on the shell at all.

What it reads: $XDG_RUNTIME_DIR/caelestia4-temp/acp/panic.json, written by AcpClient.qml when the agent starts:
  { "version": 1, "rootPid": N, "startedAt": TICKS, "stopYdotool": bool,
    "hands": [ { "name": "...", "stop": [argv...], "match": "..." } ] }
It is used only when it is a regular file of ours, not writable by others, in a folder of ours. Anything else (or
no file) skips steps 1-3, and steps 4-5 still run.
1. The agent. rootPid is the pid the shell knows: `timeout`'s, which runs acp-relay.py, which starts the agent in a
   session and group of its own (and Claude Code's tools and servers may make more). So one group kill is not
   enough: this walks the process tree. Only when rootPid's start time (field 22 of /proc/PID/stat) equals
   startedAt, it is our user's, and its command line has acp-relay.py as an argument (so a reused pid is never
   hit). Every descendant (our uid only) is found in one /proc scan and stopped (SIGSTOP) leaves first, so nothing
   types or forks after that; one more scan stops children forked meanwhile; then each one is killed (SIGKILL) and
   so is rootPid's group. Collecting before killing matters: a killed parent's children move to another parent and
   drop out of the tree. A process that left the tree by a double fork is not reached here (steps 2 and 3 are for
   those).
2. Computer-use ("hands") servers: each entry's `stop` argv is run (3 s at most), then our own processes whose
   command line holds `match` (a plain substring of at least 6 characters, never a pattern) get TERM, then KILL
   after 2 s.
3. ydotool: with stopYdotool, `systemctl --user stop ydotool.service`. Never started again here.
4. $XDG_RUNTIME_DIR/caelestia4-temp/acp/panic.stamp gets { version, at (epoch ms), stopped: [...] } (0600), so a
   live shell can say what happened and offer to start ydotool again. `stopped` holds "agent", "hands:<name>" and
   "ydotool".
5. One critical notification, "Agent stopped", in fixed English words (the script has no translations).
No synthetic key events (no key-up for held keys: that would be simulated input). Exit 0 even when nothing ran. The
whole run stays under 8 s. Nothing about the agent's work is read or logged: only pids, counts and exit codes.
Standard library only; run as python3 -I.
"""
import json
import os
import re
import signal
import stat
import subprocess
import sys
import time

BUDGET = 7.0                     # seconds for the steps; with the notification (0.5 s at least) under 8
AGENT_WAIT = 2.0                 # for the agent's processes to vanish after the KILL
STOP_TIMEOUT = 3.0               # each hands server's own stop command
MATCH_GRACE = 2.0                # TERM, then KILL after this
YDOTOOL_TIMEOUT = 5.0
NOTIFY_TIMEOUT = 2.0
MAX_FILE = 64 * 1024
MAX_HANDS = 32
MIN_MATCH = 6
MAX_MATCH = 256
MAX_ARGV = 32
MAX_ARG = 1024
NAME = re.compile(r"[A-Za-z0-9_-]{1,64}\Z")
RELAY = "acp-relay.py"

START = time.monotonic()


def left(cap):
    """Seconds a step may still take: its own cap, or what is left of the run's budget, whichever is less"""
    return max(0.0, min(cap, BUDGET - (time.monotonic() - START)))


def runtime_dir():
    # The same folder as the shell's Directories.tempBase
    return os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "caelestia4-temp", "acp")


def private_dir(path):
    """True when path is a real folder of ours that no one else can write to"""
    try:
        st = os.lstat(path)
    except OSError:
        return False
    return stat.S_ISDIR(st.st_mode) and st.st_uid == os.getuid() and not st.st_mode & 0o022


# --- /proc ---

def proc_stat(pid):
    """(ppid, pgrp, start ticks, state) of pid, or None. The name in parentheses can hold anything, so the fields
    are read after its last ')'"""
    try:
        with open(f"/proc/{pid}/stat", "rb") as f:
            rest = f.read().rsplit(b")", 1)[1].split()
        return int(rest[1]), int(rest[2]), int(rest[19]), rest[0].decode("ascii", "replace")
    except (OSError, IndexError, ValueError):
        return None


def proc_uid(pid):
    try:
        return os.stat(f"/proc/{pid}").st_uid
    except OSError:
        return None


def proc_args(pid):
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            data = f.read(1 << 20)
    except OSError:
        return []
    return [a.decode("utf-8", "replace") for a in data.split(b"\0") if a]


def own_pids():
    """{pid: (ppid, pgrp, start)} of every process of our uid, from one /proc scan"""
    uid = os.getuid()
    out = {}
    try:
        names = os.listdir("/proc")
    except OSError:
        return out
    for name in names:
        if not name.isdigit():
            continue
        pid = int(name)
        if proc_uid(pid) != uid:
            continue
        st = proc_stat(pid)
        if st:
            out[pid] = st[:3]
    return out


def protected():
    """Our own pid and every ancestor's: never signalled, whatever a file says"""
    keep = set()
    pid = os.getpid()
    while pid > 1 and pid not in keep:
        keep.add(pid)
        st = proc_stat(pid)
        if not st:
            break
        pid = st[0]
    keep.add(1)
    return keep


def gone(pid):
    st = proc_stat(pid)
    return st is None or st[3] in ("Z", "X")


def signal_if_same(pid, start, sig):
    """Signals pid only while it is still the process we found (same start time): no reused pid is hit"""
    st = proc_stat(pid)
    if not st or st[2] != start:
        return False
    try:
        os.kill(pid, sig)
        return True
    except (ProcessLookupError, PermissionError):
        return False


def wait_gone(pids, seconds):
    deadline = time.monotonic() + seconds
    while True:
        if all(gone(p) for p in pids):
            return True
        if time.monotonic() >= deadline:
            return False
        time.sleep(0.05)


# --- panic.json ---

def read_config(folder):
    """The checked contents of panic.json, or None"""
    if not private_dir(folder):
        return None
    try:
        fd = os.open(os.path.join(folder, "panic.json"), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError:
        return None
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_mode & 0o022 or st.st_size > MAX_FILE:
            return None
        with os.fdopen(fd, "rb", closefd=False) as f:
            data = json.loads(f.read(MAX_FILE + 1).decode("utf-8"))
    except (OSError, ValueError, UnicodeDecodeError):
        return None
    finally:
        os.close(fd)
    if not isinstance(data, dict) or data.get("version") != 1:
        return None
    return data


def is_int(v):
    return isinstance(v, int) and not isinstance(v, bool)


def hands_entries(cfg):
    """The valid hands entries: (name, stop argv or None, match or None). Bad parts are left out"""
    out = []
    raw = cfg.get("hands")
    if not isinstance(raw, list):
        return out
    for e in raw[:MAX_HANDS]:
        if not isinstance(e, dict) or not isinstance(e.get("name"), str) or not NAME.match(e["name"]):
            continue
        stop = e.get("stop")
        if not (isinstance(stop, list) and 0 < len(stop) <= MAX_ARGV
                and all(isinstance(a, str) and 0 < len(a) <= MAX_ARG and "\0" not in a for a in stop)):
            stop = None
        match = e.get("match")
        if not (isinstance(match, str) and MIN_MATCH <= len(match) <= MAX_MATCH and "\0" not in match):
            match = None
        out.append((e["name"], stop, match))
    return out


# --- 1. the agent ---

def agent_root(cfg):
    """rootPid and its process group when the pid-reuse guard passes, else None"""
    root, started = cfg.get("rootPid"), cfg.get("startedAt")
    if not is_int(root) or not is_int(started) or root <= 1 or root in protected():
        return None
    st = proc_stat(root)
    if not st or st[2] != started or st[3] in ("Z", "X") or proc_uid(root) != os.getuid():
        return None
    if not any(os.path.basename(a) == RELAY for a in proc_args(root)[1:]):
        return None
    return root, st[1]


def descendants(table, roots):
    """Every pid under roots (roots included) in table, each with its depth"""
    children = {}
    for pid, (ppid, _, _) in table.items():
        children.setdefault(ppid, []).append(pid)
    depth = {r: 0 for r in roots if r in table}
    todo = list(depth)
    while todo:
        pid = todo.pop()
        for c in children.get(pid, ()):
            if c not in depth:
                depth[c] = depth[pid] + 1
                todo.append(c)
    return depth


def stop_agent(cfg):
    """Returns how many processes were killed"""
    found = agent_root(cfg)
    if not found:
        return 0
    root, group = found
    keep = protected()
    table = own_pids()
    if root not in table:
        return 0
    depth = descendants(table, [root])
    starts = {p: table[p][2] for p in depth if p not in keep}
    # Leaves first, so a parent never sees a child stop and starts another
    for pid in sorted(starts, key=lambda p: -depth[p]):
        signal_if_same(pid, starts[pid], signal.SIGSTOP)
    # Children forked between the scan and the stops
    table = own_pids()
    more = descendants(table, list(starts))
    for pid in sorted(more, key=lambda p: -more[p]):
        if pid not in starts and pid not in keep:
            starts[pid] = table[pid][2]
            signal_if_same(pid, starts[pid], signal.SIGSTOP)
    killed = [p for p in starts if signal_if_same(p, starts[p], signal.SIGKILL)]
    # The group is rootPid's own (timeout leads one); never ours or an ancestor's
    keep_groups = {os.getpgid(0)} | {st[1] for st in map(proc_stat, keep) if st}
    if group > 1 and group not in keep_groups:
        try:
            os.killpg(group, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
    wait_gone(killed, left(AGENT_WAIT))
    return len(killed)


# --- 2. hands servers ---

def stop_hands(entries):
    """Returns the names of the entries that stopped something"""
    done = set()
    procs = []
    for name, stop, _ in entries:
        if not stop:
            continue
        try:
            p = subprocess.Popen(stop, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL, start_new_session=True)
            procs.append((name, p))
        except OSError:
            pass
    deadline = time.monotonic() + left(STOP_TIMEOUT)
    for name, p in procs:
        try:
            if p.wait(timeout=max(0.0, deadline - time.monotonic())) == 0:
                done.add(name)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(p.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
            p.wait()
    matches = [(name, m) for name, _, m in entries if m]
    if matches:
        keep = protected()
        hits = {}
        for pid, (_, _, start) in own_pids().items():
            if pid in keep:
                continue
            line = " ".join(proc_args(pid))
            for name, m in matches:
                if m in line:
                    hits[pid] = start
                    done.add(name)
        for pid, start in hits.items():
            signal_if_same(pid, start, signal.SIGTERM)
        if not wait_gone(list(hits), left(MATCH_GRACE)):
            for pid, start in hits.items():
                signal_if_same(pid, start, signal.SIGKILL)
    return sorted(done)


# --- 3. ydotool ---

def stop_ydotool():
    try:
        r = subprocess.run(["systemctl", "--user", "stop", "ydotool.service"], stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=left(YDOTOOL_TIMEOUT))
        return r.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


# --- 4. and 5. ---

def write_stamp(folder, stopped):
    try:
        os.makedirs(folder, mode=0o700, exist_ok=True)
    except OSError:
        return False
    if not private_dir(folder):
        return False
    path = os.path.join(folder, "panic.stamp")
    tmp = os.path.join(folder, f".panic.stamp.{os.getpid()}")
    data = json.dumps({"version": 1, "at": int(time.time() * 1000), "stopped": stopped}).encode()
    try:
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        try:
            os.write(fd, data)
        finally:
            os.close(fd)
        os.replace(tmp, path)
        return True
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        return False


def summary(stopped):
    parts = []
    if "agent" in stopped:
        parts.append("the agent")
    hands = sum(1 for s in stopped if s.startswith("hands:"))
    if hands:
        parts.append(f"{hands} computer-use tool" + ("s" if hands > 1 else ""))
    if "ydotool" in stopped:
        parts.append("ydotool")
    return ("Stopped: " + ", ".join(parts) + ".") if parts else "Nothing was running."


def notify(stopped):
    try:
        subprocess.run(["notify-send", "-a", "caelestia4", "-u", "critical", "Agent stopped", summary(stopped)],
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=max(0.5, left(NOTIFY_TIMEOUT)))
    except (OSError, subprocess.TimeoutExpired):
        pass


def main():
    if len(sys.argv) > 1:
        print("usage: python3 -I agent-panic.py", file=sys.stderr)
        return 2
    folder = runtime_dir()
    cfg = read_config(folder)
    stopped = []
    killed = 0
    if cfg is not None:
        killed = stop_agent(cfg)
        if killed:
            stopped.append("agent")
        stopped += ["hands:" + n for n in stop_hands(hands_entries(cfg))]
        if cfg.get("stopYdotool") is True and stop_ydotool():
            stopped.append("ydotool")
    write_stamp(folder, stopped)
    notify(stopped)
    print(f"agent-panic: config={'yes' if cfg is not None else 'no'} killed={killed} "
          f"stopped={len(stopped)} took={time.monotonic() - START:.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
