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
- hands: the stop argv runs; `match` kills only our processes that are that program (a script of that name run by
  python3, or run by its own #! line), also one that ignores TERM (KILL after 2 s); a process that only holds the
  text in an argument (an editor or grep on a file of that name, a `sh -c` naming it, also as a path at the end of
  its script) stays; launch forms with option values (python3 -X utf8 x.py) and a package's entry script
  (<match>/main.py) are seen through; a table of argvs checks the match without starting anything; a `match` under 6
  characters is skipped;
- stopYdotool false -> systemctl not run;
- nothing running (no panic.json, a panic.json others can write, or rootPid 0 with no hands server's process) -> exit
  0 and nothing at all: nothing killed, no stop command, ydotool left alone, no stamp, no notification; rootPid 0
  with a hands server still up -> that server stopped, ydotool too, stamp and notification;
- a notify-send that hangs (the shell is the notification server) holds up neither the kill nor the stamp;
- the whole run stays under the script's 8 s.
"""
import importlib.util
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[3]
SCRIPTS = REPO / "dots/.config/quickshell/ii/scripts/caelestia4"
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
# Only the grandchild publishes readiness, after both setsid calls. Separate appends can put the newline first.
FAKE_RELAY = r'''
import os, signal, sys, time
signal.signal(signal.SIGTERM, signal.SIG_IGN)
relay = os.getpid()
if os.fork() == 0:
    os.setsid()
    child = os.getpid()
    if os.fork() == 0:
        os.setsid()
        with open(sys.argv[1], "w") as out:
            print(relay, child, os.getpid(), file=out)
# A failed startup can leave these detached processes unknown to the driver.
time.sleep(30)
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
        for name in ("systemctl", "systemd-run", "notify-send", "hands-stop", "ydotool", "voxtype"):
            p = self.bin / name
            p.write_text(STUB.format(py=sys.executable, name=name))
            p.chmod(0o755)
        self.acp = self.run / "caelestia4-temp" / "acp"
        self.n = 0

    def env(self):
        return {"HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.run), "LC_ALL": "C.UTF-8",
                **{f"XDG_{key}_HOME": str(self.home / key.lower()) for key in ("CONFIG", "DATA", "CACHE", "STATE")},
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

    def sleeper(self, *words, ignore_term=False, prog=None, shebang=False, opts=()):
        """A sleeper run as `python3 -I sleeper.py READY WORDS...`; with prog, as a script of that name (run by
        python3 -I, or by its own #! line with shebang); opts are more python options after -I"""
        self.n += 1
        ready = self.root / f"sleeper-{self.n}.up"
        env = dict(self.env(), IGNORE_TERM="1" if ignore_term else "0")
        script = self.root / "sleeper.py"
        if prog is not None:
            script = self.root / f"progs-{self.n}" / prog
            script.parent.mkdir(parents=True)
            script.write_text((f"#!{sys.executable} -I\n" if shebang else "") + SLEEPER)
            script.chmod(0o755)
        argv = [str(script)] if shebang else [sys.executable, "-I", *opts, str(script)]
        p = subprocess.Popen(argv + [str(ready), *words], env=env, stdin=subprocess.DEVNULL, start_new_session=True)
        spawned.append(p)
        if wait_file(ready) is None:
            raise RuntimeError("the sleeper did not start")
        started[p.pid] = start_ticks(p.pid)
        return p.pid

    def panic(self, path_first=None):
        env = self.env()
        if path_first:
            env["PATH"] = f"{path_first}:{env['PATH']}"
        t0 = time.monotonic()
        r = subprocess.run([sys.executable, "-I", str(PANIC)], env=env, cwd=str(self.root),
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


def stuck_notifier(env):
    print("the notification server stuck (the shell is the server, and it hangs)")
    env.reset()
    slow = env.root / "slowbin"
    slow.mkdir(exist_ok=True)
    (slow / "notify-send").write_text("#!/bin/sh\nexec sleep 30\n")
    (slow / "notify-send").chmod(0o755)
    root, pids = env.agent_tree()
    env.write_config(config(root, start_ticks(root)))
    holder = {}

    def run():
        holder["r"] = env.panic(path_first=slow)
    t = threading.Thread(target=run)
    t0 = time.monotonic()
    t.start()
    check(wait_gone(pids, 3), "the tree is gone within 3 s while notify-send hangs", [p for p in pids if alive(p)])
    stamp = None
    while stamp is None and time.monotonic() - t0 < 3:
        stamp, _ = env.stamp()
        time.sleep(0.05)
    check(stamp is not None and "agent" in stamp["stopped"], "the stamp is written before the notification",
          stamp)
    t.join(30)
    r, took = holder.get("r", (None, 99))
    check(r is not None and r.returncode == 0 and took < 8, "the run still ends in under 8 s", took)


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


def nothing_running(env):
    print("nothing running")
    env.reset()
    bystander = env.sleeper("--log", f"/tmp/quiet-server-{TAG}.log")
    env.write_config(config(hands=[{"name": "quiet", "stop": ["hands-stop", "stop"], "match": f"quiet-server-{TAG}"}],
                            ydotool=True))
    r, _ = env.panic()
    check(r.returncode == 0 and "nothing running" in r.stdout, "rootPid 0 and no hands server: exit 0", r.stdout)
    check(env.stamp() == (None, None), "no stamp", env.stamp())
    check(env.log("notify-send") == [], "no notification", env.log("notify-send"))
    check(not (env.acp.parent / "team").exists() and not env.log("systemd-run"), "no Review state or unit")
    check(env.log("systemctl") == [] and env.log("hands-stop") == [], "no ydotool stop, no hands stop command",
          (env.log("systemctl"), env.log("hands-stop")))
    check(alive(bystander), "a process that only names the server in an argument is not a server that runs")

    print("a hands server left without an agent")
    env.reset()
    server = env.sleeper(prog=f"quiet-server-{TAG}.py")
    env.write_config(config(hands=[{"name": "quiet", "stop": ["hands-stop", "stop"], "match": f"quiet-server-{TAG}"}],
                            ydotool=True))
    r, _ = env.panic()
    check(r.returncode == 0 and wait_gone([server], 1), "rootPid 0 but the server runs: it is stopped")
    check(env.log("hands-stop") == [["stop"]] and env.log("systemctl") == [["--user", "stop", "ydotool.service"]],
          "its stop command ran and ydotool was stopped", (env.log("hands-stop"), env.log("systemctl")))
    stamp, _ = env.stamp()
    check(stamp is not None and stamp["stopped"] == ["hands:quiet", "ydotool"], "the stamp says so", stamp)
    check(len(env.log("notify-send")) == 1, "one notification", env.log("notify-send"))
    check(alive(bystander), "the bystander still stays")
    kill_all([bystander])


def hands(env):
    print("hands servers")
    env.reset()
    target = env.sleeper("--server", prog=f"handsy-server-{TAG}.py")
    stubborn = env.sleeper("--stubborn", ignore_term=True, prog=f"handsy-server-{TAG}", shebang=True)
    bystander = env.sleeper("--server", prog=f"another-{TAG}")
    short = env.sleeper("--server", prog=SHORT, shebang=True)
    # What the old substring match also hit: an editor on a file of that name, a shell whose script names it
    editor = env.sleeper("--edit", f"/home/x/handsy-server-{TAG}.py")
    shell = subprocess.Popen(["sh", "-c", f"while :; do sleep 1; done; : handsy-server-{TAG}"], env=env.env(),
                             stdin=subprocess.DEVNULL, start_new_session=True)
    # A sh -c whose script ends in a path to a file of that name: the script text is never the program
    shell_path = subprocess.Popen(["sh", "-c", f"while :; do sleep 1; done; cat /x/handsy-server-{TAG}.py"],
                                  env=env.env(), stdin=subprocess.DEVNULL, start_new_session=True)
    # Launch forms the program match must see through: an option's value, a package folder's entry script
    with_value = env.sleeper("--server", prog=f"handsy-server-{TAG}.py", opts=("-X", "utf8", "-W", "ignore"))
    entry = env.sleeper("--server", prog=f"handsy-server-{TAG}/main.py", opts=("-u",))
    spawned.extend([shell, shell_path])
    time.sleep(0.2)
    started[shell.pid] = start_ticks(shell.pid)
    started[shell_path.pid] = start_ticks(shell_path.pid)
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
    check(alive(editor), "a process that only holds the match text in an argument stays")
    check(alive(shell.pid), "a sh -c whose script names the match stays")
    check(alive(shell_path.pid), "a sh -c whose script ends in a path to a file of that name stays")
    check(wait_gone([with_value], 1), "python3 -X utf8 -W ignore <match>.py is gone (option values skipped)")
    check(wait_gone([entry], 1), "python3 -u <match>/main.py is gone (a package's entry script)")
    check(env.log("systemctl") == [], "stopYdotool false: systemctl not run", env.log("systemctl"))
    stamp, _ = env.stamp()
    check(stamp is not None and stamp["stopped"] == ["hands:handsy"], "the stamp names the hands entry", stamp)
    notes = env.log("notify-send")
    check(len(notes) == 1 and notes[0][5] == "Stopped: 1 computer-use tool.", "the notification counts it", notes)
    check(took < 8, "the run took under 8 s", took)
    kill_all([bystander, short, editor, shell.pid, shell_path.pid])


MATCH_YES = [
    ["hypruse"], ["/usr/bin/hypruse"], ["python3", "-X", "utf8", "/d/hypruse.py"],
    ["python3", "-u", "/d/hypruse/main.py"],
    ["python3", "-W", "ignore", "/h/hypruse.py"], ["python3", "-Im", "hypruse"], ["python3", "-m", "hypruse.server"],
    ["uv", "run", "--directory", "/h/src/x", "hypruse"], ["uv", "run", "--with", "mcp", "hypruse"],
    ["uvx", "--python", "3.12", "hypruse"], ["uvx", "--from", "hypruse-mcp", "hypruse"], ["npx", "-y", "hypruse@1.2"],
    ["timeout", "-k", "5", "365d", "hypruse"], ["env", "A=1", "hypruse"], ["node", "--require", "x", "/a/hypruse.js"],
    ["node", "/opt/hypruse/dist/index.js"], ["sh", "-c", "exec python3 /x/hypruse.py --a"],
    ["bash", "-ec", "FOO=1 exec -a x hypruse"],
]
MATCH_NO = [
    ["sh", "-c", "sleep 30; cat /x/hypruse.py"], ["sh", "-c", "grep x /h/hypruse"],
    ["bash", "-c", "tail -f ~/l/hypruse"],
    ["bash", "-c", "x=$(hypruse)"], ["python3", "-c", "'/a/hypruse.py'"], ["node", "-e", "1", "/a/hypruse.js"],
    ["vim", "/a/hypruse.py"], ["python3", "-I", "sleeper.py", "--edit", "/h/hypruse.py"], ["grep", "hypruse"],
    ["python3", "-m", "pip", "install", "hypruse"], ["python3", "/x/hypruse/notes.py"], ["vim", "/x/hypruse/main.py"],
]


def match_table():
    print("the program match, as a table")
    spec = importlib.util.spec_from_file_location("agent_panic", PANIC)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    for argv in MATCH_YES:
        check(mod.is_program(argv, "hypruse"), f"is the program: {' '.join(argv)}", mod.program(argv))
    for argv in MATCH_NO:
        check(not mod.is_program(argv, "hypruse"), f"is not the program: {' '.join(argv)}", mod.program(argv))


def no_config(env):
    print("no usable panic.json")
    env.reset()
    root, pids = env.agent_tree()
    r, _ = env.panic()
    time.sleep(0.3)
    check(r.returncode == 0, "no panic.json: exit 0", r.stderr)
    check(all(alive(p) for p in pids), "no panic.json: nothing killed")
    check(env.log("systemctl") == [], "no panic.json: ydotool left alone", env.log("systemctl"))
    check(env.stamp() == (None, None), "no panic.json: no stamp", env.stamp())
    check(env.log("notify-send") == [], "no panic.json: no notification", env.log("notify-send"))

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
            p.wait(timeout=2)


def builtins(env):
    env.reset()
    spec = importlib.util.spec_from_file_location("agent_panic", PANIC)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    other = env.sleeper(str(PANIC), "--builtin", str(env.acp))
    for kind, delay in (("request", "2"), ("command", "3")):
        if kind == "command":
            env.write_config(config())  # a stale ACP record must not mask Built-in
        intent = ["timeout", "--kill-after=" + delay, "365d", "python3", "-I", "-S", str(PANIC),
                  "--builtin", str(env.acp), kind, mod.generation(env.acp)]
        pidfile = env.root / (kind + ".pids")
        proc = subprocess.Popen(intent + [sys.executable, "-I", str(env.relay), str(pidfile)], env=env.env())
        spawned.append(proc)
        pids = [proc.pid] + list(map(int, wait_file(pidfile).split()))
        started.update({q: start_ticks(q) for q in pids})
        check(mod.builtin_kind(proc.pid, started[proc.pid] + 1, str(env.acp), True) is None,
              "a reused " + kind + " PID is ignored")
        check(mod.builtin_kind(proc.pid, started[proc.pid], str(env.acp), True) is None,
              "an earlier helper leaves a fresh " + kind + " alone")
        r, _ = env.panic()
        stamp, _ = env.stamp()
        check(r.returncode == 0 and wait_gone(pids, 1), kind + " and detached descendants stopped", r.stdout)
        check(stamp and stamp["stopped"] == ["builtin-" + kind], kind + " reported without an agent", stamp)
        check(alive(other) and not env.log("systemctl"), "unrelated process and ydotool left alone")
        marker = env.root / (kind + ".late")
        late = subprocess.run(intent + ["touch", str(marker)], env=env.env(), timeout=3)
        check(late.returncode == 125 and not marker.exists(), "stale " + kind + " launch cancelled")
        kill_all(pids)
        proc.wait(timeout=2)
        intent[-1] = mod.generation(env.acp)
        check(subprocess.run(intent + ["true"], env=env.env(), timeout=3).returncode == 0,
              "fresh " + kind + " allowed")
        check("nothing running" in env.panic()[0].stdout, "finished " + kind + " leaves no live intent")


def group_writable_parent(env):
    print("Single panic under a shell-created parent with umask 002")
    env.reset()
    root, pids = env.agent_tree()
    env.write_config(config(root, start_ticks(root), ydotool=False))
    env.acp.parent.chmod(0o775)
    r, _ = env.panic()
    stamp, mode = env.stamp()
    check(r.returncode == 0 and wait_gone(pids, 1), "panic stops the ACP tree under a 0775 parent", r.stderr)
    check(env.acp.parent.stat().st_mode & 0o777 == 0o755, "only the parent's group write bit is removed")
    check(mode == 0o600 and stamp["builtinRotated"] and stamp["stopped"] == ["agent"]
          and (env.acp / "builtin.epoch").is_file(), "rotation and the private ACP stamp still work", stamp)


def failed_rotation(env):
    env.reset()
    root, pids = env.agent_tree()
    env.write_config(config(root, start_ticks(root), ydotool=False))
    (env.acp / "builtin.epoch").mkdir()  # cannot replace a directory
    r, _ = env.panic()
    check(r.returncode == 1 and "cannot revoke" in r.stderr, "failed revocation is reported")
    check(wait_gone(pids, 1), "ACP cleanup still runs if generation cannot be written")


def review_results(env):
    print("Review results alone and alongside ACP and Built-in")
    # The full helper and its trees have their own suite. Here control the
    # sibling's response and verify the deadline, token and output boundary.
    helper = PANIC.with_name("team-workers.py")
    helper.write_text("""
import json, os, sys, time
from pathlib import Path
cmd, deadline, epoch = sys.argv[1:]
assert sys.flags.isolated and cmd == 'panic' and 0 < float(deadline) - time.monotonic() < 7
acp = Path(os.environ['XDG_RUNTIME_DIR']) / 'caelestia4-temp/acp'
assert epoch == (acp / 'builtin.epoch').read_text()
ok = not (acp / 'panic.json').exists()
print(json.dumps(dict(count=2, ok=ok, diagnostic='PRIVATE_MARKER')))
sys.exit(0 if ok else 1)
""")
    env.reset()
    r, took = env.panic()
    stamp, _ = env.stamp()
    check(r.returncode == 0 and took < 8 and stamp and stamp.get("team") == "stopped"
          and stamp["teamCount"] == 2 and stamp["stopped"] == [], "Review alone with no ACP config", stamp)
    check(not env.log("systemctl") and not env.log("hands-stop"), "Review alone leaves hands and ydotool alone")
    check("PRIVATE_MARKER" not in str((stamp, r.stdout, r.stderr, env.log("notify-send"))), "fixed labels only")

    env.reset()
    root, pids = env.agent_tree()
    env.write_config(config(root, start_ticks(root), hands=[{"name": "mixed", "stop": ["hands-stop"]}]))
    pidfile = env.root / "mixed.pids"
    proc = subprocess.Popen(["timeout", "--kill-after=2", "365d", "python3", "-I", "-S", str(PANIC),
                             "--builtin", str(env.acp), "request", "initial", sys.executable, "-I",
                             str(env.relay), str(pidfile)], env=env.env())
    spawned.append(proc)
    pids += [proc.pid] + list(map(int, wait_file(pidfile).split()))
    started.update({q: start_ticks(q) for q in pids})
    r, took = env.panic()
    stamp, _ = env.stamp()
    check(r.returncode == 1 and took < 8 and stamp and stamp.get("team") == "unconfirmed"
          and stamp["stopped"] == ["builtin-request", "agent", "hands:mixed", "ydotool"],
          "unverified Review cannot bypass Single cleanup", stamp)
    check(wait_gone(pids, 1), "both Single trees gone")
    check(env.log("notify-send")[0][4] == "Stop unconfirmed", "notification reports uncertainty")


def main():
    global PANIC
    os.umask(0o077)
    t0 = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="agent-panic-") as tmp, ThreadPoolExecutor(1) as beside:
        env = Env(Path(tmp) / "main")
        PANIC = env.root / "agent-panic.py"
        for script in (PANIC.name, "team-workers.py"):
            shutil.copyfile(SCRIPTS / script, env.root / script)
        try:
            builtins(env)
            group_writable_parent(env)
            failed_rotation(env)
            match_table()
            # Two seconds of waiting for a notifier that hangs, in a home of its own while the others run
            stuck = beside.submit(stuck_notifier, Env(Path(tmp) / "stuck"))
            real_shape(env)
            guards(env)
            nothing_running(env)
            hands(env)
            no_config(env)
            review_results(env)
            stuck.result()
        finally:
            # Only what this test started, by pid and start time
            kill_all(list(started))
            for p in spawned:
                # A direct child can fail to report readiness before it enters started.
                if p.poll() is None:
                    p.kill()
                p.wait(timeout=2)
    took = time.monotonic() - t0
    print(f"the whole test took {took:.1f} s")  # not a check: on a busy machine it takes longer than on an idle one
    if failures:
        print(f"\n{len(failures)} failed:")
        for f in failures:
            print(f"  - {f}")
        sys.exit(1)
    print("agent-panic tests: OK")


if __name__ == "__main__":
    main()
