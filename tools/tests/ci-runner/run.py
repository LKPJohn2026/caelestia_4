#!/usr/bin/env python3
"""caelestia4: tools/ci/run-tests.py, which starts every test in tools/tests/ for ci-lint.sh and ci-qml.sh.

  python3 -I tools/tests/ci-runner/run.py

Runs it on made-up tools/tests/ folders in a throwaway directory: a failure and a time limit are named and shown, no
test's lines mix with another's and their order never changes, what isn't run is listed, a folder with nothing to run
and a run.sh without its x bit fail, a test gets the environment it always got, and neither a finished run nor a
stopped one leaves a process or a folder. Offline, about 30 seconds, nearly all of them waiting.
"""
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
RUNNER = f"{ROOT}/tools/ci/run-tests.py"
NAP = f"987.{os.getpid()}"  # how long a made-up test would sleep: also how its processes are known
failures = []


def check(ok, what, seen=""):
    if ok:
        print(f"ok: {what}")
    else:
        failures.append(what)
        print(f"FAIL {what}\n{seen}")


class Repo:
    """A folder with a tools/tests/ of its own; the tests write what they have to say to .../seen."""
    def __init__(self, top, name):
        self.root, self.seen, self.tmp = f"{top}/{name}", f"{top}/{name}/seen", f"{top}/{name}/tmp"
        for d in (f"{self.root}/tools/tests", self.seen, self.tmp):
            os.makedirs(d)
        self.env = {"PATH": os.environ["PATH"], "HOME": self.root, "TMPDIR": self.tmp, "SEEN": self.seen}

    def add(self, name, script=None, *, file="run.sh", mode=0o755, **files):
        folder = f"{self.root}/tools/tests/{name}"
        os.mkdir(folder)
        if script is not None:
            files[file] = ("#!/usr/bin/env bash\n" if file == "run.sh" else "") + script
        for f, text in files.items():
            with open(f"{folder}/{f}", "w") as out:
                out.write(text)
            os.chmod(f"{folder}/{f}", mode)

    def command(self, mode, *more):
        return ["python3", "-I", RUNNER, mode, *more]

    def run(self, mode, *more, **env):
        done = subprocess.run(self.command(mode, *more), cwd=self.root, env=self.env | env, stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
        return done.returncode, done.stdout


def alive(words):
    """The processes with this in their command line (its arguments joined by spaces)."""
    found = []
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                if words in f.read().replace(b"\0", b" ").decode(errors="replace"):
                    found.append(int(pid))
        except OSError:
            pass
    return found


def napping():
    return alive(f"sleep {NAP} ")


def until(what, seconds=20):
    end = time.monotonic() + seconds
    while not (value := what()) and time.monotonic() < end:
        time.sleep(0.02)
    return value


def lint(top):
    r = Repo(top, "lint")
    r.add("a-late", "echo hidden; sleep 0.6; echo 'a-late: OK'; echo; ")
    # Two at the same time, each writing in many small pieces: their lines have to stay together
    chatter = 'echo "ok: hidden"; echo "  ok hidden too"; for i in $(seq 60); do printf "%s" "{0}"; printf "%s\\n" "-$i"; ' \
              'sleep 0.005; done; echo "  FAIL {0} said so"; exit 3'
    r.add("b-talks", chatter.replace("{0}", "bbb"))
    r.add("c-talks", chatter.replace("{0}", "ccc"))
    r.add("d-python", "import sys\nprint('d-python: OK', sys.flags.isolated)\n", file="run.py", mode=0o644)
    r.add("e-desktop", "touch $SEEN/ran", MANUAL="needs a desktop\n")
    r.add("f-shell", QML="")
    r.add("g-shell", "touch $SEEN/ran", QMLRUN="")
    r.add("h-stub", HELPER="for a-late\n")
    r.add("i-env", 'env -0 | sort -z | tr "\\0" "\\n" | grep -vE "^(_|SHLVL|PWD|OLDPWD)=" > $SEEN/env; [ -t 0 ] || cat; '
          'echo "$0 in $PWD" > $SEEN/how; echo "i-env: OK"')
    r.add("j-silent", "exit 0")
    want = ["== tests (tools/tests)", "a-late: OK", *[f"bbb-{i}" for i in range(1, 61)], "  FAIL bbb said so",
            "FAIL: tools/tests/b-talks", *[f"ccc-{i}" for i in range(1, 61)], "  FAIL ccc said so",
            "FAIL: tools/tests/c-talks", "d-python: OK 1", "manual: e-desktop", "qml: f-shell (tools/ci-qml.sh)",
            "qml: g-shell (tools/ci-qml.sh)", "helper: h-stub", "i-env: OK"]
    for jobs in ("1", "8"):
        code, out = r.run("lint", "--jobs", jobs)
        lines = out.splitlines()
        check(code == 1 and lines[:len(want)] == want and lines[-1] == "ci-lint: FAILED"
              and lines[-2] == "failed: b-talks, c-talks",
              f"{jobs} at once: the same lines in the same order, none mixed, both failures named with their output", out)
        check(lines[-3].startswith("6 of 6 tests and checks run (2 qml, 1 manual, 1 helper only listed) in ")
              and f"{jobs} at once; slowest: " in lines[-3], f"{jobs} at once: the total", out)
        check(not os.path.exists(f"{r.seen}/ran"), f"{jobs} at once: a listed test isn't run")
        with open(f"{r.seen}/env") as f:
            seen = f.read().splitlines()
        check(seen == sorted(f"{k}={v}" for k, v in r.env.items()),
              f"{jobs} at once: a test gets the script's environment and nothing more", seen)
        with open(f"{r.seen}/how") as f:
            check(f.read() == f"tools/tests/i-env/run.sh in {r.root}\n", f"{jobs} at once: started from the repo's root")

    # Side by side for real, and the number at once is kept to: each test waits for the other two to have started
    r = Repo(top, "together")
    for name in "abc":
        r.add(name, 'touch $SEEN/$$; for _ in $(seq 400); do [ "$(ls $SEEN | wc -l)" -ge 3 ] && exit 0; sleep 0.05; done; '
              'echo "alone"; exit 1')
    code, out = r.run("lint", C4_TEST_JOBS="3")
    check(code == 0 and out.endswith("ci-lint: OK\n"), "C4_TEST_JOBS=3 runs three at once", out)
    r = Repo(top, "apart")
    for name in "abcd":
        r.add(name, 'mkdir $SEEN/$$; [ "$(ls $SEEN | wc -l)" -le 2 ] || { echo "too many"; exit 1; }; sleep 0.1; rmdir $SEEN/$$')
    code, out = r.run("lint", "--jobs", "2")
    check(code == 0, "--jobs 2 never runs three", out)
    for wrong in ("0", "x", "-1", ""):
        code, out = r.run("lint", f"--jobs={wrong}")
        check(code == 2 and "a number from 1" in out, f"--jobs={wrong!r} is refused", out)

    # What would be dropped by a mistake fails instead
    for name, files, words in (("no-run-file", {"notes.txt": ""}, "has no run.sh, run.py, QML, QMLRUN, MANUAL or HELPER"),
                               ("no-x-bit", {"run.sh": "exit 0", "run.py": ""}, "run.sh is not executable")):
        r = Repo(top, name)
        r.add("fine", "echo 'fine: OK'")
        r.add("lost", mode=0o644, **files)
        code, out = r.run("lint")
        check(code == 1 and words in out and "failed: lost" in out and "fine: OK" in out, f"{name} fails", out)
    r = Repo(top, "empty")
    code, out = r.run("lint")
    check(code == 1 and "0 tests and checks found" in out, "no tests at all fails", out)

    # The other checks: before the tests, in the order given, and any exit but 0 fails
    r = Repo(top, "checks")
    r.add("test", "echo 'test: OK'")
    code, out = r.run("lint", "--check", "First", "sh -c 'sleep 0.3; echo one; echo two'", "--check", "Second",
                      "sh -c 'echo three; exit 2'", "--check", "Third", "no-such-command")
    check(code == 1 and out.startswith("== First\none\ntwo\n== Second\nthree\n== Third\nno-such-command: No such file "
                                       "or directory\n== tests (tools/tests)\ntest: OK\n4 of 4 ")
          and "failed: Second, Third" in out, "other checks: in order, in full, each failure counts", out)


def limits(top):
    r = Repo(top, "limits")
    r.add("fine", "echo 'fine: OK'")
    r.add("hangs", f"echo 'before it hung'; sleep {NAP}")
    began = time.monotonic()
    code, out = r.run("lint", "--limit", "1")
    check(code == 1 and "before it hung\nFAIL: tools/tests/hangs (still running after its 1 s)\n" in out
          and "fine: OK" in out and time.monotonic() - began < 15, "a test that hangs is cut off and named", out)
    check(not napping(), "nothing of it is left")
    # One that ends but leaves a process, the second also away from its session and with the output still open
    r = Repo(top, "leaves")
    r.add("holds", f"sleep {NAP} & setsid sleep {NAP} & echo 'holds: OK'")
    r.add("quiet", f"setsid sleep {NAP} > /dev/null 2>&1 & echo 'quiet: OK'")
    r.add("shell", f"sleep {NAP} & echo 'SMOKE OK'", QMLRUN="")
    held = "left a process holding its output, 10 s after its end\n"
    code, out = r.run("lint")
    check(code == 1 and f"holds: OK\nFAIL: tools/tests/holds {held}" in out and "quiet: OK\n" in out
          and "failed: holds\n" in out, "a test that leaves a process holding its output fails, and the run ends", out)
    check(not napping(), "and the processes are ended with the run")
    code, out = r.run("qml", "--check", "compile-check", f"sh -c 'sleep {NAP} & exit 0'")
    check(code == 1 and f"FAIL: tools/tests/shell {held}" in out and f"FAIL: compile-check {held}" in out
          and "failed: shell, compile-check\n" in out, "the same in qml mode", out)


def stopped(top):
    for sig, mode in ((signal.SIGINT, "lint"), (signal.SIGTERM, "qml"), (signal.SIGKILL, "lint")):
        r = Repo(top, f"stopped-{sig.name}")
        # A stand-in for the bus most of the QML tests start: only a TERM makes it remove its socket
        bus = f"{r.root}/dbus-daemon"
        with open(bus, "w") as f:
            f.write(f"#!/bin/bash\ntrap 'rm -f {r.tmp}/dbus-'$1'; exit' TERM\ntouch {r.tmp}/dbus-$1\nsleep {NAP} &\nwait\n")
        os.chmod(bus, 0o755)
        body = (f"echo $$ > {r.seen}/shell-$$; T=$(mktemp -d {r.tmp}/test.XXXXXX); trap 'rm -rf \"$T\"' EXIT; "
                f"env --default-signal=INT {bus} $$ & until [ -e {r.tmp}/dbus-$$ ]; do sleep 0.02; done; "
                f"touch {r.seen}/ready-$$; sleep {NAP} & sleep {NAP}")
        python = (f"import pathlib, tempfile, time\nwith tempfile.TemporaryDirectory(dir='{r.tmp}') as t:\n"
                  f"    pathlib.Path('{r.seen}/ready-python').touch()\n    time.sleep({NAP})\n")
        for name in ("one", "two"):
            r.add(name, body, **({"QMLRUN": ""} if mode == "qml" else {}))
        if mode == "lint":
            r.add("three", python, file="run.py")
        ready = 3 if mode == "lint" else 2
        p = subprocess.Popen(r.command(mode), cwd=r.root, env=r.env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, start_new_session=True,
                             # a shell's background job starts with INT ignored, and the runner leaves it so
                             preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))
        until(lambda: sum(f.startswith("ready") for f in os.listdir(r.seen)) == ready)
        p.send_signal(sig)
        try:
            out, _ = p.communicate(timeout=20)
        except subprocess.TimeoutExpired:
            p.kill()
            out, _ = p.communicate()
        shells = [int(f.split("-")[1]) for f in os.listdir(r.seen) if f.startswith("shell")]
        check(p.returncode == -sig, f"{sig.name}: ends by the same signal", p.returncode)
        # After a KILL the runner can't do any of this: its tests get a TERM from the kernel
        gone = until(lambda: not any(os.path.exists(f"/proc/{s}") for s in shells) and not alive(r.root))
        check(len(shells) == 2 and gone, f"{sig.name}: every test is ended", alive(r.root))
        if sig != signal.SIGKILL:
            check(not napping(), f"{sig.name}: and what they started", napping())
            check(os.listdir(r.tmp) == [], f"{sig.name}: no folder is left, and no socket of a bus", os.listdir(r.tmp))
            check(f"ci-{mode}: stopped by {sig.name}, still running: one, t" in out, f"{sig.name}: says what was running", out)


