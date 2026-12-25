#!/usr/bin/env python3
"""Own Review units. Private pipes carry content, the registry contains only ownership and state."""
import contextlib
import fcntl
import json
import os
from pathlib import Path
import re
import runpy
import secrets
import select
import signal
import stat
import subprocess
import sys
import time

now = time.monotonic
UID = os.getuid()
BOOT = Path("/proc/sys/kernel/random/boot_id").read_text().strip()
SLICE = "caelestia4-review.slice"
SHELL = "caelestia4-shell.service"
BASE = f"/user.slice/user-{UID}.slice/user@{UID}.service/caelestia4.slice/{SLICE}"
CG = Path("/sys/fs/cgroup")
SCRIPT = str(Path(__file__).resolve())
TOKEN = r"[0-9a-f]{32}"
ATTEMPT = r"a[1-9][0-9]{0,8}"
ENDS = ("stopped", "interrupted", "finished")
FLAGS = os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC
ENV = {k: os.environ[k] for k in ("PATH", "XDG_RUNTIME_DIR", "HOME") if k in os.environ}
PIPE = subprocess.PIPE
NULL = subprocess.DEVNULL


def require(test):
    if not test:
        raise ValueError("unverified")


def token():
    return secrets.token_hex(16)


def unit(key):
    require(re.fullmatch(TOKEN, key))
    return f"caelestia4-review-{key}.service"


def checked(fd, directory=False, shared=False):
    info = os.fstat(fd)
    require(info.st_uid == UID)
    if directory:
        require(stat.S_ISDIR(info.st_mode))
    else:
        require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1)
    # The PR 2 parent and old epochs can predate the private Team directory.
    require(not (info.st_mode & 0o022) if shared else
            stat.S_IMODE(info.st_mode) == (0o700 if directory else 0o600))


@contextlib.contextmanager
def folder(name, create=False):
    runtime = ENV["XDG_RUNTIME_DIR"]
    require(os.path.isabs(runtime))
    with contextlib.ExitStack() as stack:
        fd = None
        for part in (runtime, "caelestia4-temp", name):
            if create and fd is not None:
                with contextlib.suppress(FileExistsError):
                    os.mkdir(part, 0o700, dir_fd=fd)
            fd = os.open(part, FLAGS | os.O_DIRECTORY, dir_fd=fd)
            stack.callback(os.close, fd)
            checked(fd, True, part in ("caelestia4-temp", "acp"))
        yield fd


def read(fd, name):
    with os.fdopen(os.open(name, FLAGS, dir_fd=fd), "rb") as stream:
        checked(stream.fileno(), shared=name == "builtin.epoch")
        data = stream.read(65537)
        require(len(data) <= 65536)
        return data.decode("ascii")


def epoch():
    try:
        with folder("acp") as fd:
            value = read(fd, "builtin.epoch")
            require(re.fullmatch(TOKEN, value))
            return value
    except FileNotFoundError:
        return "initial"


def empty(owner, stamp):
    return dict(version=1, boot=BOOT, revision=0, instance=owner, epoch=stamp,
                blocked=False, sweeping=False, high=0, runs=[], rows=[])


def intent(key, attempt, sender, shell):
    return dict(key=key, attempt=attempt, generation=1, sender=sender, unit=unit(key),
                shell=shell, phase="pending", end="", pid=0, ticks=0, group=0, cgroup="")


def number(value):
    return type(value) is int and 0 <= value < 2**53


