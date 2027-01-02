#!/usr/bin/env python3
"""caelestia4: starts the tests in tools/tests/ side by side, for tools/ci-lint.sh and tools/ci-qml.sh (run those).

  python3 -I tools/ci/run-tests.py lint|qml [--jobs N] [--check TITLE COMMAND]... [--qml-dir DIR]

The tests mostly wait (for a process to answer, to end, to be cut off), so one after another they took 5 and 10
minutes of CI, nearly all of it idle. Nothing about a test changes here: each is started as it always was (the same
command, environment and time limit), once, and passes or fails by the same rule.

lint: every tools/tests/<name>/ with an executable run.sh or a run.py, in this script's own environment, 10 minutes
each (one that hangs fails by name instead of using up the whole CI job); it passes on exit 0. A folder with a QML,
QMLRUN or MANUAL file is only listed.
qml: every folder with a QML file (its shell.qml), a QMLRUN file (its run.sh) or our native module's tests, each in an
empty environment with a home of its own (tools/ci-qml.sh says more); --qml-dir is where the built modules are.
--check: another check to run beside them, shown under its own title: in lint mode before the tests, and any exit but
0 fails; in qml mode after them, and an exit above 1 means it couldn't run.

--jobs N, or C4_TEST_JOBS=N: how many at once, at most; 1 is one after another. By default twice the cores this may
use, 16 at most. The few tests that compute instead of waiting are counted by the cores they keep busy (COST), and no
more of those start than there are cores: the tests have waits and time limits of their own, which a crowded machine
would break.

What is printed comes in the order of the names, whichever ended first, and a test's lines are never mixed with
another's. No test can go missing quietly: a folder with nothing to run needs a HELPER file saying what it is for, a
run.sh that lost its x bit fails, and the number of tests started has to be the number found.

Nothing outlives a run: what a test leaves behind is ended with it, and Ctrl+C (or TERM) ends every test, first
kindly, so that each removes its own temporary folder.
Exit: 0 passed, 1 something failed, 2 a check couldn't run (qml) or wrong usage.
"""
import argparse
import ctypes
import os
import re
import selectors
import shlex
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time

TESTS = "tools/tests"
LIMIT = 600
# How long to wait for the rest of the output once the test itself has ended (a process it left holds the pipe). After
# that the test fails
GRACE = 10
NATIVE = ("native-hypr", "native-colour")
# (seconds, cores kept busy), both rough, from GitHub's 4 cores. The seconds only start the longest first, so that none
# of them is left running alone at the end; a run's last lines name the slowest. The cores keep the tests that compute
# from crowding each other. A test that isn't here counts as (0, 0.5), so a new one needs an entry only when it is long.
# ai-safety counts double: it has 20 s for work that takes about half of that on a core of its own, and GitHub's "cores"
# are two to a real one
COST = {
    "lint": {"team-room": (35, 1), "team-workers": (32, 0.3), "passwordless-sudo": (23, 0.1), "settings-cli": (21, 1),
             "system-update": (20, 0.5), "ai-safety": (36, 2), "update-at-shutdown": (19, 0.1), "ci-runner": (28, 0.1),
             "machine-map": (11, 1), "update-before-power-off": (11, 0.1), "agent-panic": (8, 0.2),
             "gpu-turn": (25, 0.4), "gpu-turn-watch": (20, 1), "gpu-turn-together": (30, 0.5), "fans-full": (9, 0.3),
             "acp-relay": (8, 0.1), "preset-import": (7, 1), "image-search": (7, 0.1), "agent-setup": (6, 0.7),
             "agent-skill": (4, 1), "ai-limits": (12, 0.3), "crash-report": (4, 0.4), "end4pc-static": (4, 1), "i18n-missing": (3, 1),
             "shellcheck (this fork's scripts)": (6, 2)},
    "qml": {"acp-loop": (40, 0.3), "bt-agent": (38, 0.2), "dictation-loop": (28, 0.1),
            "passwordless-sudo-ui": (25, 0.4), "end4-popouts": (35, 0.1), "bt-receive-ui": (30, 0.3),
            "bt-send": (28, 0.3), "compile-check": (30, 0.2), "crash-watch": (27, 0.1), "review-send": (19, 0.6),
            "end4pc-load": (17, 0.3), "review-list": (15, 0.3), "shell-language": (15, 0.1), "bt-receive": (14, 0.5),
            "team-http-loop": (18, 0.4), "bt-prompt": (10, 0.2), "font-fallback": (9, 0.7), "recorder-sign": (8, 0.1),
            "own-programs-ui": (15, 0.1),
            "bt-service": (8, 0.1), "clock-depth": (20, 1), "gpu-turn-ui": (20, 0.3), "tray-menu-twins": (62, 0.1),
            "preset-layout-setting": (90, 0.2)},
}
PR_SET_PDEATHSIG, PR_SET_CHILD_SUBREAPER = 1, 36
prctl = ctypes.CDLL(None, use_errno=True).prctl


