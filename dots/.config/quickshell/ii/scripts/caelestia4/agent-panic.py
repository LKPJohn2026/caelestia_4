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
no file) disables only ACP cleanup. Independently, rotate builtin.epoch and find the shell's timeout launchers
by their fixed arguments. Start the sibling Review sweep concurrently with those checks, even if rotation failed.
When idle, no stop command, ydotool stop, stamp or notification is needed.
1. The agent. rootPid is the pid the shell knows: `timeout`'s, which runs acp-relay.py, which starts the agent in a
   session and group of its own (and Claude Code's tools and servers may make more). So one group kill is not
   enough: this walks the process tree. Only when rootPid's start time (field 22 of /proc/PID/stat) equals
   startedAt, it is our user's, and its command line has acp-relay.py as an argument (so a reused pid is never
   hit). Every descendant (our uid only) is found in one /proc scan and stopped (SIGSTOP) leaves first, so nothing
   types or forks after that; one more scan stops children forked meanwhile; then each one is killed (SIGKILL) and
   so is rootPid's group. Collecting before killing matters: a killed parent's children move to another parent and
   drop out of the tree. A process that left the tree by a double fork is not reached here (steps 2 and 3 are for
   those).
2. Computer-use ("hands") servers: each entry's `stop` argv is run (3 s at most), then our own processes that are
   the `match` program (at least 6 characters, never a pattern) get TERM, then KILL after 2 s. A process is that
   program when its argv[0], or the script an interpreter runs (python, node, uv, npx, env, timeout, sh and the like:
   the first argument that is not an option, an option's value or a subcommand such as `run`), is `match` itself,
   ends in /`match`, is named `match` plus an extension (.py, .js...), is an entry script (main.py, index.js...) in
   a `match` folder, or is the module of `python -m match`. `sh -c` counts only the first word of its script;
   python -c and node -e are code, never a program. A process that only has the text in an argument (an editor or
   grep on a file of that name, a shell script that names a path to it) is left alone. Not seen through: launchers
   such as docker or flatpak (the entry's stop command is for those).
3. ydotool: with stopYdotool, `systemctl --user stop ydotool.service`. Never started again here.
4. $XDG_RUNTIME_DIR/caelestia4-temp/acp/panic.stamp gets { version, at (epoch ms), stopped: [...] } (0600), so a
   live shell can say what happened and offer to start ydotool again. `stopped` holds "builtin-request", "builtin-command", "agent", "hands:<name>" and
   "ydotool".
5. One critical notification, "Agent stopped", in the shell's language (tr.py; English when that can't be read). It
   comes last, after every kill, and its words are looked up only then, so it never holds up the kill path. The notification server is the shell's: with the shell
   stuck it times out (2 s) and is lost, and the shell shows the stamp's line and the blocked tools when it resumes.
No synthetic key events (no key-up for held keys: that would be simulated input). Exit 0 even when nothing ran. The
whole run stays under 8 s. Nothing about the agent's work is read or logged: only pids, counts and exit codes.
Standard library only; run as python3 -I.
"""
import importlib.util
import json
import os
import re
import shlex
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
# Programs that run another one named in their arguments: the hands match looks past them (step 2)
RUNNERS = re.compile(r"(python[0-9.]*|pypy[0-9.]*|node(js)?|bun|bunx|deno|uv|uvx|npx|npm|pnpm|pnpx|yarn|ruby|"
                     r"perl|env|timeout|sh|bash|dash|zsh|fish)\Z")
# Their subcommands that come before the program: `uv run X`, `uv tool run X`, `npm exec X`, `pnpm dlx X`, `bun x X`
SUBCOMMANDS = {"run", "tool", "exec", "x", "dlx"}
# Each runner's options whose value is the next argument, so that value is never taken for the program
VALUE_OPTS = {
    "python": {"-X", "-W", "-Q", "--check-hash-based-pycs"},
    "node": {"-r", "--require", "--import", "--loader", "--experimental-loader", "--env-file", "--conditions", "-C",
             "--input-type", "--title"},
    "uv": {"--with", "--with-editable", "--with-requirements", "--directory", "--project", "--python", "-p", "--from",
           "--index", "--index-url", "--extra-index-url", "--default-index", "--package", "--extra", "--group",
           "--cache-dir", "--config-file", "--env-file"},
    "npm": {"-p", "--package", "--prefix", "-w", "--workspace", "--registry", "--cache"},
    "env": {"-u", "--unset", "-C", "--chdir"},
    "timeout": {"-s", "--signal", "-k", "--kill-after"},
    "shell": {"-o", "+o", "-O", "+O"},
}
FAMILIES = [("python", re.compile(r"(python[0-9.]*|pypy[0-9.]*)\Z")), ("node", re.compile(r"(node(js)?|bun|deno)\Z")),
            ("uv", re.compile(r"uvx?\Z")), ("npm", re.compile(r"(npx|npm|pnpm|pnpx|yarn|bunx)\Z")),
            ("env", re.compile(r"env\Z")), ("timeout", re.compile(r"timeout\Z")),
            ("shell", re.compile(r"(sh|bash|dash|zsh|fish)\Z"))]
SCRIPT_EXT = re.compile(r"\.(py|pyz|js|mjs|cjs|ts|sh|rb|pl)\Z")
# A package's entry script, run from a folder named after the program
ENTRY = re.compile(r"(__main__|main|index|server|cli)\.(py|js|mjs|cjs|ts)")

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
    if not private_dir(os.path.dirname(folder)) or not private_dir(folder):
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
    return stop_tree(root, group, cfg["startedAt"])


def stop_tree(root, group, started):
    keep = protected()
    table = own_pids()
    if root in keep or root not in table or table[root][2] != started:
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
    if group == root and group not in keep_groups:
        try:
            os.killpg(group, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
    wait_gone(killed, left(AGENT_WAIT))
    return len(killed)


# --- 2. hands servers ---

def family(name):
    return next((f for f, pattern in FAMILIES if pattern.match(name)), "")


def program(args, depth=0):
    """(name, module) of the program a process is, by its argv: argv[0], or past runners (python3 -X utf8 x.py, uv
    run --with y x, npx -y x, env A=1 x, timeout 9s x) the first argument that is not an option, an option's value or
    a subcommand. `sh -c` looks only at the first word of its script (after exec); python -c and node -e are code, so
    ("", False); python -m X gives (X, True). ("", False) when there is none"""
    i = 0
    while i < len(args) and RUNNERS.match(os.path.basename(args[i])):
        kind = family(os.path.basename(args[i]))
        first = i = i + 1
        duration = kind == "timeout"
        while i < len(args):
            a = args[i]
            if kind == "shell" and re.fullmatch(r"-[A-Za-z]*c[A-Za-z]*", a):
                return shell_program(args[i + 1:], depth)
            if kind == "python" and re.fullmatch(r"-[^-].*", a):
                k = next((k for k, ch in enumerate(a[1:]) if ch in "cmXWQ"), -1)
                if k < 0:
                    i += 1
                    continue
                rest = a[k + 2:]
                value = rest or (args[i + 1] if i + 1 < len(args) else "")
                if a[k + 1] == "m":
                    return value, True
                if a[k + 1] == "c":
                    return "", False
                i += 1 if rest else 2
            elif kind == "node" and a in ("-e", "--eval", "-p", "--print"):
                return "", False
            elif a in VALUE_OPTS.get(kind, ()):
                i += 2
            elif (a.startswith("-") or (kind == "shell" and a.startswith("+"))
                  or (a in SUBCOMMANDS and i == first) or (a == "run" and args[i - 1] == "tool")
                  or ("=" in a and kind == "env")):
                i += 1
            elif duration:
                duration = False
                i += 1
            else:
                break
    return (args[i], False) if i < len(args) else ("", False)


def shell_program(rest, depth):
    """The program of a `sh -c SCRIPT`: the first word of SCRIPT, past exec, `exec -a NAME` and VAR=value, read the
    same way as an argv (so `sh -c 'exec python3 x.py'` is x.py). Never the script text itself"""
    script = next((a for a in rest if not a.startswith("-")), "")
    if depth > 2 or not script:
        return "", False
    try:
        words = shlex.split(script)
    except ValueError:
        return "", False
    while words and (re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", words[0]) or words[0] == "exec"):
        if words[0] == "exec":
            words = words[1:]
            while words and words[0].startswith("-"):
                words = words[2:] if words[0] == "-a" else words[1:]
        else:
            words = words[1:]
    if not words or any(c in words[0] for c in ";&|<>()$`"):
        return "", False
    return program(words, depth + 1)


def is_program(args, match):
    """True when the process is the match program: the program itself, a path ending in /match, match plus a script
    extension, (an npm package) match@version or scope/match, or (python -m) the module match or match.x"""
    prog, module = program(args)
    if not prog:
        return False
    if module:
        return prog == match or prog.startswith(match + ".")
    if prog == match or prog.endswith("/" + match):
        return True
    base = os.path.basename(prog)
    if "@" in base[1:]:
        base = base[:base.index("@", 1)]
    if base == match or SCRIPT_EXT.sub("", base) == match:
        return True
    # A package's entry script: .../match/main.py, .../match/dist/index.js
    parts = prog.split("/")
    return ENTRY.fullmatch(base) is not None and match in parts[-4:-1]


def hands_alive(entries):
    """{pid: start} of our processes that are a hands entry's match program (never ours or an ancestor)"""
    matches = [(name, m) for name, _, m in entries if m]
    hits = {}
    if not matches:
        return hits
    keep = protected()
    for pid, (_, _, start) in own_pids().items():
        if pid in keep:
            continue
        args = proc_args(pid)
        for name, m in matches:
            if is_program(args, m):
                hits[pid] = (start, name)
    return hits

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
    hits = hands_alive(entries)
    for pid, (start, name) in hits.items():
        if signal_if_same(pid, start, signal.SIGTERM):
            done.add(name)
    if not wait_gone(list(hits), left(MATCH_GRACE)):
        for pid, (start, _) in hits.items():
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

def write_stamp(folder, stopped, rotated, team, count, epoch):
    if not private_dir(os.path.dirname(folder)):
        return False
    try:
        os.makedirs(folder, mode=0o700, exist_ok=True)
    except OSError:
        return False
    if not private_dir(folder):
        return False
    path = os.path.join(folder, "panic.stamp")
    tmp = os.path.join(folder, f".panic.stamp.{os.getpid()}")
    stamp = {"version": 1, "at": int(time.time() * 1000), "stopped": stopped, "builtinRotated": rotated}
    if team:
        stamp.update(team=team, teamCount=count, teamEpoch=epoch)
    data = json.dumps(stamp).encode()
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


def translator():
    """tr() of tr.py beside this file; English when it is missing or fails, so the notification always goes out"""
    def english(text, *args):
        for i, arg in enumerate(args, 1):
            text = text.replace(f"%{i}", str(arg))
        return text

    try:
        sys.dont_write_bytecode = True  # no __pycache__ among the shell's files
        path = os.path.join(os.path.dirname(os.path.realpath(__file__)), "tr.py")
        spec = importlib.util.spec_from_file_location("c4_tr", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        module.tr("Agent stopped")  # reads the catalogue now, where a failure still has a way out
        return module.tr
    except Exception:  # whatever it is: the words matter less than saying that the agent stopped
        return english


def summary(tr, stopped, team, count):
    parts = []
    if "builtin-request" in stopped:
        parts.append(tr("the built-in request"))
    if "builtin-command" in stopped:
        parts.append(tr("the built-in command"))
    if "agent" in stopped:
        parts.append(tr("the agent"))
    hands = sum(1 for s in stopped if s.startswith("hands:"))
    if hands:
        parts.append(tr("1 computer-use tool") if hands == 1 else tr("%1 computer-use tools", hands))
    if "ydotool" in stopped:
        parts.append("ydotool")
    if team == "stopped":
        parts.append(tr("1 review worker") if count == 1 else tr("%1 review workers", count))
    lines = [tr("Stopped: %1.", ", ".join(parts))] if parts else []
    if team == "unconfirmed":
        lines.append(tr("Review stop unconfirmed."))
    return " ".join(lines) or tr("Nothing was running.")


def notify(stopped, team, count):
    tr = translator()
    try:
        title = tr("Stop unconfirmed") if team == "unconfirmed" else tr("Agent stopped")
        subprocess.run(["notify-send", "-a", "caelestia4", "-u", "critical", title, summary(tr, stopped, team, count)],
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=max(0.5, left(NOTIFY_TIMEOUT)))
    except (OSError, subprocess.TimeoutExpired):
        pass


# Each built-in turn takes a snapshot before its first request. Panic replaces the
# token even when no process exists yet (e.g. while bubblewrap is being probed).
def generation(folder):
    try:
        with open(os.path.join(folder, "builtin.epoch"), encoding="ascii") as f:
            return f.read(64).strip()
    except FileNotFoundError:
        return "initial"


def invalidate(folder):
    parent = os.path.dirname(folder)
    os.makedirs(parent, mode=0o700, exist_ok=True)
    # The shell's mkdir -p under umask 002 leaves this parent group-writable.
    # Repair only our own directory before both Single and Team check it.
    if not private_dir(parent):
        fd = os.open(parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            st = os.fstat(fd)
            if st.st_uid != os.getuid() or st.st_mode & stat.S_IWOTH:
                raise PermissionError("unsafe assistant runtime folder")
            os.fchmod(fd, stat.S_IMODE(st.st_mode) & ~stat.S_IWGRP)
        finally:
            os.close(fd)
    os.makedirs(folder, mode=0o700, exist_ok=True)
    if not private_dir(folder):
        raise PermissionError("unsafe assistant runtime folder")
    token = os.urandom(16).hex()
    tmp = os.path.join(folder, ".epoch-" + token)
    with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600), "w") as f:
        try:
            f.write(token)
            f.flush()
            os.replace(tmp, os.path.join(folder, "builtin.epoch"))
        except OSError:
            os.unlink(tmp)
            raise
    return token


def begin_review_stop(epoch):
    # Keep the manager off the critical path for stopping Single. Pass this
    # invocation's own token, even if another panic has already replaced it.
    helper = os.path.join(os.path.dirname(os.path.realpath(__file__)), "team-workers.py")
    try:
        return subprocess.Popen([sys.executable, "-I", helper, "panic", str(START + BUDGET - 0.3), epoch],
                                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    except OSError:
        return None


def review_result(proc):
    # Only a bounded count and a positive acknowledgement may reach the UI.
    if proc is not None:
        try:
            data, _ = proc.communicate(timeout=max(0.05, left(BUDGET)))
            result = json.loads(data)
            count = result["count"]
            if is_int(count) and 0 <= count <= 2:
                if proc.returncode == 0 and result["ok"] is True:
                    return ("stopped" if count or result.get("recovered") is True else ""), count
                return "unconfirmed", count
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.stdout.close()
            try:
                proc.wait(timeout=0.1)
            except subprocess.TimeoutExpired:
                pass
        except (OSError, ValueError, TypeError, KeyError):
            pass
    return "unconfirmed", 0


def builtin_kind(pid, started, folder, rotated):
    # timeout retains the launch intent in its own argv throughout the job.
    # No PID file survives exit. Only read arguments of actual timeout leaders.
    st = proc_stat(pid)
    if not st or st[1] != pid or st[2] != started or proc_uid(pid) != os.getuid():
        return None
    try:
        if not os.path.samefile(f"/proc/{pid}/exe", "/usr/bin/timeout"):
            return None
    except OSError:
        return None
    args = proc_args(pid)
    if len(args) < 12 or args[2:6] != ["365d", "python3", "-I", "-S"]:
        return None
    if args[7:9] != ["--builtin", folder]:
        return None
    if os.path.realpath(args[6]) != os.path.realpath(__file__):
        return None
    # Another panic may have rotated again while we scanned. A turn
    # started since then belongs to neither helper.
    if rotated:
        try:
            if args[10] == generation(folder):
                return None
        except (OSError, UnicodeError):
            pass  # still stop a verified launcher if the epoch became unreadable
    if (args[1], args[9]) in (("--kill-after=2", "request"), ("--kill-after=3", "command")):
        return args[9]
    return None


def stop_builtin(folder, rotated):
    stopped = []
    for pid, (_, group, started) in own_pids().items():
        if group != pid:
            continue
        kind = builtin_kind(pid, started, folder, rotated)
        if kind and stop_tree(pid, group, started):
            stopped.append("builtin-" + kind)
    return stopped


def main():
    if len(sys.argv) >= 6 and sys.argv[1] == "--builtin":
        folder, kind, token = sys.argv[2:5]
        # The parent is already visible to panic. If panic scanned before it
        # appeared, this check rejects the old intent before any payload runs.
        os.makedirs(runtime_dir(), mode=0o700, exist_ok=True)
        if folder != runtime_dir() or kind not in ("request", "command") or generation(folder) != token:
            return 125
        os.execvp(sys.argv[5], sys.argv[5:])
    if len(sys.argv) > 1:
        print("usage: python3 -I agent-panic.py", file=sys.stderr)
        return 2
    folder = runtime_dir()
    try:
        epoch = invalidate(folder)
        rotated = True
    except OSError:
        # A full or read-only runtime folder must never disable process cleanup.
        print("agent-panic: cannot revoke queued starts", file=sys.stderr)
        epoch = "-"
        rotated = False
    review = begin_review_stop(epoch)
    stopped = stop_builtin(folder, rotated)
    cfg = read_config(folder)
    # Only ACP work should trigger hands cleanup or stop ydotool. A positive
    # rootPid counts even if the shell stopped that agent a moment ago.
    running = cfg is not None and ((is_int(cfg.get("rootPid")) and cfg["rootPid"] > 1)
                                   or bool(hands_alive(hands_entries(cfg))))
    killed = stop_agent(cfg) if running else 0
    if killed:
        stopped.append("agent")
    if running:
        stopped += ["hands:" + n for n in stop_hands(hands_entries(cfg))]
    if running and cfg.get("stopYdotool") is True and stop_ydotool():
        stopped.append("ydotool")
    team, count = review_result(review)
    if not running and not stopped and not team:
        print(f"agent-panic: config={'yes' if cfg is not None else 'no'} nothing running "
              f"took={time.monotonic() - START:.1f}s")
        return 0 if rotated else 1
    write_stamp(folder, stopped, rotated, team, count, epoch)
    notify(stopped, team, count)
    print(f"agent-panic: config={'yes' if cfg is not None else 'no'} killed={killed} stopped={len(stopped)} "
          f"team={team or 'idle'} count={count} took={time.monotonic() - START:.1f}s")
    return 0 if rotated and team != "unconfirmed" else 1


if __name__ == "__main__":
    sys.exit(main())