def validate(s):
    require(s.keys() == empty("", "").keys() and type(s["version"]) is int and s["version"] == 1)
    require(s["boot"] == BOOT)
    # Panic cannot reconstruct a lost shell id. Only an empty registry can
    # be unclaimed, and only the verified shell parent can launch into it.
    require(re.fullmatch(TOKEN, s["instance"]) or
            (s["instance"] == "" and not s["runs"] and not s["rows"] and s["high"] == 0))
    require(re.fullmatch(TOKEN + "|initial", s["epoch"]))
    require(number(s["revision"]) and number(s["high"]) and s["high"] < 10**9)
    require(type(s["blocked"]) is bool and type(s["sweeping"]) is bool)
    seen = set()
    for name in ("runs", "rows"):
        require(type(s[name]) is list and len(s[name]) <= 2)
        for r in s[name]:
            require(re.fullmatch(ATTEMPT, r["attempt"]) and r["sender"] in ("fake-a", "fake-b", "mistral", "gemini", "ollama"))
            require(r["sender"] not in seen)
            seen.add(r["sender"])
            if name == "rows":
                require(r.keys() == {"attempt", "sender", "end"} and r["end"] in ENDS)
                continue
            require(r.keys() == intent("0"*32, "", "", 0).keys() and r["unit"] == unit(r["key"]))
            require(number(r["generation"]) and r["generation"] == 1)
            require(number(r["shell"]) and r["shell"] > 1)
            require(r["phase"] in ("pending", "submitting", "live", "revoked"))
            require(r["end"] in ENDS if r["phase"] == "revoked" else r["end"] == "")
            require(all(number(r[k]) for k in ("pid", "ticks", "group")))
            if r["pid"]:
                require(r["pid"] > 1 and r["ticks"] and r["group"] > 1
                        and r["cgroup"] == BASE + "/" + r["unit"] and r["phase"] in ("live", "revoked"))
            else:
                require(not r["ticks"] and not r["group"] and r["cgroup"] == "" and r["phase"] != "live")
    require(len({r["key"] for r in s["runs"]}) == len(s["runs"]))
    require(len({r["attempt"] for r in s["runs"] + s["rows"]}) == len(seen))


@contextlib.contextmanager
def lock(fd, name, until):
    with os.fdopen(os.open(name, FLAGS | os.O_RDWR | os.O_CREAT, 0o600, dir_fd=fd), "r+") as f:
        checked(f.fileno())
        while True:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                require(now() < until)
                time.sleep(.01)
        yield


def known(fd):
    try:
        require(read(fd, "known") == "")
        return True
    except FileNotFoundError:
        return False


def unique(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs))
    return result


def snapshot(fd):
    s = json.loads(read(fd, "state.json"), object_pairs_hook=unique)
    validate(s)
    return s


@contextlib.contextmanager
def transaction(fd, initial=None, until=None, recover=False):
    with lock(fd, "lock", min(until or now()+.4, now()+.4)):
        try:
            s = snapshot(fd)
        except FileNotFoundError:
            if recover and known(fd):
                # Publish a blocked replacement before touching the manager.
                # A crash here must force the next sweep to verify again.
                s = empty("", epoch())
                s["blocked"] = True
            else:
                require(initial is not None and not known(fd))
                s = initial
        else:
            require(known(fd))
        before = json.dumps(s)
        yield s
        if before == json.dumps(s):
            return
        s["revision"] += 1
        validate(s)
        tmp = "." + token()
        with os.fdopen(os.open(tmp, FLAGS | os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600, dir_fd=fd), "w") as f:
            try:
                json.dump(s, f)
                f.flush()
                with lock(fd, "known", now()):
                    os.replace(tmp, "state.json", src_dir_fd=fd, dst_dir_fd=fd)
            finally:
                with contextlib.suppress(FileNotFoundError):
                    os.unlink(tmp, dir_fd=fd)


def control(until, *args):
    require(now() < until)
    result = subprocess.run(["systemctl", "--user", "--no-pager", *args], env=ENV,
                            stdin=NULL, stderr=NULL, stdout=PIPE, text=True,
                            timeout=min(.65, max(.01, until-now())), check=True)
    require(len(result.stdout) <= 65536)
    return result.stdout.strip()


def shell_pid(until):
    props = dict(line.split("=", 1) for line in control(
        until, "show", SHELL, "-p", "MainPID", "-p", "ActiveState").splitlines())
    require(props["ActiveState"] == "active" and int(props["MainPID"]) > 1)
    return int(props["MainPID"])


def proc(pid):
    path = Path("/proc") / str(pid)
    fields = (path / "stat").read_bytes().rsplit(b") ", 1)[1].split()
    return (path.stat().st_uid, int(fields[19]), int(fields[2]),
            (path / "cgroup").read_text().strip().removeprefix("0::"), int(fields[1]))


def ancestors():
    pid = os.getpid()
    result = set()
    while pid > 1 and pid not in result:
        result.add(pid)
        pid = proc(pid)[4]
    return result