class Job:
    def __init__(self, name, title, kind, cmd, env):
        self.expected, self.cores = 0, 0.5
        self.name, self.title, self.kind, self.cmd, self.env = name, title, kind, cmd, env
        self.proc = self.status = self.quiet_since = None
        self.started = self.seconds = 0.0
        self.chunks = []
        self.open = self.done = self.cut = False


def own_environment():
    """The environment this script was started with: Python itself may add LC_CTYPE to os.environ (PEP 538), and the
    tests shouldn't see that."""
    with open("/proc/self/environ", "rb") as f:
        return dict(v.split(b"=", 1) for v in f.read().split(b"\0") if b"=" in v)


def folders():
    return sorted(e.name for e in os.scandir(TESTS) if e.is_dir() and not e.name.startswith("."))


def has(name, file):
    return os.path.exists(f"{TESTS}/{name}/{file}")


def runnable(name):
    return os.path.isfile(f"{TESTS}/{name}/run.sh") and os.access(f"{TESTS}/{name}/run.sh", os.X_OK)


def lint_jobs(env, limit):
    """The tests to run, and for the folders with none the line that says why, by name."""
    jobs, listed = [], {}
    for name in folders():
        path = f"{TESTS}/{name}"
        cmd = None
        if has(name, "QML") or has(name, "QMLRUN"):
            listed[name] = (True, f"qml: {name} (tools/ci-qml.sh)")
        elif has(name, "MANUAL"):
            listed[name] = (True, f"manual: {name}")
        elif runnable(name):
            cmd = [f"{path}/run.sh"]
        elif has(name, "run.sh"):
            listed[name] = (False, f"FAIL: {path}/run.sh is not executable, so nothing would run it")
        elif has(name, "run.py"):
            cmd = ["python3", "-I", f"{path}/run.py"]
        elif has(name, "HELPER"):
            listed[name] = (True, f"helper: {name}")
        elif set(os.listdir(path)) <= {"__pycache__"}:
            listed[name] = (True, f"empty: {name}")  # what git leaves of a folder another branch has
        else:
            listed[name] = (False, f"FAIL: {path} has no run.sh, run.py, QML, QMLRUN, MANUAL or HELPER file")
        if cmd:
            jobs.append(Job(name, "tests (tools/tests)", "lint", ["timeout", "-k", "10", str(limit), *cmd], env))
    return jobs, listed


def qml_jobs(env, limit, qml_dir, tmp):
    def job(name, title, kind, cmd, **more):
        base = f"{tmp}/{name}" + ("-qml" if kind == "qml" else "")
        home, run = f"{base}/home", f"{base}/run"
        for d in (".config", ".local/state", ".cache", ".local/share"):
            os.makedirs(f"{home}/{d}")
        os.mkdir(run, 0o700)
        # QS_DISABLE_CRASH_HANDLER: its reporter would be a window; a crash shows up as the exit status instead
        return Job(name, title, kind, cmd, {
            "PATH": env.get(b"PATH", os.defpath), "LANG": "C.UTF-8", "HOME": home, "XDG_CONFIG_HOME": f"{home}/.config",
            "XDG_STATE_HOME": f"{home}/.local/state", "XDG_CACHE_HOME": f"{home}/.cache",
            "XDG_DATA_HOME": f"{home}/.local/share", "XDG_RUNTIME_DIR": run, "QT_QPA_PLATFORM": "offscreen",
            "QML_IMPORT_PATH": qml_dir, "QS_DISABLE_CRASH_HANDLER": "1", **more})

    names = folders()
    jobs = [job(n, "QML tests (tools/tests/*/QML)", "qml",
                ["dbus-run-session", "--", "timeout", "25", "qs", "-p", f"{os.getcwd()}/{TESTS}/{n}/", "--no-color"])
            for n in names if has(n, "QML")]
    jobs += [job(n, "QML runs (tools/tests/*/QMLRUN)", "qmlrun", ["timeout", str(limit), f"{TESTS}/{n}/run.sh"])
             for n in names if has(n, "QMLRUN")]
    # NATIVE_PREFIX: against the module that is already built, no second build
    jobs += [job(n, f"{n} ({TESTS}/{n}/run.sh)", "native", ["timeout", str(limit), f"{TESTS}/{n}/run.sh"],
                 NATIVE_PREFIX=qml_dir.removesuffix("/lib/qt6/qml"))
             for n in NATIVE if has(n, "run.sh") and not has(n, "QML") and not has(n, "QMLRUN")]
    return jobs


