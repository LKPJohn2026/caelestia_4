"""Exercise the checkout helpers with real pipes and disposable process trees.

Only the private copy has a simulated cgroup mapping and fault injection. No
test switches, arbitrary worker commands or alternate /proc root in production.

run.py stopping|recovery runs that half in a private copy of its own; run.sh runs
the two side by side, because both mostly wait for real deadlines.
"""
import ctypes
import fcntl
import json
import os
from pathlib import Path
import runpy
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import time

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[2] / "dots/.config/quickshell/ii/scripts/caelestia4"
OWNER = "1"*32
NEW = "2"*32
CANARY = "synthetic-secret-prompt-monitor"
PROMPT = "synthetic-private-prompt"
MONITOR = "synthetic-monitor-title"
PYTHON = sys.executable
MANAGER = r'''#!/usr/bin/python3 -I
import os, sys, time
from pathlib import Path
root = Path(os.environ["XDG_RUNTIME_DIR"])
args = sys.argv[1:]
with (root/"manager-log").open("a") as log:
    print(args, os.environ.get("TEST_SECRET"), file=log)
if Path(sys.argv[0]).name == "systemd-run":
    assert {"--pipe","--user","--quiet","--collect","--property=KillMode=control-group",
            "--property=After=caelestia4-shell.service","--property=BindsTo=caelestia4-shell.service",
            "--slice=caelestia4-review.slice"} <= set(args)
    cmd = args[args.index("--")+1:]
    (root / ("spawn-"+str(os.getpid()))).write_text(cmd[-3])
    while (root / "submit").exists(): time.sleep(.01)
    os.execv(cmd[0], cmd)
if (root/"stall").exists(): time.sleep(12)
if (root/"offline").exists(): sys.exit(1)
if "show" in args:
    print("ActiveState=active")
    print("MainPID="+(root/"shell").read_text())
elif "list-units" in args and (root/"survivor").exists():
    print("caelestia4-review.slice loaded active active")
elif "list-units" in args and (root/"unloaded").exists():
    gone, pending = (root/"unloaded").read_text().split()
    if (root/"stop-log").read_text().count(gone) < 3:
        print(pending, "loaded deactivating stop-sigterm")
elif "list-jobs" in args and (root/"job").exists():
    print("123", (root/"job").read_text(), "start waiting")
elif "cancel" in args:
    assert args[-1]=="123"
    (root/"job").unlink()
elif "stop" in args:
    (root/"stop-log").open("a").write(" ".join(args)+"\n")
    if (root/"unloaded").exists() and (root/"unloaded").read_text().split()[0] in args:
        sys.exit(1)
'''
HOOKS = r'''
root = Path(ENV["XDG_RUNTIME_DIR"])
original = proc
parents = iter(range(1 << 22, 1 << 30))

def proc(pid):
    uid, ticks, group, _, parent = original(pid)
    path = root/("member-"+str(pid))
    cg = BASE+"/"+unit(path.read_text()) if path.exists() else "/outside"
    # A stop can end a worker's parent between two looks at it. Here that happens
    # every time, and the worker still has to get its signal.
    if path.exists():
        parent = next(parents)
    return uid, ticks, group, cg, parent

def populated(path):
    for member in root.glob("member-*"):
        pid = int(member.name.split("-")[1])
        try:
            if proc(pid)[3].startswith(path) and Path(f"/proc/{pid}/stat").read_bytes().rsplit(b") ",1)[1][:1]!=b"Z":
                return True
        except OSError:
            pass
    return False

def barrier(name):
    if (root/name).exists():
        (root/(name+"-hit")).touch()
        while (root/name).exists(): time.sleep(.01)

def register():
    key=sys.argv[-3]
    (root/("member-"+str(os.getpid()))).write_text(key)
    barrier("guard")

def tree(key):
    assert not any(int(n)>2 and os.path.exists("/proc/self/fd/"+n) for n in os.listdir("/proc/self/fd"))
    for n in ("0","1"):
        assert os.readlink("/proc/self/fd/"+n).startswith("pipe:")
    if (root/"hung").exists():
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        if not os.fork():
            os.setsid()
            (root/("member-"+str(os.getpid()))).write_text(key)
            time.sleep(90)
            os._exit(0)
    (root/("echo-"+key)).write_text(os.readlink("/proc/self/fd/0")+" "+os.readlink("/proc/self/fd/1"))
'''