def signal_owned(r, sig, until):
    # The unit path is derived from a random run ID. Even a setsid child
    # stays in this cgroup. Never follow a reused leader into another group.
    if not r["pid"]:
        return
    protected = ancestors()
    for entry in Path("/proc").iterdir():
        if now() >= until:
            return
        if not entry.name.isdecimal():
            continue
        pid = int(entry.name)
        if pid <= 1 or pid in protected:
            continue
        try:
            identity = proc(pid)
            if identity[0] != UID or identity[3] != r["cgroup"] or identity[1] < r["ticks"]:
                continue
            if pid == r["pid"] and identity[1:3] != (r["ticks"], r["group"]):
                continue
            pin = os.pidfd_open(pid)
            try:
                # Not the parent: this same round may just have ended it, and
                # the child has another one since. Skipped for that, it would
                # stay. Nor the process group, which a child may change.
                again = proc(pid)
                if (again[0], again[1], again[3]) == (identity[0], identity[1], identity[3]):
                    signal.pidfd_send_signal(pin, sig)
            finally:
                os.close(pin)
        except (OSError, ValueError, IndexError):
            continue


def guard(s, key, owner, stamp, shell, phase):
    require(s["instance"] == owner and not s["blocked"] and s["epoch"] == stamp == epoch())
    r = next(r for r in s["runs"] if r["key"] == key)
    require(r["phase"] == phase and r["shell"] == shell and r["generation"] == 1)
    return r


def payload(fd, key, owner, stamp):
    shell = shell_pid(now()+1)
    pid = os.getpid()
    uid, ticks, group, path, _ = proc(pid)
    require(uid == UID and path == BASE + "/" + unit(key))
    with transaction(fd) as s:
        r = guard(s, key, owner, stamp, shell, "submitting")
        r.update(pid=pid, group=group, ticks=ticks, cgroup=path, phase="live")
    # Fixed, in-process double. Only echo this run's challenge. Never parse
    # commands, read chat data or expose an executable supplied by a caller.
    require(sys.stdin.buffer.readline(64) == (key+"\n").encode())
    shell = shell_pid(now()+1)
    with transaction(fd) as s:
        guard(s, key, owner, stamp, shell, "live")
    return key


def simulate(key):
    print(key, flush=True)
    sys.stdin.buffer.read(1)


def spawn(r, owner, stamp):
    args = ["systemd-run", "--user", "--pipe", "--quiet", "--collect", "--slice="+SLICE,
            "--unit="+r["unit"], "--expand-environment=no"]
    for prop in ("Type=exec", "Restart=no", "KillMode=control-group", "TimeoutStopSec=1s",
                 "RuntimeMaxSec=75s", "BindsTo="+SHELL, "After="+SHELL):
        args.append("--property="+prop)
    args.extend(["--", "/usr/bin/env", "-i", "PATH="+ENV["PATH"], "XDG_RUNTIME_DIR="+ENV["XDG_RUNTIME_DIR"],
                 sys.executable, "-I", SCRIPT, "payload", r["key"], owner, stamp])
    return subprocess.Popen(args, env=ENV, stdin=PIPE, stdout=PIPE, stderr=NULL, close_fds=True)


def emit(**data):
    print(json.dumps(data), flush=True)


# The supervisor forwards a single approved envelope after readiness. It never
# stores it, interprets a model reply as a control frame or replays a request.
MAX_FRAME = 6*262144 + 16384


def http_payload(fd, key, owner, stamp):
    print(key, flush=True)
    raw = sys.stdin.buffer.readline(MAX_FRAME)
    require(raw.endswith(b"\n"))
    request = json.loads(raw, object_pairs_hook=unique)
    shell = shell_pid(now()+1)
    with transaction(fd) as s:
        sender = guard(s, key, owner, stamp, shell, "live")["sender"]
        require(sender in ("mistral", "gemini", "ollama"))
    local = sender == "ollama"
    require(set(request) == ({"text"} if local else {"key", "text"}))
    adapter = "team-ollama.py" if local else "team-http.py"
    review = runpy.run_path(str(Path(SCRIPT).with_name(adapter)))["review"]

    def authorize():
        emit(confirm=True)
        if sys.stdin.buffer.readline(16) != b"send\n":
            return False
        with transaction(fd) as state:
            guard(state, key, owner, stamp, shell, "live")
        return True

    result = review(request, lambda text: emit(chunk=text), authorize=authorize,
                    received=lambda: emit(received=True), **({} if local else {"sender": sender}))
    emit(outcome=result)
    # Keep ownership until the controller acknowledges the final frame by
    # retiring this attempt. EOF also releases us on supervisor loss.
    sys.stdin.buffer.readline(1)