def result(job, limit):
    """What to print for a job that has ended, and whether it passed (False: failed, None: it couldn't run)."""
    out = b"".join(job.chunks).replace(b"\0", b"").rstrip(b"\n")
    lines = out.split(b"\n") if out else []
    path, code = f"{TESTS}/{job.name}", job.status
    # A failure whatever the test said of itself: it isn't over while something of it still writes. Waiting for that to
    # end, as a shell's $(...) does, could take for ever, and the run's time limit wouldn't say which test it was
    note = [f"FAIL: {job.name if job.kind in ('check', 'compile') else path} left a process holding its output, "
            f"{GRACE} s after its end".encode()] if job.cut else []
    if job.kind == "check":
        return lines + note, code == 0 and not note
    if job.kind == "compile":
        return lines + note, False if code == 1 or note else True if code == 0 else None
    if job.kind == "lint":
        if code == 0:
            return lines[-1:] + note, not note
        over = f" (still running after its {limit} s)" if code in (124, 137) else ""
        shown = [x for x in lines if not x.startswith((b"ok: ", b"  ok"))]
        return shown + note + [f"FAIL: {path}{over}".encode()], False
    if job.kind == "qml":
        if b"SMOKE OK" in out:
            return note or [f"qml: {job.name} OK".encode()], not note
        why = re.compile(rb"ERROR|WARN|caused by|is not installed|not a type|SMOKE")
        return [f"FAIL: {path} (qs exit {code}, no SMOKE OK line)".encode(), *[x for x in lines if why.search(x)][-15:],
                *note], False
    passed = code == 0 if job.kind == "native" else b"SMOKE OK" in lines
    if passed:
        return note or [f"qml: {job.name} OK".encode()], not note
    what = f"run.sh exit {code}" + ("" if job.kind == "native" else ", no SMOKE OK line")
    return [f"FAIL: {path} ({what})".encode(), *[x for x in lines if not x.startswith(b"ok: ")][-30:], *note], False


def processes():
    """(pid, name, parent, session) of every process that hasn't ended."""
    found = []
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open(f"/proc/{pid}/stat", "rb") as f:
                head, _, rest = f.read().rpartition(b")")
                state, parent, _, session = rest.split()[:4]
        except OSError:
            continue
        if state != b"Z":
            found.append((int(pid), head.partition(b"(")[2], int(parent), int(session)))
    return found


def descendants():
    """(pid, name) of every process under this one."""
    children = {}
    for pid, name, parent, _ in processes():
        children.setdefault(parent, []).append((pid, name))
    found = children.get(os.getpid(), [])
    for pid, _ in found:  # grows as it goes
        found += children.get(pid, [])
    return found


def send(pids, sig):
    for pid in pids:
        try:
            os.kill(pid, sig)
        except OSError:
            pass  # it has ended, or it is another user's


