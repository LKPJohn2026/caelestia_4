#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/agent-panic.py (the panic key's exec path).

  python3 -I tools/tests/agent-panic/run.py

Everything runs in a temporary directory with a fake HOME and XDG_RUNTIME_DIR and an environment made from scratch;
systemctl, notify-send and a hands server's stop command are stubs on PATH that record their argv. Only processes
this test starts are ever signalled. Checked:
- the real process shape: `timeout --kill-after=6 365d python3 -I <tmp>/acp-relay.py` (a fake relay under that name)
  whose child calls setsid() and has a grandchild that calls setsid() again and ignores TERM (other groups and
  sessions than rootPid's, so one group kill is not enough): every one gone within 3 s; panic.stamp written (0600)
  with "agent" and "ydotool"; one notification; `systemctl --user stop ydotool.service`;
- the pid-reuse guard: startedAt wrong -> nothing killed; a process with the right pid and start time but no
  acp-relay.py argument -> not killed;
- hands: the stop argv runs; `match` kills only our processes whose command line holds it, also one that ignores
  TERM (KILL after 2 s); a `match` under 6 characters is skipped;
- stopYdotool false -> systemctl not run;
- no panic.json, a panic.json others can write, or rootPid 0 -> exit 0, nothing killed, stamp and notification
  still there;
- the whole run stays under the script's 8 s.
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[3]
PANIC = REPO / "dots/.config/quickshell/ii/scripts/caelestia4/agent-panic.py"
failures = []
spawned = []
started = {}             # every pid this test started (the trees too), with its start time
TAG = uuid.uuid4().hex[:12]   # match words no other process of the user can hold
SHORT = "\u2603" + TAG[:4]    # five characters: one under the minimum


def check(ok, what, detail=""):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what + (f": {str(detail)[:600]}" if detail else ""))


def stat_fields(pid):
    try:
        with open(f"/proc/{pid}/stat") as f:
            return f.read().rsplit(")", 1)[1].split()
    except OSError:
        return None


def alive(pid):
    st = stat_fields(pid)
    return bool(st) and st[0] not in ("Z", "X")


def start_ticks(pid):
    return int(stat_fields(pid)[19])


def wait_gone(pids, seconds):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if not any(alive(p) for p in pids):
            return True
        time.sleep(0.05)
    return not any(alive(p) for p in pids)


def wait_file(path, seconds=5):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        try:
            text = path.read_text()
            if text.endswith("\n"):
                return text
        except OSError:
            pass
        time.sleep(0.02)
    return None


# The fake relay: a child in a new session, and under it a grandchild in another new session that ignores TERM.
# Each writes its pid to the pids file; the last line ends with a newline once all three are there.
FAKE_RELAY = r'''
import os, signal, sys, time
out = sys.argv[1]
def note(text):
    fd = os.open(out, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    os.write(fd, text.encode())
    os.close(fd)
signal.signal(signal.SIGTERM, signal.SIG_IGN)
if os.fork() == 0:
    os.setsid()
    if os.fork() == 0:
        os.setsid()
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        note("%d\n" % os.getpid())
        while True:
            time.sleep(1)
    note("%d " % os.getpid())
    while True:
        time.sleep(1)
note("%d " % os.getpid())
while True:
    time.sleep(1)
'''

# A long-running process whose command line holds the given words; IGNORE_TERM=1 makes it ignore TERM
SLEEPER = r'''
import os, signal, sys, time
if os.environ.get("IGNORE_TERM") == "1":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
open(sys.argv[1], "w").write("up\n")
while True:
    time.sleep(1)
'''

STUB = '''#!{py} -I
import json, os, sys
with open(os.path.join(os.environ["STUB_LOG"], "{name}.log"), "a") as f:
    f.write(json.dumps(sys.argv[1:]) + "\\n")
'''