def relay(stream, data, until, shell, stamp):
    # A stalled reader must not suspend the supervisor's watchdog. QML may
    # pause indefinitely, including while an event is only partly written.
    fd = stream.fileno()
    view = memoryview(data)
    os.set_blocking(fd, False)
    try:
        while view:
            require(now() < until and os.getppid() == shell and epoch() == stamp)
            if select.select([], [fd], [], .08)[1]:
                with contextlib.suppress(BlockingIOError):
                    view = view[os.write(fd, view):]
    finally:
        os.set_blocking(fd, True)


def forward(child, stamp, shell):
    data = bytearray()
    until = now()+6
    while not data.endswith(b"\n"):
        require(now() < until and os.getppid() == shell and epoch() == stamp and child.poll() is None)
        if select.select([0], [], [], .08)[0]:
            part = os.read(0, 65536)
            require(part and len(data)+len(part) < MAX_FRAME)
            data.extend(part)
    require(data.count(b"\n") == 1)
    relay(child.stdin, data, until, shell, stamp)


def launch(fd, owner, stamp, a, b=None, mode="launch"):
    require(re.fullmatch(ATTEMPT, a))
    if b is not None:
        require(re.fullmatch(ATTEMPT, b) and int(b[1:]) == int(a[1:])+1)
    shell = shell_pid(now()+1)
    require(shell == os.getppid())
    # Reserve both rows in one transaction. The two independent supervisors
    # can only claim their own pending row and each gets its own stdin.
    with transaction(fd, empty(owner, stamp)) as s:
        if mode == "side":
            row = next(r for r in s["runs"] if r["attempt"] == a)
            guard(s, row["key"], owner, stamp, shell, "pending")
            require(row["sender"] in ("mistral", "gemini"))
            pair = [row]
        else:
            require(s["instance"] in ("", owner) and not s["blocked"] and not s["runs"]
                    and s["high"] < int(a[1:]) and stamp == epoch())
            require(stamp != "initial" or s["epoch"] == stamp)
            senders = ("fake-a", "fake-b") if mode == "launch" else ("mistral", "gemini")
            pair = [intent(token(), a, "ollama" if mode == "ollama" else senders[0], shell)]
            if b is not None:
                pair.append(intent(token(), b, senders[1], shell))
            s.update(instance=owner, high=int((b or a)[1:]), runs=pair, rows=[], epoch=stamp)
    if mode == "reserve":
        return dict(ok=True)
    children = {}
    admitted = False
    try:
        until = now()+5
        # A sweep may revoke while a submission is underway. Its final manager
        # scan waits for the submitter to exit this fence, never for QML.
        with lock(fd, "submit", until):
            try:
                for r in pair:
                    key = r["key"]
                    with transaction(fd) as s:
                        guard(s, key, owner, stamp, shell, "pending")["phase"] = "submitting"
                    child = children[key] = spawn(r, owner, stamp)
                    child.stdin.write((key+"\n").encode())
                    child.stdin.flush()
                for key, child in children.items():
                    while not select.select([child.stdout], [], [], .08)[0]:
                        require(now() < until and stamp == epoch())
                        with transaction(fd) as s:
                            require(any(r["key"] == key and not r["end"] for r in s["runs"]))
                    require(os.read(child.stdout.fileno(), 64) == (key+"\n").encode())
                with transaction(fd) as s:
                    for key in children:
                        guard(s, key, owner, stamp, shell, "live")
                admitted = True
            finally:
                if not admitted:
                    for child in children.values():
                        if child.poll() is None:
                            child.kill()
                        child.wait(timeout=.4)
        emit(ready=True)
        if b is None:
            forward(children[pair[0]["key"]], stamp, shell)
        until = now()+(65 if b is None else 72)
        awaiting_grant = True
        while children:
            if b is None and not child.stdout.closed:
                readable = select.select([child.stdout, 0] if awaiting_grant else [child.stdout], [], [], .08)[0]
                if 0 in readable:
                    grant = os.read(0, 16)
                    require(grant == b"send\n")
                    relay(child.stdin, grant, until, shell, stamp)
                    awaiting_grant = False
                if child.stdout in readable:
                    block = os.read(child.stdout.fileno(), 65536)
                    if block:
                        relay(sys.stdout, block, until, shell, stamp)
                    else:
                        child.stdout.close()
            else:
                time.sleep(.08)
            require(now() < until and os.getppid() == shell)
            with transaction(fd) as s:
                active = {r["key"]: r for r in s["runs"]}
            for key, child in list(children.items()):
                if key not in active or active[key]["end"]:
                    child.stdin.close()
                    child.stdout.close()
                    # A resistant participant must not stall the other pipe or
                    # turn an ordinary one-worker cancellation into a pair stop.
                    if child.poll() is not None:
                        del children[key]
                    elif key not in active or s["blocked"]:
                        child.kill()
                        child.wait(timeout=.5)
                        del children[key]
                else:
                    require(child.poll() is None and stamp == epoch())
        return dict(ok=True)
    finally:
        for child in children.values():
            child.stdin.close()
            child.stdout.close()
        if children or not admitted:
            try:
                # Give the independent sweep first claim on the result stamp.
                # If it never arrives, still clean up this pair by exact keys.
                emergency = True
                with contextlib.suppress(OSError, ValueError):
                    emergency = stamp != epoch()
                if emergency:
                    time.sleep(.25)
                sweep(fd, now()+5, "failed", owner,
                      end="stopped" if emergency else "interrupted", keys=[r["key"] for r in pair])
            finally:
                for child in children.values():
                    if child.poll() is None:
                        child.kill()
                    child.wait(timeout=.5)