def qml(top):
    r = Repo(top, "qml")
    # A stand-in for qs and dbus-run-session: the shell.qml of a made-up test is a shell script
    os.mkdir(f"{r.root}/bin")
    for name, text in (("dbus-run-session", 'shift; exec "$@"'), ("qs", 'echo "qs $*"; exec bash "$2/shell.qml"')):
        with open(f"{r.root}/bin/{name}", "w") as f:
            f.write(f"#!/usr/bin/env bash\n{text}\n")
        os.chmod(f"{r.root}/bin/{name}", 0o755)
    r.env["PATH"] = f"{r.root}/bin:{r.env['PATH']}"
    r.env["SECRET"] = "not for the tests"
    environment = f'env -0 | sort -z | tr "\\0" "\\n" | grep -vE "^(_|SHLVL|PWD|OLDPWD)=" > {r.seen}/$1'
    r.add("shell-good", QML="", **{"shell.qml": f"set -- shell-good; {environment}; echo ' INFO: SMOKE OK'; exit 124"})
    r.add("shell-bad", QML="", **{"shell.qml": "echo 'nothing much'; echo ' ERROR: no such type'; exit 1"})
    r.add("run-good", f"set -- run-good; {environment}; ls -A $HOME; stat -c %a $XDG_RUNTIME_DIR > {r.seen}/mode; "
          "echo 'SMOKE OK'", QMLRUN="")
    r.add("run-bad", "echo 'ok: hidden'; echo 'why it failed'; echo ' SMOKE OK, almost'", QMLRUN="")
    r.add("native-colour", f'set -- native; {environment}; echo "no such line needed"', MANUAL="")
    r.add("native-hypr", "echo 'ok: hidden'; echo 'why it failed'; exit 4", MANUAL="")
    r.add("not-here", f"touch {r.seen}/ran")
    prefix = f"{r.root}/prefix"
    command = ["qml", "--qml-dir", f"{prefix}/lib/qt6/qml", "--check", "compile-check"]
    code, out = r.run(*command, "sh -c 'echo \"compile: $SECRET\"; exit 2'")
    want = ["== QML tests (tools/tests/*/QML)",
            "FAIL: tools/tests/shell-bad (qs exit 1, no SMOKE OK line)", " ERROR: no such type", "qml: shell-good OK",
            "== QML runs (tools/tests/*/QMLRUN)",
            "FAIL: tools/tests/run-bad (run.sh exit 0, no SMOKE OK line)", "why it failed", " SMOKE OK, almost",
            "qml: run-good OK",
            "== native-hypr (tools/tests/native-hypr/run.sh)",
            "FAIL: tools/tests/native-hypr (run.sh exit 4)", "why it failed",
            "== native-colour (tools/tests/native-colour/run.sh)", "qml: native-colour OK",
            "== compile-check", "compile: not for the tests"]
    lines = out.splitlines()
    check(code == 1 and lines[:len(want)] == want and lines[-2:] == ["failed: shell-bad, run-bad, native-hypr",
                                                                    "ci-qml: FAILED"],
          "qml: each kind passes and fails by its own rule, in order", out)
    check(not os.path.exists(f"{r.seen}/ran"), "qml: a test that isn't its own isn't run")
    for name in ("shell-good", "run-good", "native"):
        with open(f"{r.seen}/{name}") as f:
            seen = dict(line.split("=", 1) for line in f.read().splitlines())
        home = seen.get("HOME", "")
        want = {"PATH": r.env["PATH"], "LANG": "C.UTF-8", "HOME": home, "XDG_CONFIG_HOME": f"{home}/.config",
                "XDG_STATE_HOME": f"{home}/.local/state", "XDG_CACHE_HOME": f"{home}/.cache",
                "XDG_DATA_HOME": f"{home}/.local/share", "XDG_RUNTIME_DIR": home.removesuffix("home") + "run",
                "QT_QPA_PLATFORM": "offscreen", "QML_IMPORT_PATH": f"{prefix}/lib/qt6/qml",
                "QS_DISABLE_CRASH_HANDLER": "1"} | ({"NATIVE_PREFIX": prefix} if name == "native" else {})
        check(seen == want and home.startswith(f"{r.tmp}/c4-ci-qml."), f"qml: {name} gets the empty environment", seen)
    with open(f"{r.seen}/mode") as f:
        check(f.read() == "700\n", "qml: its XDG_RUNTIME_DIR is private")
    check(os.listdir(r.tmp) == [], "qml: no folder is left", os.listdir(r.tmp))

    for name in ("shell-bad", "run-bad", "native-hypr"):
        shutil.rmtree(f"{r.root}/tools/tests/{name}")
    for wanted, last, check_exit in ((0, "ci-qml: OK", 0), (1, "ci-qml: FAILED", 1),
                                     (2, "ci-qml: INCOMPLETE (a check couldn't run)", 2)):
        code, out = r.run(*command, f"sh -c 'exit {check_exit}'")
        check(code == wanted and out.splitlines()[-1] == last, f"qml: compile-check's exit {check_exit}: {last}", out)


def main():
    top = tempfile.mkdtemp(prefix="c4-ci-runner.")
    try:
        lint(top)
        limits(top)
        stopped(top)
        qml(top)
    finally:
        shutil.rmtree(top, ignore_errors=True)
    if failures:
        print(f"{len(failures)} failed")
        return 1
    print("ci-runner tests: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