class Runner:
    def __init__(self):
        self.selector = selectors.DefaultSelector()
        self.running = {}
        self.stopped_by = None
        self.started = 0
        # What a test orphans comes to this process and not to init: its end is seen (init does the same; the one in
        # CI's container doesn't), and it can be found when the run is over
        prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0)
        # Signals wake the select() in turn() through this socket: a child's end, and a wish to stop
        self.wake, wake_end = socket.socketpair()
        self.wake_end = wake_end
        for s in (self.wake, wake_end):
            s.setblocking(False)
        signal.set_wakeup_fd(wake_end.fileno(), warn_on_full_buffer=False)
        self.selector.register(self.wake, selectors.EVENT_READ)
        signal.signal(signal.SIGCHLD, lambda *_: None)
        for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            if signal.getsignal(sig) != signal.SIG_IGN:
                signal.signal(sig, self.stop)

    def stop(self, sig, _frame):
        self.stopped_by = self.stopped_by or sig

    def start(self, job):
        def in_child():
            prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)  # if this process is killed outright, the test ends too

        self.started += 1
        job.started = time.monotonic()
        # A session each, so that what a test leaves behind can be told from the others'. No standard input: several
        # tests can't share a terminal's
        try:
            job.proc = subprocess.Popen(job.cmd, env=job.env, bufsize=0, stdin=subprocess.DEVNULL,
                                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True,
                                        preexec_fn=in_child)
        except OSError as e:
            job.chunks, job.status, job.done = [f"{job.cmd[0]}: {e.strerror}\n".encode()], 127, True
            return
        job.open = True
        os.set_blocking(job.proc.stdout.fileno(), False)
        self.selector.register(job.proc.stdout, selectors.EVENT_READ, job)
        self.running[job.proc.pid] = job

    def close(self, job):
        self.selector.unregister(job.proc.stdout)
        job.proc.stdout.close()
        job.open = False

    def turn(self, wait):
        """Waits for something to happen, at most `wait` seconds, and takes note of it."""
        for key, _ in self.selector.select(wait):
            try:
                if key.data is None:
                    self.wake.recv(4096)
                    continue
                data = os.read(key.fd, 1 << 16)
            except BlockingIOError:
                continue
            if data:
                key.data.chunks.append(data)
            else:
                self.close(key.data)
        # Every child, not only the tests: the orphans that came here have to be reaped, or a test that waits for one
        # to be gone would wait for ever
        while True:
            try:
                pid, status = os.waitpid(-1, os.WNOHANG)
            except ChildProcessError:
                break
            if pid == 0:
                break
            if job := self.running.get(pid):
                job.status = job.proc.returncode = os.waitstatus_to_exitcode(status)
                if job.status < 0:
                    job.status = 128 - job.status  # as the shell counts it
                job.quiet_since = time.monotonic()
        for pid, job in list(self.running.items()):
            if job.status is None:
                continue
            if job.open:  # a process it left still holds the output
                if time.monotonic() - job.quiet_since < GRACE:
                    continue
                job.cut = True
                self.close(job)
            send([p for p, _, _, session in processes() if session == pid], signal.SIGTERM)
            job.seconds, job.done = time.monotonic() - job.started, True
            del self.running[pid]

    def end_all(self, *steps):
        """Ends every process under this one: each signal in turn, with the seconds to give it. Before the KILL only the
        processes there at the start get one, once: what a test starts from then on is its own cleaning up (the rm in
        its EXIT trap). For the same reason `timeout` is left out: it would pass the signal on, a second time. A
        dbus-daemon gets TERM in place of INT, which it doesn't handle: its socket in /tmp would stay behind."""
        there = {pid for pid, name in descendants() if name != b"timeout"}
        for sig, seconds in steps:
            now = [(pid, name) for pid, name in descendants() if pid in there or sig == signal.SIGKILL]
            buses = [pid for pid, name in now if name == b"dbus-daemon"] if sig == signal.SIGINT else []
            send(buses, signal.SIGTERM)
            send([pid for pid, _ in now if pid not in buses], sig)
            until = time.monotonic() + seconds
            while descendants() and time.monotonic() < until:
                self.turn(0.05)

    def run(self, jobs, at_once, cores, show):
        # sorted() keeps the order of equals
        waiting = sorted(jobs, key=lambda j: -j.expected) if at_once > 1 else list(jobs)
        shown = 0
        while shown < len(jobs):
            for job in list(waiting):
                if len(self.running) >= at_once or self.stopped_by is not None:
                    break
                # The first that fits, so the ones that only wait fill up what the busy ones leave
                if not self.running or sum(j.cores for j in self.running.values()) + job.cores <= cores:
                    waiting.remove(job)
                    self.start(job)
            if self.running:
                self.turn(1)
            if self.stopped_by is not None:
                return
            while shown < len(jobs) and jobs[shown].done:
                show(jobs[shown])
                shown += 1


def say(*lines):
    for line in lines:
        sys.stdout.buffer.write((line if isinstance(line, bytes) else line.encode()) + b"\n")
    sys.stdout.buffer.flush()