def wait(test, seconds=4):
    deadline = time.monotonic()+seconds
    while not test():
        assert time.monotonic() < deadline, test
        time.sleep(.02)


def alive(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_bytes().rsplit(b") ", 1)[1][:1] != b"Z"
    except FileNotFoundError:
        return False


def start(*args, panic=False):
    script = base / ("agent-panic.py" if panic else "team-workers.py")
    p = subprocess.Popen([PYTHON, "-I", str(script), *args], env=env, start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    processes.append(p)
    return p


def check_private(data):
    for marker in (CANARY, PROMPT, MONITOR):
        assert marker.encode() not in data


def check_files():
    for path in [record, root/"stop-log", root/"manager-log", root/"notify-log",
                 epoch.parent/"panic.stamp", *root.glob("spawn-*")]:
        check_private(path.read_bytes())


def finish(p, code=0, timeout=8):
    out, err = p.communicate(timeout=timeout)
    assert CANARY.encode() not in out+err
    check_private(out+err)
    assert p.returncode == code, (p.args, out, err)
    return out


def state():
    return json.loads(record.read_text())


def launch(n=1, owner=OWNER):
    stamp = epoch.read_text() if epoch.exists() else "initial"
    return start("launch", owner, stamp, f"a{n}", f"a{n+1}")


def ready(p):
    assert select.select([p.stdout], [], [], 5)[0]
    line = p.stdout.readline()
    check_private(line)
    assert line and json.loads(line).get("ready"), (line, p.stderr.read() if p.poll() is not None or b"false" in line else "")
    return p


def members():
    return [int(f.name.split("-")[1]) for f in root.glob("member-*")]


def panic(code=0):
    t = time.monotonic()
    result = finish(start(panic=True), code)
    elapsed = time.monotonic()-t
    assert elapsed < 8
    print("panic", round(elapsed, 2), "s", result.decode().strip())
    return result


def idle_agent():
    single = subprocess.Popen([PYTHON, "-I", "-c", "import time; time.sleep(120)", CANARY],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)
    processes.append(single)
    return single


def stopping():
    patience()
    for target in ("all", "a1"):
        result = json.loads(finish(start("stop", OWNER, target, "interrupted")))
        assert result["ok"] and result["count"] == 0
        assert not (root/"caelestia4-temp").exists()
    assert json.loads(finish(start("startup", OWNER)))["ok"]
    panic()
    assert not record.parent.exists()
    (root/"hung").touch()
    (root/"notify-hang").touch()
    single = idle_agent()
    p = ready(launch())
    check_private(record.read_bytes())
    wait(lambda: len(members()) == 4)
    assert record.stat().st_mode & 0o777 == 0o600 and record.parent.stat().st_mode & 0o777 == 0o700
    pipes = [part for f in root.glob("echo-*") for part in f.read_text().split()]
    pipes.extend(os.readlink(f"/proc/{single.pid}/fd/{i}") for i in (0, 1))
    assert len(set(pipes)) == 6
    assert all(f.is_file() for f in record.parent.iterdir())
    (root/"job").write_text(state()["runs"][0]["unit"])
    panic()
    assert not any(map(alive, members())) and not (root/"job").exists()
    assert not state()["runs"] and [r["end"] for r in state()["rows"]] == ["stopped"]*2
    assert single.poll() is None and "caelestia4-review.slice" in (root/"stop-log").read_text()
    for f in [record, root/"stop-log", epoch.parent/"panic.stamp"]:
        assert CANARY not in f.read_text()
    check_files()
    p.wait(timeout=4)
    (root/"notify-hang").unlink()
    print("PASS 1–3,10,14–16 hung trees, private pipes, idle, notifier, outcome markers")

    p = ready(launch(3))
    (root/"offline").touch()
    panic(1)
    assert state()["blocked"] and single.poll() is None
    wait(lambda: not any(map(alive, members())))
    finish(launch(5), 1)
    finish(start("startup", NEW), 1)
    (root/"offline").unlink()
    (root/"survivor").touch()
    panic(1)
    assert state()["blocked"]
    (root/"survivor").unlink()
    panic()
    assert not state()["blocked"]
    p.wait(timeout=6)
    (root/"hung").unlink()
    p = ready(launch(1, NEW))
    finish(start("stop", NEW, "a1", "stopped"))
    assert len(state()["runs"]) == 1 and alive(state()["runs"][0]["pid"])
    p.kill()
    p.wait()
    result = json.loads(finish(start("startup", OWNER)))
    assert {r["end"] for r in result["rows"]} == {"stopped","interrupted"}
    assert not state()["runs"] and not any(map(alive, members()))
    print("PASS 7,9,12 offline pidfds, survivor block, verified retry, stop one and crash")
    single.kill()
    single.wait()


def patience():
    """How long a stop goes on asking a manager that answers late or not at all. On a clock of its own: with real delays
    the test had 6 s for 4 s of them, too little on a machine that is slow itself."""
    os.environ.update(env)
    cleanup = runpy.run_path(str(base/"team-workers.py"))["cleanup"]
    run = dict(unit="caelestia4-review-x.service", pid=0)

    def stop(answers, until=6.0):
        """answers(call number): what the manager says, None for nothing within the 0.65 s it is given"""
        clock, calls = [0.0], [0]

        def control(limit, *args):
            calls[0] += 1
            answer = answers(calls[0], args)
            clock[0] += .01 if answer is not None else min(.65, max(.01, limit-clock[0]))
            if answer is None or clock[0] >= limit:
                raise subprocess.TimeoutExpired(args, .65)
            return answer

        class Time:
            sleep = staticmethod(lambda seconds: clock.__setitem__(0, clock[0]+seconds))
        cleanup.__globals__.update(control=control, now=lambda: clock[0], time=Time, signal_owned=lambda *_: None,
                                   populated=lambda _: False)
        return cleanup([run], False, until, False), clock[0]

    # Five answers too late, one more than the two rounds of signals ask for, then: nothing is left
    ok, took = stop(lambda n, _: None if n <= 5 else "")
    assert ok and took < 4, took
    # Late now and then, all along
    ok, took = stop(lambda n, args: None if n % 3 == 0 else "" if n > 12 or "list-units" not in args else
                    run["unit"]+" loaded deactivating stop-sigterm", 14.0)
    assert ok and took < 14, took
    # Nothing at all: given up, well before the time is over, and never called a clean stop
    ok, took = stop(lambda n, _: None, 14.0)
    assert not ok and 3 < took < 7, took
    # It answers, and the unit never goes: until the end, with a moment left to write that down
    ok, took = stop(lambda n, args: run["unit"]+" loaded active running" if "list-units" in args else "")
    assert not ok and 5 < took < 6, took
    print("PASS a manager that is slow for a few seconds doesn't make a clean stop unconfirmed, a silent one does")


def recovery():
    single = idle_agent()
    assert json.loads(finish(start("startup", OWNER)))["ok"]
    for idx, name in enumerate(("intent","submit","guard")):
        for f in root.glob("spawn-*"):
            f.unlink()
        for f in root.glob("echo-*"):
            f.unlink()
        flag = root/name
        flag.touch()
        p = launch(1+2*idx)
        if name == "submit":
            wait(lambda: len(list(root.glob("spawn-*"))) == 2)
        else:
            wait(lambda: (root/(name+"-hit")).exists())
        assert len(state()["runs"]) == 2
        if name == "intent":
            p.kill()
            p.wait()
            assert not list(root.glob("spawn-*"))
        else:
            first = start(panic=True)
            wait(lambda: state()["blocked"] or not state()["runs"])
            flag.unlink()
            finish(first)
            p.wait(timeout=5)
        flag.unlink(missing_ok=True)
        finish(start("startup", OWNER))
        assert not state()["runs"] and not list(root.glob("echo-*"))
    p = ready(launch(7))
    # A fresh request uses fresh attempt numbers.
    group = [start(panic=True), start(panic=True), start("startup", NEW)]
    for operation in group:
        finish(operation)
    p.wait(timeout=5)
    assert not state()["blocked"] and not state()["runs"]
    p = ready(launch(1, NEW))
    panic()
    p.wait(timeout=5)
    print("PASS 4–6 intent before spawn, delayed guard and submission, overlapping sweeps")

    previous = set(root.glob("spawn-*"))
    (root/"fail-write").touch()
    finish(launch(3, NEW), 1)
    assert set(root.glob("spawn-*")) == previous
    (root/"fail-write").unlink()
    (root/"guard").touch()
    (root/"guard-hit").unlink(missing_ok=True)
    p = launch(3, NEW)
    wait(lambda: (root/"guard-hit").exists())
    (root/"offline").touch()
    panic(1)
    assert state()["blocked"]
    (root/"guard").unlink()
    (root/"offline").unlink()
    p.wait(timeout=6)
    panic()
    assert not state()["blocked"]
    print("PASS 4,7 write failure, offline during submission")

    good = record.read_bytes()
    finish(start("launch", NEW, epoch.read_text(), PROMPT, "a6"), 1)
    assert record.read_bytes() == good
    injected = state()
    injected["rows"][0]["monitor"] = MONITOR
    data = json.dumps(injected).encode()
    record.write_bytes(data)
    panic(1)
    assert record.read_bytes() == data
    record.write_bytes(good)
    check_files()
    wrong = state()
    wrong["rows"][0]["sender"] = "../outside"
    foreign = state()
    foreign["rows"] = []
    foreign["runs"] = [dict(key="0"*32, unit="foreign.service", sender="fake-a", attempt="a1",
                            generation=1, phase="pending", shell=os.getpid(), end="", pid=0,
                            ticks=0, group=0, cgroup="")]
    for data in (json.dumps(foreign).encode(), b"", b"x"*65537, b"{", json.dumps(wrong).encode()):
        record.write_bytes(data)
        finish(start("startup", OWNER), 1)
        assert record.read_bytes() == data
    outside = base/"outside"
    outside.write_bytes(good)
    record.unlink()
    record.symlink_to(outside)
    finish(start("startup", OWNER), 1)
    finish(launch(3, NEW), 1)
    assert outside.read_bytes() == good
    record.unlink()
    (root/"offline").touch()
    finish(start("startup", OWNER), 1)
    (root/"offline").unlink()
    record.write_bytes(good)
    record.chmod(0o644)
    finish(start("startup", OWNER), 1)
    record.chmod(0o600)
    (root/"hung").touch()
    locked = ready(launch(5, NEW))
    wait(lambda: sum(map(alive, members())) == 4)
    with (record.parent/"lock").open("r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        panic(1)
        wait(lambda: not any(map(alive, members())))
    locked.wait(timeout=5)
    panic()
    p = ready(launch(7, NEW))
    (root/"stall").touch()
    panic(1)
    (root/"stall").unlink()
    p.wait(timeout=6)
    panic()
    assert single.poll() is None
    print("PASS 11,15 hostile state, missing known record, bounded lock and manager")
    (root/"hung").touch()
    p = ready(launch(9, NEW))
    t = time.monotonic()
    stop = start("stop", NEW, "a9", "stopped")
    finish(stop, timeout=15)
    elapsed = time.monotonic()-t
    assert 9.8 < elapsed < 15 and p.poll() is None
    sibling, = state()["runs"]
    assert sibling["attempt"] == "a10" and alive(sibling["pid"])
    print("PASS 3,16 stop one resistant participant in", round(elapsed, 2), "s, sibling lives")
    epoch.unlink()
    epoch.mkdir()
    panic(1)
    wait(lambda: not any(map(alive, members())))
    assert state()["blocked"]
    epoch.rmdir()
    panic()
    p.wait(timeout=5)
    print("PASS 13 failed rotation still stops the remaining participant")

    # Leave two submitted units without registered PIDs. The first has
    # already been collected and the second needs a third stop request.
    (root/"intent-hit").unlink(missing_ok=True)
    (root/"intent").touch()
    p = launch(11, NEW)
    wait(lambda: (root/"intent-hit").exists())
    p.kill()
    p.wait()
    (root/"intent").unlink()
    pending = state()
    for run in pending["runs"]:
        run["phase"] = "submitting"
    record.write_text(json.dumps(pending))
    gone, other = [run["unit"] for run in pending["runs"]]
    (root/"unloaded").write_text(gone+" "+other)
    panic()
    assert (root/"stop-log").read_text().count(gone) >= 3
    assert not state()["blocked"] and not state()["runs"]
    (root/"unloaded").unlink()
    print("PASS unloaded unit does not abort verification of its sibling")

    record.unlink()
    assert (record.parent/"known").exists()
    finish(launch(1), 1)
    (root/"offline").touch()
    panic(1)
    (root/"offline").unlink()
    finish(launch(1), 1)
    panic()
    assert not state()["blocked"] and not state()["runs"]
    p = ready(launch(1))
    panic()
    p.wait(timeout=5)
    check_files()
    print("PASS missing registry permits fresh pair only after verified recovery")
    identity_checks(single)
    single.kill()
    single.wait()


def identity_checks(single):
    # Isolate module globals and fake a replacement between lookup and pin.
    os.environ.update(env)
    ns = runpy.run_path(str(base/"team-workers.py"))
    signal_owned = ns["signal_owned"]
    g = signal_owned.__globals__
    victim = single.pid
    uid, ticks, group, _, parent = ns["original"](victim)
    path = ns["BASE"]+"/"+ns["unit"]("f"*32)
    row = dict(pid=victim, ticks=ticks+1, group=group, cgroup=path)
    calls = []
    def lookup(pid):
        if pid == victim:
            calls.append(pid)
            return uid, ticks+len(calls)-1, group, path, parent
        return ns["original"](pid)
    g["proc"] = lookup
    signal_owned(row, signal.SIGTERM, time.monotonic()+2)
    time.sleep(.1)
    assert len(calls) == 1 and single.poll() is None
    calls.clear()
    row["ticks"] = ticks
    signal_owned(row, signal.SIGTERM, time.monotonic()+2)
    time.sleep(.1)
    assert len(calls) == 2 and single.poll() is None
    try:
        g["UID"] = uid+1
        with ns["folder"]("team"):
            raise AssertionError("foreign owner")
    except ValueError:
        pass
    print("PASS 8,11 wrong start ticks, identity change after pin and wrong owner")


def install():
    for d in ["home","run","bin","data","cache","config","state"]:
        (base/d).mkdir(mode=0o700)
    for name in ("systemctl","systemd-run","notify-send","ydotool","voxtype"):
        path = base/"bin"/name
        path.write_text(MANAGER if name.startswith("system") else
                        '#!/bin/sh\necho "$@" >> "$XDG_RUNTIME_DIR/notify-log"\n'
                        '[ ! -e "$XDG_RUNTIME_DIR/notify-hang" ] || exec sleep 12\n')
        path.chmod(0o700)
        assert shutil.which(name, path=env["PATH"]) == str(path)
    (root/"shell").write_text(str(os.getpid()))
    shutil.copyfile(SOURCE/"agent-panic.py", base/"agent-panic.py")
    source = (SOURCE/"team-workers.py").read_text()
    for before, after in [
        ('if __name__ == "__main__":', HOOKS+'\nif __name__ == "__main__":'),
        ('key = payload(fd, *args)', 'register(); key = payload(fd, *args)'),
        ('def simulate(key):', 'def simulate(key):\n    tree(key)'),
        ('sys.stdin.buffer.read(1)', 'time.sleep(90) if (root/"hung").exists() else sys.stdin.buffer.read(1)'),
        ('os.replace(tmp,', 'require(not (root/"fail-write").exists()); os.replace(tmp,'),
        ('children = {}', 'barrier("intent"); children = {}')]:
        assert source.count(before)==1
        source = source.replace(before, after)
    (base/"team-workers.py").write_text(source)


def stopped(*_):
    """Ends through the finally below, and nothing cuts that short."""
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    sys.exit(143)


if __name__ == "__main__":
    # Said here, since run.sh starts one half in the background, where a shell has INT ignored
    signal.signal(signal.SIGINT, stopped)
    signal.signal(signal.SIGTERM, stopped)
    # Reap detached grandchildren ourselves, including when an assertion fails.
    assert ctypes.CDLL(None).prctl(36, 1, 0, 0, 0) == 0
    processes = []
    exercise = {"stopping": stopping, "recovery": recovery}[sys.argv[1]]
    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp)
        root = base/"run"
        record = root/"caelestia4-temp/team/state.json"
        epoch = root/"caelestia4-temp/acp/builtin.epoch"
        env = dict(HOME=str(base/"home"), XDG_RUNTIME_DIR=str(root), PATH=str(base/"bin")+":/usr/bin:/bin",
                   TEST_SECRET=CANARY,
                   **{f"XDG_{k.upper()}_HOME":str(base/k) for k in ("cache","config","data","state")})
        install()
        try:
            exercise()
        finally:
            for p in processes:
                if p.poll() is None:
                    p.kill()
                p.wait()
            # Only direct children of this subreaper, pinned before signalling.
            children = Path(f"/proc/self/task/{os.getpid()}/children")
            for _ in range(50):
                ids = children.read_text().split()
                if not ids:
                    break
                for pid in map(int, ids):
                    try:
                        pin = os.pidfd_open(pid)
                        try:
                            if str(pid) in children.read_text().split():
                                signal.pidfd_send_signal(pin, signal.SIGKILL)
                        finally:
                            os.close(pin)
                        os.waitpid(pid, 0)
                    except (ProcessLookupError, ChildProcessError):
                        pass
            assert not children.read_text().strip()
    print("team-workers", sys.argv[1]+": OK")