class Env:
    def __init__(self, root):
        self.root = root
        self.home = root / "home"
        self.run = root / "run"
        self.bin = root / "bin"
        self.logs = root / "logs"
        self.relay = root / "relay" / "acp-relay.py"
        for d in (self.home, self.bin, self.logs, self.relay.parent):
            d.mkdir(parents=True)
        self.run.mkdir(mode=0o700)
        self.relay.write_text(FAKE_RELAY)
        (root / "sleeper.py").write_text(SLEEPER)
        for name in ("systemctl", "notify-send", "hands-stop"):
            p = self.bin / name
            p.write_text(STUB.format(py=sys.executable, name=name))
            p.chmod(0o755)
        self.acp = self.run / "caelestia4-temp" / "acp"
        self.n = 0

    def env(self):
        return {"HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.run), "LC_ALL": "C.UTF-8",
                "PATH": f"{self.bin}:/usr/local/bin:/usr/bin:/bin", "STUB_LOG": str(self.logs)}

    def reset(self):
        for f in self.logs.iterdir():
            f.unlink()
        if self.acp.exists():
            shutil.rmtree(self.acp)

    def log(self, name):
        try:
            return [json.loads(line) for line in (self.logs / f"{name}.log").read_text().splitlines()]
        except OSError:
            return []

    def write_config(self, cfg, mode=0o600):
        self.acp.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(self.acp.parent, 0o700)
        os.chmod(self.acp, 0o700)
        path = self.acp / "panic.json"
        path.write_text(json.dumps(cfg))
        path.chmod(mode)

    def stamp(self):
        try:
            path = self.acp / "panic.stamp"
            return json.loads(path.read_text()), path.stat().st_mode & 0o777
        except (OSError, ValueError):
            return None, None

    def agent_tree(self):
        """Starts timeout -> fake relay -> setsid child -> setsid grandchild; returns (timeout pid, all pids)"""
        self.n += 1
        pids_file = self.root / f"tree-{self.n}.pids"
        p = subprocess.Popen(["timeout", "--kill-after=6", "365d", sys.executable, "-I", str(self.relay),
                              str(pids_file)], env=self.env(), stdin=subprocess.DEVNULL, start_new_session=True)
        spawned.append(p)
        text = wait_file(pids_file)
        if text is None:
            raise RuntimeError("the fake relay did not start")
        pids = [p.pid] + [int(x) for x in text.split()]
        started.update({q: start_ticks(q) for q in pids})
        return p.pid, pids

    def sleeper(self, *words, ignore_term=False):
        self.n += 1
        ready = self.root / f"sleeper-{self.n}.up"
        env = dict(self.env(), IGNORE_TERM="1" if ignore_term else "0")
        p = subprocess.Popen([sys.executable, "-I", str(self.root / "sleeper.py"), str(ready), *words], env=env,
                             stdin=subprocess.DEVNULL, start_new_session=True)
        spawned.append(p)
        if wait_file(ready) is None:
            raise RuntimeError("the sleeper did not start")
        started[p.pid] = start_ticks(p.pid)
        return p.pid

    def panic(self):
        t0 = time.monotonic()
        r = subprocess.run([sys.executable, "-I", str(PANIC)], env=self.env(), cwd=str(self.root),
                           capture_output=True, text=True, timeout=30)
        return r, time.monotonic() - t0


def config(root=0, started=0, hands=None, ydotool=True):
    return {"version": 1, "rootPid": root, "startedAt": started, "hands": hands or [], "stopYdotool": ydotool}


def real_shape(env):
    print("the real process shape")
    env.reset()
    root, pids = env.agent_tree()
    sids = {int(stat_fields(p)[3]) for p in pids}
    check(len(pids) == 4 and len(sids) == 3, "the tree spans three sessions (timeout, setsid child, grandchild)",
          (pids, sids))
    env.write_config(config(root, start_ticks(root)))
    t0 = time.monotonic()
    r, took = env.panic()
    check(r.returncode == 0, "exit 0", r.stderr)
    check(wait_gone(pids, max(0.0, 3 - (time.monotonic() - t0))), "every process of the tree gone within 3 s",
          [p for p in pids if alive(p)])
    check(took < 8, "the run took under 8 s", took)
    stamp, mode = env.stamp()
    check(stamp is not None and "agent" in stamp["stopped"] and "ydotool" in stamp["stopped"],
          "panic.stamp names the agent and ydotool", stamp)
    check(mode == 0o600, "panic.stamp is 0600", oct(mode or 0))
    check(stamp is not None and isinstance(stamp.get("at"), int) and abs(stamp["at"] / 1000 - time.time()) < 60,
          "panic.stamp has the time in epoch ms", stamp)
    check(env.log("systemctl") == [["--user", "stop", "ydotool.service"]], "systemctl --user stop ydotool.service",
          env.log("systemctl"))
    notes = env.log("notify-send")
    check(len(notes) == 1 and notes[0][:5] == ["-a", "caelestia4", "-u", "critical", "Agent stopped"]
          and "the agent" in notes[0][5], "one critical notification naming the agent", notes)


def guards(env):
    print("the pid-reuse guard")
    env.reset()
    root, pids = env.agent_tree()
    env.write_config(config(root, start_ticks(root) + 1))
    r, _ = env.panic()
    time.sleep(0.3)
    check(r.returncode == 0 and all(alive(p) for p in pids), "startedAt wrong: nothing killed",
          [p for p in pids if not alive(p)])
    stamp, _ = env.stamp()
    check(stamp is not None and "agent" not in stamp["stopped"], "startedAt wrong: the stamp names no agent", stamp)
    kill_all(pids)

    env.reset()
    other = env.sleeper("not-the-relay.py")
    env.write_config(config(other, start_ticks(other)))
    r, _ = env.panic()
    time.sleep(0.3)
    check(r.returncode == 0 and alive(other), "right pid and start time but no acp-relay.py argument: not killed")
    kill_all([other])

    env.reset()
    root, pids = env.agent_tree()
    env.write_config(config(0, 0))
    r, _ = env.panic()
    time.sleep(0.3)
    check(r.returncode == 0 and all(alive(p) for p in pids), "rootPid 0 (the agent ended): nothing killed")
    kill_all(pids)