def populated(path):
    try:
        lines = (CG / path.lstrip("/") / "cgroup.events").read_text().splitlines()
        return "populated 0" not in lines
    except FileNotFoundError:
        require((CG / "cgroup.controllers").is_file())
        return False


def outstanding(until, names, whole):
    jobs = control(until, "list-jobs", "--no-legend", "--plain", "--full")
    for line in jobs.splitlines():
        fields = line.split()
        require(len(fields) >= 4 and fields[0].isdecimal())
        if fields[1] in names and fields[2] == "start":
            control(until, "cancel", fields[0])
        if fields[1] in names or whole and re.fullmatch("caelestia4-review-"+TOKEN+r"\.service", fields[1]):
            return True
    units = control(until, "list-units", "--all", "--no-legend", "--plain", "--full",
                    *(["caelestia4-review-*.service", SLICE] if whole else names))
    for line in units.splitlines():
        fields = line.split()
        require(len(fields) >= 4)
        if fields[2] not in ("inactive", "failed"):
            return True
    return any(populated(BASE if name == SLICE else BASE+"/"+name) for name in names)


def cleanup(runs, whole, until, graceful):
    names = [r["unit"] for r in runs]
    if whole:
        names.append(SLICE)
    if not names:
        return True
    # Revocation closes the supervisor's write end first. Cooperating doubles
    # normally exit immediately. Never wait on worker output here.
    if graceful:
        end = min(now()+10, until-3)
        while now() < end:
            try:
                if not outstanding(end, names, whole):
                    return True
            except Exception:
                break
            time.sleep(.1)
    for sig in (signal.SIGTERM, signal.SIGKILL):
        with contextlib.suppress(Exception):
            control(until, "stop", "--no-block", *names)
        for r in runs:
            signal_owned(r, sig, until)
        time.sleep(.08)
        try:
            if not outstanding(until, names, whole):
                return True
        except Exception:
            pass
    answered = now()
    while now() < until-.3:  # the caller still has to write down how it ended
        try:
            if not outstanding(until, names, whole):
                return True
            answered = now()
        except Exception:
            # A busy PC answers late now and then, and one late answer must not
            # leave a clean stop unconfirmed. Only silence for 3 s ends this.
            if now()-answered > 3:
                return False
        # A collected unit may already be unloaded. Only the independent
        # job, unit and cgroup checks above can confirm the remaining stop.
        with contextlib.suppress(Exception):
            control(until, "stop", "--no-block", *names)
        time.sleep(.08)
    return False