def main():
    cores = len(os.sched_getaffinity(0))
    p = argparse.ArgumentParser(description="Starts the tests in tools/tests side by side (see the top of this file).")
    p.add_argument("mode", choices=("lint", "qml"))
    p.add_argument("--jobs", default=os.environ.get("C4_TEST_JOBS") or str(min(2 * cores, 16)))
    p.add_argument("--check", nargs=2, action="append", default=[], metavar=("TITLE", "COMMAND"))
    p.add_argument("--qml-dir", default=os.path.expanduser("~/.local/lib/qt6/qml"))
    p.add_argument("--limit", type=int, default=LIMIT,
                   help="seconds a test may take (only tools/tests/ci-runner sets it)")
    args = p.parse_args()
    if not re.fullmatch(r"[1-9][0-9]{0,2}", args.jobs):
        p.error(f"--jobs or C4_TEST_JOBS has to be a number from 1: {args.jobs!r}")
    at_once, lint, label = int(args.jobs), args.mode == "lint", f"ci-{args.mode}"
    env = own_environment()
    began = time.monotonic()
    runner = Runner()
    tmp = None
    failed, could_not_run, title = [], [], None
    listed = {}
    try:
        checks = [Job(t, t, "check" if lint else "compile", shlex.split(c), env) for t, c in args.check]
        if lint:
            tests, listed = lint_jobs(env, args.limit)
            jobs = checks + tests
        else:
            tmp = tempfile.mkdtemp(prefix="c4-ci-qml.")
            tests = qml_jobs(env, args.limit, args.qml_dir, tmp)
            jobs = tests + checks
        found = len(jobs)
        for job in jobs:
            job.expected, job.cores = COST[args.mode].get(job.name, (job.expected, job.cores))
        folder_lines = sorted(listed.items())

        def heading(new):
            nonlocal title
            if new != title:
                title = new
                say(f"== {new}")

        def show(job):
            heading(job.title)
            while job.kind == "lint" and folder_lines and folder_lines[0][0] < job.name:
                say(folder_lines.pop(0)[1][1])
            lines, passed = result(job, args.limit)
            say(*lines)
            if not passed:
                (could_not_run if passed is None else failed).append(job.name)

        runner.run(jobs, at_once, cores, show)
        if runner.stopped_by is None:
            if folder_lines:
                heading("tests (tools/tests)")
                say(*(line for _, (_, line) in folder_lines))
            failed += [name for name, (fine, _) in listed.items() if not fine]
            ended = sum(job.done for job in jobs)
            if not tests or not found == runner.started == ended:
                say(f"FAIL: {found} tests and checks found, {runner.started} started, {ended} ended")
                failed.append("the count")
        else:
            say(f"{label}: stopped by {signal.Signals(runner.stopped_by).name}, still running: "
                + (", ".join(sorted(j.name for j in runner.running.values())) or "nothing"))
    finally:
        # A test's leftovers; when stopped (or on an error here) also the tests. INT first: a shell runs its EXIT trap
        # and Python its finally blocks, which remove their folders. (On GitHub nothing in the jobs' container gets a
        # signal: the container is removed)
        kind = [] if runner.stopped_by is None and not runner.running else [(signal.SIGINT, 2)]
        runner.end_all(*kind, (signal.SIGTERM, 2), (signal.SIGKILL, 1))
        if tmp:
            shutil.rmtree(tmp, ignore_errors=True)
    if runner.stopped_by is not None:
        # By the same signal, so that whoever started this knows it was stopped
        signal.signal(runner.stopped_by, signal.SIG_DFL)
        os.kill(os.getpid(), runner.stopped_by)
    slowest = sorted(jobs, key=lambda j: -j.seconds)[:5]
    kinds = [f"{n} {what}" for what in ("qml", "manual", "helper")
             if (n := sum(line.startswith(what + ":") for _, line in listed.values()))]
    say(f"{runner.started} of {found} tests and checks run" + (f" ({', '.join(kinds)} only listed)" if kinds else "")
        + f" in {time.monotonic() - began:.0f} s, {at_once} at once; slowest: "
        + ", ".join(f"{j.name} {j.seconds:.0f} s" for j in slowest))
    if failed:
        say(f"failed: {', '.join(failed)}")
    if failed or could_not_run and lint:
        say(f"{label}: FAILED")
        return 1
    if could_not_run:
        say(f"{label}: INCOMPLETE (a check couldn't run)")
        return 2
    say(f"{label}: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