def hands(env):
    print("hands servers")
    env.reset()
    target = env.sleeper("--server", f"handsy-server-{TAG}")
    stubborn = env.sleeper(f"handsy-server-{TAG}", "--stubborn", ignore_term=True)
    bystander = env.sleeper("--server", f"another-{TAG}")
    short = env.sleeper("--server", SHORT)
    env.write_config(config(hands=[
        {"name": "handsy", "stop": ["hands-stop", "stop", "--now"], "match": f"handsy-server-{TAG}"},
        {"name": "short", "match": SHORT},
        {"name": "bad name!", "stop": ["hands-stop", "never"], "match": f"another-{TAG}"},
    ], ydotool=False))
    r, took = env.panic()
    check(r.returncode == 0, "exit 0", r.stderr)
    check(env.log("hands-stop") == [["stop", "--now"]], "the stop argv ran, as an argv (and not the bad entry's)",
          env.log("hands-stop"))
    check(wait_gone([target], 1), "the matching process is gone")
    check(wait_gone([stubborn], 1), "the matching process that ignores TERM is gone (KILL after the grace)")
    check(alive(bystander), "a process that does not match stays")
    check(alive(short), "a match under 6 characters is skipped")
    check(env.log("systemctl") == [], "stopYdotool false: systemctl not run", env.log("systemctl"))
    stamp, _ = env.stamp()
    check(stamp is not None and stamp["stopped"] == ["hands:handsy"], "the stamp names the hands entry", stamp)
    notes = env.log("notify-send")
    check(len(notes) == 1 and notes[0][5] == "Stopped: 1 computer-use tool.", "the notification counts it", notes)
    check(took < 8, "the run took under 8 s", took)
    kill_all([bystander, short])


def no_config(env):
    print("no usable panic.json")
    env.reset()
    root, pids = env.agent_tree()
    r, _ = env.panic()
    time.sleep(0.3)
    check(r.returncode == 0, "no panic.json: exit 0", r.stderr)
    check(all(alive(p) for p in pids), "no panic.json: nothing killed")
    check(env.log("systemctl") == [], "no panic.json: ydotool left alone", env.log("systemctl"))
    stamp, _ = env.stamp()
    check(stamp is not None and stamp["stopped"] == [], "no panic.json: the stamp is still written", stamp)
    notes = env.log("notify-send")
    check(len(notes) == 1 and notes[0][5] == "Nothing was running.", "no panic.json: the notification says so",
          notes)

    env.reset()
    env.write_config(config(root, start_ticks(root)), mode=0o666)
    r, _ = env.panic()
    time.sleep(0.3)
    check(r.returncode == 0 and all(alive(p) for p in pids), "a panic.json others can write is not used")
    check(env.log("systemctl") == [], "a panic.json others can write: ydotool left alone")

    env.reset()
    env.acp.mkdir(parents=True, mode=0o700)
    (env.acp / "panic.json").write_text("{not json")
    r, _ = env.panic()
    check(r.returncode == 0 and all(alive(p) for p in pids), "a panic.json that is not JSON: exit 0, nothing killed")
    kill_all(pids)

    r = subprocess.run([sys.executable, "-I", str(PANIC), "--extra"], env=env.env(), capture_output=True, text=True,
                       timeout=30)
    check(r.returncode == 2, "an argument: usage, exit 2")


def kill_all(pids):
    for p in pids:
        st = stat_fields(p)
        if not st or int(st[19]) != started.get(p):
            continue
        try:
            os.kill(p, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
    for p in spawned:
        if p.pid in pids:
            p.wait()


def main():
    t0 = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="agent-panic-") as tmp:
        env = Env(Path(tmp))
        try:
            real_shape(env)
            guards(env)
            hands(env)
            no_config(env)
        finally:
            # Only what this test started, by pid and start time
            kill_all(list(started))
            for p in spawned:
                p.wait()
    took = time.monotonic() - t0
    check(took < 15, "the whole test ran in under 15 s", took)
    if failures:
        print(f"\n{len(failures)} failed:")
        for f in failures:
            print(f"  - {f}")
        sys.exit(1)
    print("agent-panic tests: OK")


if __name__ == "__main__":
    main()