def sweep(fd, until, mode, owner="", attempt="all", end="interrupted", keys=None, stamp=None):
    whole = mode in ("panic", "startup")
    require(end in ENDS and (attempt == "all" or re.fullmatch(ATTEMPT, attempt)))
    # Only whole-slice operations need serialization across manager calls.
    # Per-run stops name immutable random units and never reopen admission.
    with lock(fd, "sweep", until) if whole else contextlib.nullcontext():
        with transaction(fd, until=until, recover=whole) as s:
            if not whole and s["instance"] != owner:
                return dict(ok=True, count=0)
            if mode == "panic" and stamp != "-" and stamp != epoch():
                # An older panic may arrive after a second rotation.
                if s["epoch"] == epoch():
                    return dict(ok=not s["blocked"], count=0)
            if mode == "startup" and owner != s["instance"]:
                s.update(instance=owner, high=0)
            if mode == "panic":
                end = "stopped"
            runs = [r for r in s["runs"] if (attempt == "all" or r["attempt"] == attempt)
                    and (keys is None or r["key"] in keys)]
            if not runs and not whole:
                if attempt != "all" and int(attempt[1:]) > s["high"]:
                    s["high"] = int(attempt[1:])
                return dict(ok=True, count=0)
            retry = s["blocked"]
            if whole:
                s.update(blocked=True, sweeping=True)
            submitting = any(r["phase"] == "submitting" for r in runs)
            submitted = [r for r in runs if r["phase"] != "pending"]
            for r in runs:
                if not r["end"]:
                    r.update(phase="revoked", end=end)
            verify = bool(submitted or whole and (runs or retry))
        revoked_at = s["revision"]
        # Lost records cannot tell us whether a submitter was in flight.
        if submitting or (whole and retry):
            with lock(fd, "submit", min(until-.5, now()+5.1)):
                pass
        # A network worker may be blocked in DNS, TLS or a response read.
        # Closing its stdin alone cannot interrupt any of those calls.
        graceful = mode == "stop" and attempt != "all" and all(r["sender"].startswith("fake-") for r in submitted)
        ok = not verify or cleanup(submitted, whole, until, graceful)
        with transaction(fd, until=until) as s:
            current = [r for r in s["runs"] if r["key"] in {item["key"] for item in runs}]
            if whole:
                # An exact-unit stop may have retired a subset while we waited.
                # No other instance or new key may inherit this verification.
                require(s["revision"] >= revoked_at and s["sweeping"] and len(current) == len(s["runs"]))
                fresh = s["epoch"] if stamp == "-" else epoch()
                ok = ok and stamp != "-" and (fresh != "initial" or s["epoch"] == fresh)
                s.update(sweeping=False, blocked=not ok, epoch=fresh if ok else s["epoch"])
            elif not ok and current:
                s["blocked"] = True
            if ok:
                for r in current:
                    s["rows"].append({k: r[k] for k in ("attempt", "sender", "end")})
                    s["runs"].remove(r)
            rows = [{k: r[k] for k in ("attempt", "sender", "end")} for r in s["rows"]+s["runs"]]
            return dict(ok=ok, count=len(runs), rows=rows, recovered=retry and whole)


def main(mode, *args):
    os.umask(0o077)
    if mode in ("startup", "panic", "stop"):
        # Probe without creating a directory or lock on an unused runtime.
        # A known registry with missing state must reach the recovery path.
        try:
            with folder("team") as fd:
                if not known(fd):
                    os.stat("state.json", dir_fd=fd, follow_symlinks=False)
        except FileNotFoundError:
            return dict(ok=True, count=0, rows=[])
    if mode == "payload":
        with folder("team") as fd:
            key = payload(fd, *args)
            with transaction(fd) as s:
                sender = next(r["sender"] for r in s["runs"] if r["key"] == key)
            if sender in ("mistral", "gemini", "ollama"):
                http_payload(fd, *args)
                return None
        simulate(key)
        return None
    with folder("team", mode in ("launch", "http", "ollama", "reserve")) as fd:
        if mode == "panic":
            until = min(now()+6, float(args[0]))
            try:
                return sweep(fd, until, mode, stamp=args[1])
            except Exception:
                # Panic can time out behind startup even if startup later
                # verifies cleanup. Its stamp stays conservative. The shell
                # checks the registry for the current admission decision.
                # A wedged writer must not strand an already registered tree.
                # Atomic replacement permits a validated read without the lock.
                # Only address old exact keys here, never the shared slice or a
                # fresh round. Without durable revocation we cannot claim success.
                stale = snapshot(fd)
                if now() < until and args[1] == epoch() and stale["epoch"] != args[1]:
                    cleanup(stale["runs"], False, until, False)
                return dict(ok=False, count=len(stale["runs"]))
        require(re.fullmatch(TOKEN, args[0]))
        if mode == "startup":
            return sweep(fd, now()+6, mode, args[0])
        if mode == "stop":
            return sweep(fd, now()+14, mode, *args)
        require((mode in ("launch", "reserve") and len(args) == 4) or (mode in ("http", "ollama", "side") and len(args) == 3))
        return launch(fd, *args, mode=mode)


if __name__ == "__main__":
    try:
        result = main(*sys.argv[1:])
    except Exception:
        result = dict(ok=False, count=0)
    if result is not None:
        emit(**result)
        sys.exit(0 if result["ok"] else 1)
