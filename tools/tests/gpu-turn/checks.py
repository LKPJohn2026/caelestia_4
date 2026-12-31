#!/usr/bin/env python3
"""caelestia4: the checks of gpu-turn (scripts/caelestia4/gpu-turn.py) and its launcher; started by run.sh.

Each function below named case_... is one group, with a home, a runtime folder and stand-ins of its own, and they run
side by side. The launcher is started as Steam or a terminal would start it. This process plays the other holder of the
card (it takes the real lock and writes holder.json) and the watcher (it writes state.json).
"""
import concurrent.futures
import contextlib
import fcntl
import http.server
import importlib.util
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import traceback
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
SCRIPTS = REPO / "dots/.config/quickshell/ii/scripts/caelestia4"
LAUNCHER = REPO / "dots-extra/gpu-turn/gpu-turn"
LONG = 40  # seconds at most for anything that should happen (a full machine is slow)

# notify-send: writes down what it was asked, then waits for the file "answer" (a button's name, "closed" or "broken")
NOTIFY = r'''#!/usr/bin/python3 -I
import json, os, signal, sys, time
folder = os.environ["NOTES"]
n = len([f for f in os.listdir(folder) if f.endswith(".json")]) + 1
def closed(*_):
    open(f"{folder}/{n}.closed", "w").close()
    os._exit(0)
signal.signal(signal.SIGINT, closed)
with open(f"{folder}/new", "w") as f:
    json.dump({"args": sys.argv[1:], "ld": [k for k in os.environ if k.startswith("LD_")], "locale": os.environ.get("LC_ALL")}, f)
os.rename(f"{folder}/new", f"{folder}/{n}.json")
while True:
    try:
        answer = open(f"{folder}/{n}.answer").read()
    except OSError:
        time.sleep(0.02)
        continue
    if answer == "broken":
        sys.exit(1)
    if answer != "closed":
        print(answer)
    sys.exit(0)
'''


def started(pid):
    return int(Path(f"/proc/{pid}/stat").read_bytes().rpartition(b")")[2].split()[19])


def runs(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_bytes().rpartition(b")")[2].split()[0] not in (b"Z", b"X")
    except OSError:
        return False


class Failed(Exception):
    pass


class Case:
    def __init__(self, name):
        self.name, self.lines, self.fails, self.children = name, [], 0, []
        self.dir = Path(tempfile.mkdtemp(prefix="gpu-turn."))
        self.home, self.run_dir, self.notes, self.bin = (self.dir / d for d in ("home", "run", "notes", "bin"))
        for d in (self.home, self.run_dir, self.notes, self.bin):
            d.mkdir()
        self.D = self.run_dir / "caelestia4/gpu-turn"
        self.scripts = self.home / ".config/quickshell/ii/scripts/caelestia4"
        self.scripts.mkdir(parents=True)
        for f in ("gpu-turn.py", "tr.py"):
            shutil.copy(SCRIPTS / f, self.scripts)
        (self.bin / "notify-send").write_text(NOTIFY)
        (self.bin / "notify-send").chmod(0o755)
        self.env = {"HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.run_dir), "PATH": f"{self.bin}:/usr/bin:/bin",
                    "NOTES": str(self.notes), "LANG": "C.UTF-8"}
        self.switch(True)

    def check(self, good, what, more=""):
        self.lines.append(f"ok: {what}" if good else f"FAIL: {what}{f' ({more})' if more != '' else ''}")
        self.fails += not good

    def until(self, test, what, limit=LONG):
        end = time.monotonic() + limit
        while time.monotonic() < end:
            got = test()
            if got:
                return got
            time.sleep(0.02)
        raise Failed(f"never: {what}")

    # -- the settings and the other side
    def switch(self, value):
        folder = self.home / ".config/illogical-impulse"
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "new").write_text(json.dumps({"caelestia": {"games": {"oneHeavyApp": value}}}))
        (folder / "new").rename(folder / "config.json")

    def half_a_config(self):
        """As a reader finds it while the shell, settings.py or nexus-profile.sh writes over it"""
        (self.home / ".config/illogical-impulse/config.json").write_text('{"caelestia": {"ga')

    def put(self, name, data):
        self.D.mkdir(parents=True, exist_ok=True)
        new = self.D / f"test.{threading.get_ident()}"  # (the watcher's thread writes too)
        new.write_text(json.dumps(data))
        new.rename(self.D / name)

    def get(self, name):
        try:
            return json.loads((self.D / name).read_text())
        except OSError:
            return None

    @contextlib.contextmanager
    def held(self, name="Blender", server=None, kind="ai"):
        """Somebody else has the card (this process)"""
        self.D.mkdir(parents=True, exist_ok=True)
        with open(self.D / "turn.lock", "a") as f:
            fcntl.flock(f, fcntl.LOCK_EX)  # (waits when a run has it for a moment)
            self.put("holder.json", {"v": 1, "pid": os.getpid(), "start": started(os.getpid()), "name": name, "kind": kind,
                                     "by": "watch", "server": server, "since": int(time.time())})
            yield

    def lock_free(self):
        with open(self.D / "turn.lock", "a") as f:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return True
            except BlockingIOError:
                return False

    @contextlib.contextmanager
    def watcher(self, *heavy):
        """state.json, new four times a second. What it lists can be changed: the list it gives"""
        jobs, stop = list(heavy), threading.Event()

        def look():
            while not stop.is_set():
                self.put("state.json", {"v": 1, "at": time.time(), "holder": None, "heavy": list(jobs), "waiting": [],
                                        "ollama": "open", "fans": {"state": "off", "gpu": [0, 2], "board": [0, 0], "why": ""}})
                stop.wait(0.25)
        thread = threading.Thread(target=look)
        thread.start()
        try:
            yield jobs
        finally:
            stop.set()
            thread.join()

    # -- gpu-turn
    def start(self, *args, env=None, launcher=LAUNCHER, before=(), **options):
        out = tempfile.TemporaryFile(dir=self.dir)
        err = tempfile.TemporaryFile(dir=self.dir)
        p = subprocess.Popen([*before, str(launcher), *args], env={**self.env, **(env or {})}, stdin=subprocess.DEVNULL, stdout=out,
                             stderr=err, cwd=self.dir, **options)
        p.out, p.err = out, err
        self.children.append(p)
        return p

    def end(self, p, limit=LONG):
        """(exit code, stdout, stderr)"""
        try:
            code = p.wait(limit)
        except subprocess.TimeoutExpired:
            raise Failed(f"it doesn't end: {p.args}") from None
        return code, self.text(p.out), self.text(p.err)

    @staticmethod
    def text(f):
        return os.pread(f.fileno(), 1 << 20, 0).decode("utf-8", "replace")

    def turn(self, *args, **options):
        return self.end(self.start(*args, **options))

    def program(self, name="cmd", body=""):
        """A CMD that writes down that it started, and runs until the file NAME.go is there"""
        path = self.dir / name
        path.write_text(f"#!/bin/sh\necho $$ >>'{path}.pid'\n{body or f'while [ ! -e {path}.go ]; do sleep 0.02; done'}\n")
        path.chmod(0o755)
        return str(path)

    def pid(self, name="cmd"):
        def pids():
            with contextlib.suppress(OSError):
                return (self.dir / f"{name}.pid").read_text().split()
        return int(self.until(pids, f"{name} starts")[-1])

    def times(self, name="cmd"):
        with contextlib.suppress(OSError):
            return len((self.dir / f"{name}.pid").read_text().split())
        return 0

    def let_end(self, name="cmd"):
        (self.dir / f"{name}.go").touch()

    def stub(self, change):
        """gpu-turn.py (as g) with something changed in it, as a program for Python"""
        path = self.dir / "stub.py"
        path.write_text(f"""import importlib.util, sys
spec = importlib.util.spec_from_file_location("g", {str(SCRIPTS / 'gpu-turn.py')!r})
g = importlib.util.module_from_spec(spec); sys.dont_write_bytecode = True; spec.loader.exec_module(g)
{change}
sys.exit(g.main(sys.argv[1:]))
""")
        return str(path)

    # -- the notices
    def notice(self, n=1):
        """The Nth: its title, text and buttons"""
        path = self.notes / f"{n}.json"
        self.until(path.exists, f"notice {n}")
        note = json.loads(path.read_text())
        args = note["args"]
        dash = args.index("--")
        note["title"], note["body"] = args[dash + 1:]
        note["buttons"] = [args[i + 1] for i in range(dash) if args[i] == "-A"]
        return note

    def notices(self):
        return len(list(self.notes.glob("*.json")))

    def answer(self, what, n=1):
        (self.notes / "tmp").write_text(what)
        (self.notes / "tmp").rename(self.notes / f"{n}.answer")

    def clean(self):
        """Whether nothing of a run is left, but the lock's file"""
        left = [f.name for f in self.D.iterdir() if f.name not in ("turn.lock", "state.json") and not f.name.startswith("test.")]
        return not left and self.lock_free()

    def clean_but(self, name):
        (self.D / name).unlink(missing_ok=True)
        return self.clean()

    def close(self):
        for p in self.children:
            if p.poll() is None:
                p.kill()
                p.wait()
        for f in self.dir.glob("*.pid"):
            for pid in f.read_text().split():
                with contextlib.suppress(OSError):
                    os.kill(int(pid), signal.SIGKILL)
        shutil.rmtree(self.dir, ignore_errors=True)


# ---- Having the turn

def case_turn(c):
    p = c.start("run", "--name", "My job", "--kind", "ai", "--", c.program())
    pid = c.pid()
    holder, entry = c.get("holder.json"), c.get(f"run-{p.pid}.json")
    c.check(holder and {k: holder[k] for k in ("v", "pid", "start", "name", "kind", "by", "server")} == {
        "v": 1, "pid": p.pid, "start": started(p.pid), "name": "My job", "kind": "ai", "by": "run", "server": None}
        and abs(holder["since"] - time.time()) < LONG, "holder.json says who has the turn", holder)
    c.check(entry and {k: entry[k] for k in ("v", "pid", "start", "name", "kind", "state")} == {
        "v": 1, "pid": p.pid, "start": started(p.pid), "name": "My job", "kind": "ai", "state": "running"}, "and run-PID.json", entry)
    c.check((c.D.stat().st_mode & 0o777) == 0o700, "its folder is for this account only")
    environ = Path(f"/proc/{pid}/environ").read_bytes().split(b"\0")
    c.check(f"C4_GPU_TURN={p.pid}".encode() in environ, "CMD knows whose turn it runs in")
    c.check(not c.lock_free(), "the lock is held while CMD runs")
    code, out, err = c.turn("run", "--no-wait", "--", c.program("other"))
    c.check((code, out, err) == (75, "", "Not started: My job is using the graphics card.\n"), "--no-wait: one line and exit 75", (code, err))
    c.check(c.times("other") == 0, "and nothing starts")
    c.let_end()
    code, out, err = c.end(p)
    c.check((code, out, err) == (0, "", ""), "a run that didn't wait says nothing", (code, out, err))
    c.check(c.clean(), "afterwards the turn is free and no file is left")


def case_two_at_once(c):
    wrong = []
    for i in range(50):
        cmd = c.program(f"p{i}")
        pair = [c.start("run", "--no-wait", "--", cmd) for _ in range(2)]
        c.until(lambda: any(p.poll() is not None for p in pair), "one of two gives up")
        c.pid(f"p{i}")
        c.let_end(f"p{i}")
        codes = sorted(c.end(p)[0] for p in pair)
        if codes != [0, 75] or c.times(f"p{i}") != 1:
            wrong.append((i, codes, c.times(f"p{i}")))
    c.check(not wrong, "50 rounds of two starts at once: exactly one gets the turn", wrong[:3])


def case_short_look(c):
    # status and the watcher hold the lock for an instant when they look: a free card must not count as taken for that
    stub = c.stub("""real, busy = g.take_lock, [1, 1]
g.take_lock = lambda *name: None if busy and busy.pop() else real(*name)""")
    code, out, err = c.turn("-I", stub, "run", "--no-wait", "--", "echo", "started", launcher="/usr/bin/python3")
    c.check((code, out, err) == (0, "started\n", ""), "a lock that is busy for two of three tries isn't a taken card", (code, out, err))


def case_queue(c):
    cmd = c.dir / "alone"
    cmd.write_text(f"#!/bin/sh\nmkdir '{c.dir}/inside' || echo overlap >>'{c.dir}/log'\nsleep 0.3\nrmdir '{c.dir}/inside'\necho done >>'{c.dir}/log'\n")
    cmd.chmod(0o755)
    with c.watcher():
        codes = [c.end(p)[0] for p in [c.start("run", "--", str(cmd)) for _ in range(4)]]
    c.check(codes == [0] * 4 and (c.dir / "log").read_text() == "done\n" * 4, "four that wait run one after another", codes)


def case_killed(c):
    first = c.start("run", "--name", "First", "--", c.program("one"))
    one = c.pid("one")
    with c.watcher():
        second = c.start("run", "--", c.program("two"))
        c.until(lambda: "Waiting" in c.text(second.err), "the second waits")
        first.kill()
        c.pid("two")
        c.check(runs(one), "kill -9 of the holder: the next one starts, and the killed one's CMD lives on")
        c.let_end("two")
        c.check(c.end(second)[0] == 0, "the second ends as always")
    # What the first one's CMD starts through gpu-turn must not wait for itself, now that the watcher has the turn for it
    with c.held("First"):
        code = c.turn("run", "--no-wait", "--", "true", env={"C4_GPU_TURN": str(first.pid)})[0]
        c.check(code == 0, "a nested call below a killed run starts at once", code)


def case_daemon(c):
    pid_file = c.dir / "daemon.pid"
    code = c.turn("run", "--", "sh", "-c", f"sleep 300 & echo $! >'{pid_file}'")[0]
    c.check(code == 0 and runs(int(pid_file.read_text())), "CMD ends and leaves a program in the background")
    c.check(c.clean(), "the turn ends all the same")


def case_codes_and_signals(c):
    c.check(c.turn("run", "--", "sh", "-c", "exit 7")[0] == 7, "CMD's exit code is passed on")
    c.check(c.turn("run", "--", "sh", "-c", "kill -9 $$")[0] == 137, "one killed by a signal gives 128 + its number")
    for number in (signal.SIGTERM, signal.SIGHUP):
        n = number.name
        p = c.start("run", "--", c.program(n, f"trap 'exit 9' {n[3:]}; touch '{c.dir}/{n}.set'; while :; do sleep 0.02; done"))
        c.until((c.dir / f"{n}.set").exists, "its trap")
        p.send_signal(number)
        c.check(c.end(p)[0] == 9, f"{n} reaches CMD")
        p = c.start("run", "--", c.program(n + "2"))
        pid = c.pid(n + "2")
        p.send_signal(number)
        c.check(c.end(p)[0] == 128 + number and not runs(pid), f"and its end by {n} is told", p.returncode)
    p = c.start("run", "--", c.program("int"))
    c.pid("int")
    for number in (signal.SIGINT, signal.SIGQUIT):
        p.send_signal(number)
    time.sleep(0.3)
    c.check(p.poll() is None and not c.lock_free(), "SIGINT and SIGQUIT don't end the run while CMD lives")
    c.let_end("int")
    c.check(c.end(p)[0] == 0, "it still gives CMD's exit code")
    p = c.start("run", "--", c.program("group"), start_new_session=True)
    c.pid("group")
    os.killpg(p.pid, signal.SIGINT)
    c.check(c.end(p)[0] == 130, "Ctrl+C in a terminal ends CMD, and the run with it", p.returncode)
    ignore = ("/usr/bin/python3", "-I", "-c", "import os,signal,sys; signal.signal(signal.SIGCHLD, signal.SIG_IGN); os.execv(sys.argv[1], sys.argv[1:])")
    c.check(c.turn("run", "--", "sh", "-c", "exit 7", before=ignore)[0] == 7, "the exit code is right when SIGCHLD was ignored")
    c.check(c.clean(), "nothing is left")


def case_same_world(c):
    """CMD gets what it would get without gpu-turn: environment, signals, open files, folder"""
    probe = c.dir / "probe.py"
    probe.write_text("import json,os\nenv=open('/proc/self/environ').read().split('\\0')\n"
                     "fds=sorted(int(f) for f in os.listdir('/proc/self/fd') if os.path.exists('/proc/self/fd/'+f))\n"
                     "print(json.dumps([sorted(e for e in env if e and not e.startswith(('C4_GPU_TURN=','_=','SHLVL=','PWD=','OLDPWD='))),"
                     "fds,os.getcwd()]))\n")
    keep = os.open(probe, os.O_RDONLY)
    # nohup's SIGHUP and a background job's SIGINT are ignored; the C locale, to which Python adds a variable
    before = ("/usr/bin/python3", "-I", "-c", "import os,signal,sys; [signal.signal(s, signal.SIG_IGN) for s in (signal.SIGHUP, signal.SIGINT)]; "
              "[signal.signal(s, signal.SIG_DFL) for s in (signal.SIGPIPE, signal.SIGXFSZ)]; os.environ.pop('LC_CTYPE', None); os.execv(sys.argv[1], sys.argv[1:])")
    # (the first set of libraries is Steam's: CMD still needs it, our helpers don't)
    env = {"LD_LIBRARY_PATH": "/nowhere", "ODD": "a b\nc"}
    # (the signals are read by a program that isn't Python, which changes some for itself. Not 32 and 33: they are the C
    # library's own, and its posix_spawn ignores them where the kernel has no clone3 or a container forbids it, as on GitHub)
    command = ("/bin/sh", "-c", "while read -r name value _; do case $name in SigIgn:) echo $name $((0x$value & ~0x180000000));; "
               f"SigBlk:|Umask:) echo $name $value;; esac; done </proc/self/status; exec /usr/bin/python3 -I '{probe}'")
    c.env.pop("LANG")
    plain = c.end(c.start(*command[1:], launcher=command[0], before=before, env=env, pass_fds=[keep]))[1]
    for on in (True, False):
        c.switch(on)
        code, out, err = c.turn("run", "--", *command, before=before, env=env, pass_fds=[keep])
        c.check(code == 0 and out == plain and str(keep) in plain, f"CMD starts in the same world as without gpu-turn ({'with a turn' if on else 'switch off'})",
                f"{plain} / {out} / {err}")
    os.close(keep)


def case_odd_commands(c):
    script = c.dir / "no-first-line"
    script.write_text("echo script $1\n")
    for on in (True, False):
        c.switch(on)
        how = "with a turn" if on else "switch off"
        script.chmod(0o755)
        code, out, _ = c.turn("run", "--", str(script), "a b")
        c.check((code, out) == (0, "script a b\n"), f"a script without a #! line starts ({how})", (code, out))
        code, _, err = c.turn("run", "--", "no-such-program")
        c.check(code == 127 and err == "gpu-turn: no-such-program: No such file or directory\n", f"a missing CMD: 127 ({how})", (code, err))
        script.chmod(0o644)
        code, _, err = c.turn("run", "--", str(script))
        c.check(code == 126 and "Permission denied" in err and err.count("\n") == 1, f"one that isn't a program: 126 ({how})", (code, err))
    c.check(c.clean(), "nothing is left")
    c.switch(True)
    code, out, err = c.turn("run", "--knd", "--kind=toy", "--", "echo", "started")
    c.check((code, out) == (0, "started\n") and "--knd" in err and "toy" in err, "a mistyped option is told and starts CMD all the same", (code, out, err))
    for args in ((), ("run",), ("run", "--"), ("run", "--name"), ("nonsense",)):
        code, _, err = c.turn(*args)
        c.check(code == 2 and "gpu-turn run [--name N]" in err, f"{' '.join(args) or 'no word'}: how to use it, exit 2", (code, err))


# ---- Off, and our own errors

def case_off(c):
    config = c.home / ".config/illogical-impulse/config.json"
    with c.held():
        for what, text in (("off", '{"caelestia": {"games": {"oneHeavyApp": false}}}'), ("not in the file", "{}"), ("a broken file", '{"caelestia": {"ga'),
                           ("text and not true", '{"caelestia": {"games": {"oneHeavyApp": "true"}}}'), ("a file of another shape", "[1]"), ("no file", None)):
            config.write_text(text) if text is not None else config.unlink()
            code, out, err = c.turn("run", "--no-wait", "--", "echo", "started")
            c.check((code, out, err) == (0, "started\n", ""), f"switch {what}: CMD starts at once, without a word", (code, out, err))
        c.check(c.lock_free() is False and not list(c.D.glob("run-*")), "and leaves the turn and the folder alone")
    c.switch(True)
    with c.held():
        p = c.start("run", "--kind", "game", "--", c.program())
        c.notice()
        time.sleep(2.5)  # (not only at the first look at the switch)
        c.switch(False)
        c.pid()
        c.check(True, "switched off while it waits: it starts")
        c.until((c.notes / "1.closed").exists, "its notice closes")
        c.check(not list(c.D.glob("run-*")), "and nobody is waiting any more")
        c.let_end()
        c.check(c.end(p)[0] == 0, "with CMD's exit code")


def case_config_being_written(c):
    with c.held():
        p = c.start("run", "--kind", "game", "--", c.program())
        c.notice()
        for _ in range(3):  # (a look at the switch every 2 s: each time one or two meet it, never three in a row)
            c.half_a_config()
            time.sleep(2.5)
            c.switch(True)
            time.sleep(2.5)
        c.check(c.times() == 0 and p.poll() is None, "a config that can't be read for a moment doesn't end the wait, three times over")
        c.half_a_config()
        c.pid()
        c.check(True, "one that stays broken means off: it starts")
        c.let_end()
        c.end(p)
        # At the start: the first of three quick looks meets it
        stub = c.stub("""
real, first = g.json.load, [1]
def load(f):
    if first and f.name.endswith("config.json") and first.pop():
        raise ValueError("half a file")
    return real(f)
g.json.load = load
""")
        c.switch(True)
        code = c.turn("-I", stub, "run", "--no-wait", "--", "true", launcher="/usr/bin/python3")[0]
        c.check(code == 75, "nor does one at the start mean off", code)


def case_own_errors(c):
    line = r"Turn-taking doesn't work right now: starting anyway\. \(\w+: .*\)\n"
    (c.dir / "file").touch()

    def lock_is_a_folder():
        shutil.rmtree(c.D, ignore_errors=True)
        (c.D / "turn.lock").mkdir(parents=True)

    def holder_is_a_folder():
        shutil.rmtree(c.D)
        (c.D / "holder.json/x").mkdir(parents=True)

    def folder_not_writable():
        shutil.rmtree(c.D)
        c.D.mkdir()
        c.D.chmod(0o500)

    for what, prepare, env in (("no runtime folder", None, {"XDG_RUNTIME_DIR": str(c.dir / "file")}), ("the lock can't be opened", lock_is_a_folder, {}),
                               ("holder.json can't be written", holder_is_a_folder, {}), ("a folder it can't write in", folder_not_writable, {})):
        if prepare:
            prepare()
        if what.startswith("a folder") and os.access(c.D, os.W_OK):
            continue  # (root writes everywhere)
        name = what.replace(" ", "-").replace("'", "")
        code, out, err = c.turn("run", "--", c.program(name, "echo started; exit 4"), env=env)
        c.check((code, out) == (4, "started\n") and c.times(name) == 1 and re.fullmatch(line, err), f"{what}: one line, and CMD starts, once", (code, out, err))
    c.D.chmod(0o700)
    code, out, err = c.turn("-I", c.stub("g.take_lock = lambda *_: sys.exit(3)"), "run", "--", "echo", "started", launcher="/usr/bin/python3")
    c.check((code, out) == (0, "started\n") and re.fullmatch(line, err), "something in it that ends the program: CMD starts all the same", (code, out, err))
    # In the middle of a wait, with a notice on the screen
    shutil.rmtree(c.D)
    with c.held():
        c.start("run", "--kind", "game", "--", c.program())
        c.notice()
        (c.D / "turn.lock").rename(c.D / "old")
        (c.D / "turn.lock").mkdir()
        pid = c.pid()
        c.check((c.notes / "1.closed").exists() and not list(c.D.glob("run-*")) and c.times() == 1, "an error while it waits: CMD starts, the notice closes")
        c.check(Path(f"/proc/{pid}/environ").read_bytes().count(b"C4_GPU_TURN") == 0, "and it isn't told that it has a turn")


def case_launcher(c):
    script = c.scripts / "gpu-turn.py"
    whole = script.read_text()
    words = ["a  b", "*", "$x", "", "--", "-n"]
    show = ("/usr/bin/python3", "-I", "-c", "import sys; print(sys.argv[1:]); sys.exit(6)")

    def tried(what, launcher=LAUNCHER):
        for options in (("--name", "N", "--kind=game", "--no-wait", "--"), ("--",), ()):
            code, out, err = c.turn("run", *options, *show, *words, launcher=launcher)
            if (code, out, err) != (6, f"{words}\n", "Turn-taking doesn't work right now: starting anyway.\n"):
                return c.check(False, f"{what}: the launcher starts CMD", (options, code, out, err))
        c.check(True, f"{what}: the launcher starts CMD, with its words as they are")

    for what, text in (("a script cut in half", whole[:len(whole) // 2]), ("one without its last lines", whole[:whole.index("if __name__")]),
                       ("an empty script", ""), ("a mistake in the script", "raise SystemExit(3)\n" + whole)):
        script.write_text(text)
        tried(what)
    script.unlink()
    tried("no script")
    code, _, err = c.turn("status")
    c.check(code == 2 and "gpu-turn.py doesn't run" in err, "status without the script: exit 2 (unknown)", (code, err))
    c.check(c.turn("run", "--name")[0] == 2, "no CMD: exit 2")
    script.write_text(whole)
    copy = c.dir / "launcher"
    copy.write_text(LAUNCHER.read_text().replace("/usr/bin/python3", "/usr/bin/no-python3"))
    copy.chmod(0o755)
    tried("no Python", copy)
    c.check(os.access(LAUNCHER, os.X_OK), "the launcher is a program")


# ---- Waiting

def case_notice(c):
    with c.watcher(), c.held("Half-Life _2_ & Co"):
        p = c.start("run", "--kind", "game", "--name", "Portal", "--", c.program(), env={"LD_LIBRARY_PATH": "/nowhere", "LD_PRELOAD": "libm.so.6"})
        note = c.notice()
        c.check(note["title"] == "Portal is waiting", "the notice's title names the game", note["title"])
        c.check(note["body"] == "Half-Life _2_ & Co is using the graphics card. The game starts by itself when that ends.", "its text names what runs", note["body"])
        c.check(note["buttons"] == ["start=Start now", "skip=Don't start"], "two buttons when a program has the card", note["buttons"])
        a = note["args"]
        c.check(a[a.index("-a") + 1] == "Shell" and int(a[a.index("-t") + 1]) > 20 * 86400 * 1000,
                "it is the shell's and stays (the shell takes 0 as its usual 5 s: tools/tests/gpu-turn-notice)", a)
        c.check("boolean:x-caelestia4-plain:true" in a, "its text is shown as it is, without Markdown")
        c.check(note["ld"] == [] and note["locale"] == "C.UTF-8", "notify-send gets none of Steam's libraries", note)
        entry = c.get(f"run-{p.pid}.json")
        c.check(entry["state"] == "waiting" and entry["kind"] == "game", "run-PID.json says it waits", entry)
        time.sleep(1.5)
        c.check(c.times() == 0 and c.notices() == 1, "one notice, and nothing has started")
        c.check(c.text(p.err) == "", "and no line in the terminal", c.text(p.err))
    with c.watcher():
        c.pid()
        c.check((c.notes / "1.closed").exists(), "the card is free: the notice closes and the game starts by itself")
        c.check(c.get("holder.json")["pid"] == p.pid and c.get(f"run-{p.pid}.json")["state"] == "running", "now it has the turn")
        c.let_end()
        c.check(c.end(p)[0] == 0 and c.clean(), "and gives it back")


def case_buttons(c):
    with c.held("Trainer"):
        p = c.start("run", "--kind", "game", "--", c.program("now"))
        c.notice()
        c.answer("start")
        pid = c.pid("now")
        entry = c.get(f"run-{p.pid}.json")
        c.check(entry["state"] == "beside", "Start now: it starts beside the other", entry)
        c.check(c.get("holder.json")["name"] == "Trainer" and not c.lock_free(), "which keeps the turn")
        code = c.turn("run", "--no-wait", "--", "true", env={"C4_GPU_TURN": str(p.pid)})[0]
        c.check(code == 0 and runs(pid), "what a program started beside starts doesn't wait either", code)
        c.let_end("now")
        c.check(c.end(p)[0] == 0 and not list(c.D.glob("run-*")), "its file goes with it")
        c.check(c.turn("run", "--no-wait", "--", "true", env={"C4_GPU_TURN": str(p.pid)})[0] == 75, "a run that has ended gives nobody a turn")

        p = c.start("run", "--kind", "game", "--", c.program("never"))
        c.notice(2)
        c.answer("skip", 2)
        code, out, err = c.end(p)
        c.check((code, out, err) == (0, "", "") and c.times("never") == 0, "Don't start: exit 0 and nothing starts", (code, out, err))
        c.check(not list(c.D.glob("run-*")), "and it isn't waiting any more")
    with c.watcher():
        with c.held("Trainer"):
            p = c.start("run", "--kind", "game", "--", c.program("later"))
            c.notice(3)
            c.answer("closed", 3)
            time.sleep(2.5)
            c.check(p.poll() is None and c.times("later") == 0 and c.notices() == 3, "a closed notice: it keeps waiting and doesn't come back")
        c.pid("later")
        c.check(True, "and starts when the card is free")
        c.let_end("later")
        c.end(p)


def case_notice_changes(c):
    with c.watcher():
        with c.held("First"):
            p = c.start("run", "--kind", "game", "--", c.program())
            c.notice()
            c.put("holder.json", {**c.get("holder.json"), "name": "Second", "server": "lmstudio"})
            note = c.notice(2)
            c.check((c.notes / "1.closed").exists() and note["body"].startswith("Second is") and note["buttons"][0] == "free=Free the model",
                    "somebody else has the card: a new notice in place of the old one", note)
            c.answer("broken", 2)
            c.until(lambda: "Waiting: Second is using the graphics card.\n" == c.text(p.err), "the line")
            c.check(p.poll() is None and c.times() == 0, "a notice that fails: it waits on, with a line in the terminal")
        c.pid()
        c.let_end()
        c.end(p)
    # Without notify-send at all
    tools = c.dir / "tools"
    tools.mkdir()
    for t in ("sh", "sleep"):
        (tools / t).symlink_to(shutil.which(t))
    with c.watcher():
        with c.held("Trainer"):
            p = c.start("run", "--kind", "game", "--", c.program("quiet"), env={"PATH": str(tools)})
            c.until(lambda: c.text(p.err), "the line")
            c.check(c.text(p.err) == "Waiting: Trainer is using the graphics card.\n" and c.times("quiet") == 0, "no notify-send: it waits without a notice")
        c.pid("quiet")
        c.let_end("quiet")
        c.check(c.end(p)[0] == 0, "and starts in its turn")


def case_shell_restarts(c):
    """The notice goes with the shell that shows it, and the real notify-send (0.8.9) waits on as if nothing had happened"""
    def shell(name):
        """A stand-in for the shell, which busctl names from now on"""
        c.children.append(subprocess.Popen([c.program(name)], stdin=subprocess.DEVNULL))
        (c.dir / "owner.new").write_text(f"u {c.pid(name)}\n")
        (c.dir / "owner.new").rename(c.dir / "owner")
        return c.children[-1]

    asked = "--user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetConnectionUnixProcessID s org.freedesktop.Notifications"
    busctl = c.bin / "busctl"
    busctl.write_text(f"#!/bin/sh\n[ \"$*\" = '{asked}' ] && [ -z \"$LD_LIBRARY_PATH\" ] && exec cat '{c.dir}/owner' 2>/dev/null\n")
    busctl.chmod(0o755)
    first = shell("shell1")
    with c.watcher():
        with c.held("Trainer"):
            p = c.start("run", "--kind", "game", "--name", "Portal", "--", c.program(), env={"LD_LIBRARY_PATH": "/nowhere"})
            old = c.notice()
            time.sleep(2.5)
            c.check(c.notices() == 1, "one notice while the shell lives", c.notices())
            second = shell("shell2")
            first.kill()  # (and nobody asks how it ended: it stays listed)
            new = c.notice(2)
            c.check([new[k] for k in ("title", "body", "buttons")] == [old[k] for k in ("title", "body", "buttons")],
                    "the shell is started again: the same notice comes back, with its buttons", new)
            c.check(not (c.notes / "1.closed").exists(), "without asking the new shell to close one of that number")
            time.sleep(1.5)
            c.check(c.notices() == 2 and c.times() == 0, "once, and the game still waits", c.notices())
            # The usual restart: for a moment there is no shell
            (c.dir / "owner").unlink()
            second.kill()
            c.notice(3)
            c.answer("broken", 3)  # (what notify-send does then)
            third = shell("shell3")
            c.notice(4)
            c.check(p.poll() is None and c.times() == 0, "no shell for a moment: it comes back when there is one")
            third.kill()
        c.pid()
        c.check(not (c.notes / "4.closed").exists(), "the card is free just after a restart: the new shell isn't asked to close anything")
        c.let_end()
        c.check(c.end(p)[0] == 0, "and the game starts as always")
        with c.held("Trainer"):
            fourth, n = shell("shell4"), c.notices() + 1
            p = c.start("run", "--kind", "game", "--", c.program("later"))
            c.notice(n)
            c.answer("closed", n)
            time.sleep(1.5)
            shell("shell5")
            fourth.kill()
            time.sleep(2.5)
            c.check(c.notices() == n and p.poll() is None, "one that somebody closed stays closed, also after a restart", c.notices())
        c.pid("later")
        c.let_end("later")
        c.end(p)


def case_ai_line(c):
    with c.watcher():
        with c.held("Portal", kind="game"):
            p = c.start("run", "--", c.program())
            c.until(lambda: c.text(p.err), "the line")
            time.sleep(2.5)
            c.check(c.text(p.err) == "Waiting: Portal is using the graphics card.\n", "an ai job that waits: one line, once", c.text(p.err))
            c.check(c.notices() == 0, "and no notice")
        c.pid()
        c.let_end()
        c.end(p)


def case_signals_while_waiting(c):
    with c.held():
        for i, (number, code) in enumerate(((signal.SIGTERM, 143), (signal.SIGHUP, 129), (signal.SIGINT, 130)), 1):
            p = c.start("run", "--kind", "game", "--", c.program())
            c.notice(i)
            began = time.monotonic()
            p.send_signal(number)
            got = c.end(p)[0]
            c.check(got == code and c.times() == 0 and time.monotonic() - began < 5, f"{number.name} while it waits: it ends and starts nothing", got)
            c.check((c.notes / f"{i}.closed").exists() and not list(c.D.glob("run-*")), "its notice and its file go")
        p = c.start("run", "--kind", "game", "--", c.program())
        c.notice(4)
        p.kill()
        c.until((c.notes / "4.closed").exists, "a killed one's notice closes")
        c.check(True, "kill -9 while it waits: its notice, whose buttons would do nothing, closes")


def case_game_first(c):
    """An agent starts one short job after another, and each of them asks at once, while a waiting game asks once a second"""
    with c.watcher():
        with c.held("Trainer"):
            game = c.start("run", "--kind", "game", "--name", "Portal", "--", c.program("game"))
            c.notice()
            later = c.start("run", "--name", "Later", "--", c.program("later"))
            c.until(lambda: c.text(later.err), "an AI job waits too")
        jobs = []
        while not c.times("game") and len(jobs) < 40:
            jobs.append(c.turn("run", "--no-wait", "--", c.program("job", "sleep 0.9"))[::2])
        c.check(c.times("game") == 1 and c.times("job") == 0 and {code for code, _ in jobs} <= {75},
                "a game that waits goes before AI jobs that ask later, and at once", jobs)
        c.check(c.times("later") == 0 and later.poll() is None, "and before one that waits as well", c.text(later.err))
        c.let_end("game")
        c.end(game)
        c.pid("later")
        c.let_end("later")
        c.check(c.end(later)[0] == 0, "which starts afterwards")
        # The moment before the game takes the free card
        c.put("run-1.json", {"v": 1, "pid": os.getpid(), "start": started(os.getpid()), "name": "Portal", "kind": "game", "state": "waiting", "since": 1})
        code, _, err = c.turn("run", "--no-wait", "--", "true")
        c.check((code, err) == (75, "Not started: Portal is using the graphics card.\n"), "a job that is sent away for it is told its name", (code, err))
        code = c.turn("run", "--kind", "game", "--no-wait", "--", "true")[0]
        c.check(code == 0, "another game isn't sent away", code)
        (c.D / "run-1.json").unlink()
        # A game that was killed holds nobody back
        with c.held("Trainer"):
            game = c.start("run", "--kind", "game", "--", c.program("never"))
            c.notice(2)
            game.kill()
            os.waitid(os.P_PID, game.pid, os.WEXITED | os.WNOWAIT)
        code, _, err = c.turn("run", "--no-wait", "--", "true")
        c.check(code == 0, "one that was killed while it waited holds nobody back", (code, err))


def case_killed_not_collected(c):
    """A killed process stays listed until its parent asks how it ended. This test, its parent, doesn't ask before the end"""
    with c.watcher(OLLAMA), c.held("Ollama", server="ollama"):
        game = c.start("run", "--kind", "game", "--name", "Portal", "--", c.program("game"))
        c.notice()
        code = c.turn("run", "--no-wait", "--", "true")[0]
        c.check(code == 75, "(a game waits for the model: no AI job starts before it)", code)
        game.kill()
        os.waitid(os.P_PID, game.pid, os.WEXITED | os.WNOWAIT)
        c.check(c.get(f"run-{game.pid}.json") is not None and Path(f"/proc/{game.pid}").exists(), "(the game's run is killed, still listed, and its file is there)")
        out = c.turn("status")[1]
        c.check("waiting" not in out, "status doesn't name it as waiting any more", out)
        code, _, err = c.turn("run", "--no-wait", "--", "true")
        c.check(code == 0, "and an AI job starts beside the model", (code, err))


def case_after_a_wait(c):
    job = {"job": "x", "name": "ComfyUI", "kind": "ai", "server": None, "since": 1, "run": None}
    with c.watcher() as jobs:
        with c.held("Trainer"):
            p = c.start("run", "--", c.program())
            c.until(lambda: c.text(p.err), "it waits")
            jobs.append(job)
            time.sleep(0.6)
        time.sleep(3)
        c.check(c.times() == 0 and p.poll() is None, "the card is free but the watcher sees another heavy app: it waits on")
        free = sum(c.lock_free() or time.sleep(0.05) or 0 for _ in range(10))
        c.check(free >= 9, "and leaves the lock to the watcher", free)
        code, out, _ = c.turn("status")
        c.check((code, out) == (1, f"taken: ComfyUI (ai)\nwaiting: {Path(p.args[-1]).name}\nfans: off\n"), "status tells the same", (code, out))
        jobs.clear()
        c.pid()
        c.check(True, "that one ends: it starts")
        c.let_end()
        c.end(p)
    # Seen only in the look that comes once it has the lock
    c.put("state.json", {"v": 1, "at": time.time(), "heavy": []})
    with c.held("Trainer"):
        p = c.start("run", "--name", "Mine", "--", c.program("two"))
        c.until(lambda: c.text(p.err), "it waits")
        c.put("state.json", {"v": 1, "at": time.time(), "heavy": []})
    c.until(lambda: (c.get("holder.json") or {}).get("name") == "Mine", "it has the lock")
    time.sleep(0.6)
    c.check(c.times("two") == 0, "with the lock, it waits for a look that is newer than that")
    c.put("state.json", {"v": 1, "at": time.time(), "heavy": [job]})
    c.until(c.lock_free, "it lets go")
    c.check(c.times("two") == 0 and c.get("holder.json") is None, "another heavy app in that look: it lets go and waits on")
    with c.watcher({**job, "name": "Mine", "run": p.pid}, {**job, "name": "llama", "server": "ollama"}):
        c.pid("two")
        c.check(True, "its own entry and, for an ai job, a model server don't hold it back")
        c.let_end("two")
        c.end(p)
    # A game waits for a model server
    with c.watcher({**job, "name": "llama", "server": "ollama"}) as jobs:
        with c.held("Trainer"):
            p = c.start("run", "--kind", "game", "--", c.program("game"))
            c.until(lambda: c.notices() >= 1, "its notice")
        c.until(lambda: any(c.notice(n)["body"].startswith("llama is") for n in range(1, c.notices() + 1)), "the notice names the model")
        c.check(c.times("game") == 0, "a game does wait for one")
        c.check(c.notice(c.notices())["buttons"][0] == "free=Free the model", "and can free the model from the first notice on", c.notice(c.notices()))
        jobs.clear()
        c.pid("game")
        c.let_end("game")
        c.end(p)


OLLAMA = {"job": "unit:ollama.service", "name": "Ollama", "kind": "ai", "server": "ollama", "since": 1, "run": None}


def case_own_model(c):
    """A model stays loaded for minutes after its last request, and the watcher holds the turn for it. The next AI job may
    be the one that asks for it"""
    def refused(who, what):
        code, _, err = c.turn("run", "--no-wait", "--", "true")
        c.check((code, err) == (75, f"Not started: {who} is using the graphics card.\n"), what, (code, err))

    with c.watcher(OLLAMA) as jobs:
        with c.held("Ollama", server="ollama"):
            job = c.start("run", "--no-wait", "--name", "Job", "--", c.program("job"))
            c.until(lambda: job.poll() is not None or c.times("job"), "it starts or gives up")
            c.check(c.times("job") == 1, "an AI job isn't held back by the model it may want", c.text(job.err))
            c.pid("job")
            entry = c.get(f"run-{job.pid}.json")
            c.check(entry["state"] == "beside" and c.get("holder.json")["name"] == "Ollama", "it runs beside the model server, which keeps the turn", entry)
            refused("Job", "a second AI job is: one at a time")
            code = c.turn("run", "--no-wait", "--", "true", env={"C4_GPU_TURN": str(job.pid)})[0]
            c.check(code == 0, "what the first one starts isn't", code)
            game = c.start("run", "--kind", "game", "--", c.program("game"))
            c.notice()
        # The model is unloaded, and the watcher lets go
        jobs.clear()
        c.until(lambda: (c.get("holder.json") or {}).get("pid") == job.pid, "the job takes the turn itself")
        c.check(c.get("holder.json")["by"] == "run" and not c.lock_free(), "with the lock", c.get("holder.json"))
        c.until(lambda: c.get(f"run-{job.pid}.json")["state"] == "running", "and says so")
        time.sleep(2.5)
        c.check(c.times("game") == 0, "before the game that waits: one at a time, still")
        c.let_end("job")
        c.check(c.end(job)[0] == 0, "it ends as always")
        c.pid("game")
        c.let_end("game")
        c.end(game)
        c.check(c.clean_but("server.lock"), "nothing of it is left")
    # The moment between the model server and the job: the turn is free, but the job was first
    with open(c.D / "server.lock", "a") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        code = c.turn("run", "--no-wait", "--", "true")[0]
        c.check(code == 75, "nobody gets in between the model server and the job", code)

    with c.watcher(OLLAMA) as jobs, c.held("Ollama", server="ollama"):
        n = c.notices() + 1
        game = c.start("run", "--kind", "game", "--", c.program("later"))
        c.notice(n)
        refused("Ollama", "an AI job doesn't overtake a waiting game")
        c.answer("start", n)
        c.pid("later")
        refused("later", "nor start beside a game that chose Start now")
        c.let_end("later")
        c.end(game)
        jobs.append({**OLLAMA, "job": "x", "name": "ComfyUI", "server": None})
        c.until(lambda: len((c.get("state.json") or {}).get("heavy", [])) == 2, "the watcher's look")
        refused("ComfyUI", "nor beside a heavy app that the watcher sees")
        jobs.pop()
        c.until(lambda: len(c.get("state.json")["heavy"]) == 1, "the watcher's look")
        wrong = []
        for i in range(30):
            pair = [c.start("run", "--no-wait", "--", c.program(f"p{i}")) for _ in range(2)]
            c.until(lambda: any(p.poll() is not None for p in pair), "one of two gives up")
            c.pid(f"p{i}")
            c.let_end(f"p{i}")
            codes = sorted(c.end(p)[0] for p in pair)
            if codes != [0, 75] or c.times(f"p{i}") != 1:
                wrong.append((i, codes))
        c.check(not wrong, "30 rounds of two at once beside a model server: exactly one starts", wrong[:3])
    # One that waited for something else
    with c.watcher(), c.held("Trainer"):
        p = c.start("run", "--", c.program("then"))
        c.until(lambda: c.text(p.err), "it waits")
        c.put("holder.json", {**c.get("holder.json"), "name": "LM Studio", "server": "lmstudio"})
        c.pid("then")
        c.check(True, "a model server gets the card while it waits: it starts")
        c.let_end("then")
        c.end(p)


def case_no_watcher(c):
    with c.held("Trainer"):
        p = c.start("run", "--", c.program())
        c.until(lambda: c.text(p.err), "it waits")
        # (a look from before, of a watcher that has ended since)
        c.put("state.json", {"v": 1, "at": time.time() - 60, "heavy": [{"name": "Old", "kind": "ai", "server": None, "run": None}]})
    began = time.monotonic()
    c.pid()
    took = time.monotonic() - began
    c.check(4 < took < 15, "no watcher: it starts after 5 s", took)
    c.let_end()
    c.end(p)
    with c.held("Trainer"):
        p = c.start("run", "--", c.program("nan"))
        c.until(lambda: c.text(p.err), "it waits")
        c.put("state.json", {"v": 1, "at": float("nan"), "heavy": [{"name": "Ghost", "kind": "ai", "server": None, "run": None}]})
    c.pid("nan")
    c.check(True, "a look without a real time isn't a look")
    c.let_end("nan")
    c.end(p)


def case_nested(c):
    code, out, err = c.turn("run", "--", str(LAUNCHER), "run", "--no-wait", "--", "sh", "-c", "echo in; exit 3")
    c.check((code, out, err) == (3, "in\n", ""), "a call inside a call starts at once", (code, out, err))
    with c.held():
        for value in ("999999999", "x", "../1", "0"):
            code = c.turn("run", "--no-wait", "--", "true", env={"C4_GPU_TURN": value})[0]
            c.check(code == 75, f"C4_GPU_TURN={value} is nobody's turn", code)


def case_names(c):
    odd = "<b>Tom & Jerry</b>\n\x1b[31m\\074i\\n \u202egnp.exe " + "x" * 80
    with c.held(odd):
        p = c.start("run", "--kind", "game", "--name", "-" + odd, "--", c.program())
        note = c.notice()
        p.terminate()
        c.end(p)
        q = c.start("run", "--", c.program("ai"))
        c.until(lambda: c.text(q.err).endswith("\n"), "its line")
        line = c.text(q.err)
        q.terminate()
        c.end(q)
        status = c.turn("status")[1]
    want = "‹b›Tom & Jerry‹/b› [31m\\074i\\n gnp.exe "
    name = note["body"].split(" is using the")[0]
    c.check(name.startswith(want.replace("\\", "\\\\")) and name.endswith("x…") and len(name.replace("\\\\", "\\")) == 60,
            "a name with < & and a line break is shown safely, with notify-send's \\074 undone, and cut", name)
    c.check(note["title"].startswith("-" + want) and "\n" not in note["title"], "in the title too, also with a - in front", note["title"])
    c.check(line.startswith(f"Waiting: {want}") and line.count("\n") == 1 and "\x1b" not in line, "and in the terminal", line)
    c.check(status.startswith(f"taken: {want}") and status.count("\n") == 1, "and in status", status)
    p = c.start("run", "--name", os.fsdecode(b"bad \xff byte"), "--", c.program("bytes"))
    c.pid("bytes")
    c.check(c.get("holder.json")["name"] == "bad ? byte", "a name that isn't UTF-8", c.get("holder.json"))
    c.let_end("bytes")
    c.end(p)


def case_language(c):
    folder = c.home / ".config/quickshell/ii/translations"
    folder.mkdir(parents=True)
    (folder / "vi_VN.json").write_text(json.dumps({"%1 is waiting": "%1 đang chờ", "Start now": "Chạy ngay",
                                                   "Not started: %1 is using the graphics card.": "Chưa chạy: %1 đang dùng card đồ họa."}))
    with c.held():
        p = c.start("run", "--kind", "game", "--name", "Portal", "--", "true", env={"LANG": "vi_VN.UTF-8"})
        note = c.notice()
        c.check(note["title"] == "Portal đang chờ" and note["buttons"][0] == "start=Chạy ngay", "the notice is in the shell's language", note)
        p.terminate()
        c.end(p)
        err = c.turn("run", "--no-wait", "--", "true", env={"LANG": "vi_VN.UTF-8"})[2]
        c.check(err == "Chưa chạy: Blender đang dùng card đồ họa.\n", "the terminal's lines too", err)
        (c.scripts / "tr.py").write_text("nonsense(")
        err = c.turn("run", "--no-wait", "--", "true")[2]
        c.check(err == "Not started: Blender is using the graphics card.\n", "a broken tr.py: English", err)
        (c.scripts / "tr.py").write_text("raise SystemExit(3)")
        code, _, err = c.turn("run", "--no-wait", "--", "true")
        c.check((code, err) == (75, "Not started: Blender is using the graphics card.\n"), "one that ends the program: English too", (code, err))


def case_kind_and_name(c):
    spec = importlib.util.spec_from_file_location("gpu_turn", SCRIPTS / "gpu-turn.py")
    module = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(module)
    common = "/x/steamapps/common"
    for command, name in (
            ([f"{common}/SteamLinuxRuntime_sniper/_v2-entry-point", "--", f"{common}/Proton 9.0/proton", "waitforexitandrun", f"{common}/Half-Life 2/hl2.exe"], "Half-Life 2"),
            ([f"{common}/Portal/portal.sh", f"{common}/Proton - Experimental/proton"], "Portal"),
            ([f"{common}/Proton 9.0/proton", "/y/setup.exe"], "proton"), (["/usr/bin/blender", "-b"], "blender"), (["train.py"], "train.py")):
        c.check(module.name_of(command) == name, f"the name of {command[0]}: {name}", module.name_of(command))
    for variable in ("SteamGameId", "SteamAppId", "LUTRIS_GAME_UUID", "HEROIC_APP_NAME", None):
        for args, kind in ((), "game" if variable else "ai"), (("--kind", "ai"), "ai"), (("--kind=game",), "game"):
            code, out, _ = c.turn("run", *args, "--", "sh", "-c", 'cat "$XDG_RUNTIME_DIR"/caelestia4/gpu-turn/holder.json', env={variable: "1"} if variable else {})
            if code or json.loads(out)["kind"] != kind:
                c.check(False, f"{variable} {args}: {kind}", out)
                break
        else:
            c.check(True, f"{variable or 'no launcher'}: {'game' if variable else 'ai'}, unless --kind says otherwise")


# ---- status and free

def case_status(c):
    c.check(c.turn("status")[:2] == (2, "unknown\n"), "status without a folder: unknown, exit 2")
    c.check(not c.D.exists(), "and it makes none")
    with c.watcher():
        c.until(lambda: c.get("state.json"), "the watcher's first look")
        c.check(c.turn("status")[:2] == (0, "free\nfans: off\n"), "nothing heavy: free, exit 0")
        code, out, _ = c.turn("status", "--json")
        got = json.loads(out)
        c.check(code == 0 and got["turn"] == "free" and got["watcher"] is True and got["holder"] is None, "the same as JSON", got)
    c.put("state.json", {"v": 1, "at": time.time() - 60, "heavy": []})
    c.check(c.turn("status")[0] == 2, "a look from a minute ago: unknown")
    with c.held("Portal", kind="game"):
        c.check(c.turn("status")[:2] == (1, "taken: Portal (game)\n"), "taken, exit 1, also without the watcher")
        got = json.loads(c.turn("status", "--json")[1])
        c.check(got["holder"]["name"] == "Portal" and got["watcher"] is False, "as JSON", got)
        c.put("holder.json", {**c.get("holder.json"), "start": 1})
        c.check(c.turn("status")[:2] == (1, "taken\n"), "a holder.json of a process that is gone isn't believed")


class Ollama(http.server.BaseHTTPRequestHandler):
    asked, slow, fails = [], False, False

    def log_message(self, *_):
        pass

    def reply(self, body):
        self.send_response(500 if Ollama.fails else 200)
        self.end_headers()
        with contextlib.suppress(OSError):
            for part in ([b" "] * 100 if Ollama.slow else []):  # (a byte at a time: a socket's own limit never comes)
                self.wfile.write(part)
                time.sleep(0.2)
            self.wfile.write(json.dumps(body).encode())

    def do_GET(self):
        Ollama.asked.append(("GET", self.path))
        self.reply({"models": [{"name": "one:7b", "model": "one:7b"}, {"name": "two:3b", "model": "two:3b"}]})

    def do_POST(self):
        Ollama.asked.append(("POST", self.path, json.loads(self.rfile.read(int(self.headers["Content-Length"])))))
        self.reply({"done": True})


def case_free(c):
    def serve():
        with contextlib.suppress(OSError):  # (another test may use the port for a moment)
            return http.server.ThreadingHTTPServer(("127.0.0.1", 11434), Ollama)
    lms = c.bin / "lms"

    def fake_lms(path, body=""):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"#!/bin/sh\necho \"$*\" ${{LD_LIBRARY_PATH-}} >>'{c.dir}/lms.log'\n{body}\n")
        path.chmod(0o755)

    def lms_log():
        with contextlib.suppress(OSError):
            return (c.dir / "lms.log").read_text()
        return ""

    fake_lms(lms)
    c.check(c.turn("free")[0] == 2, "free without a holder: exit 2")
    with c.held("llama", server="ollama"):
        code, _, err = c.turn("free")
        c.check(code == 1 and err.count("\n") == 1, "free, and Ollama isn't there: exit 1", (code, err))
    server = c.until(serve, "Ollama's port is free")
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        with c.held("train.py"):
            code = c.turn("free")[0]
            c.check(code == 2 and not Ollama.asked and not lms_log(), "free does nothing when the holder is a script", (code, Ollama.asked))
        unload = [("GET", "/api/ps")] + [("POST", "/api/generate", {"model": m, "keep_alive": 0}) for m in ("one:7b", "two:3b")]
        with c.held("llama", server="ollama"):
            code, out, err = c.turn("free", env={"http_proxy": "http://127.0.0.1:1"})
            c.check((code, err) == (0, "") and Ollama.asked == unload, "Ollama is asked to unload each model", (code, err, Ollama.asked))
            Ollama.fails = True
            c.check(c.turn("free")[0] == 1, "Ollama answers with an error: exit 1")
            Ollama.fails, Ollama.slow = False, True
            began = time.monotonic()
            code = c.turn("free")[0]
            c.check(code == 1 and time.monotonic() - began < 15, "an answer that never ends is given up after 5 s", (code, time.monotonic() - began))
            Ollama.slow = False
        # The button
        Ollama.asked.clear()
        with c.watcher():
            with c.held("llama", server="ollama"):
                p = c.start("run", "--kind", "game", "--", c.program())
                c.check(c.notice()["buttons"] == ["free=Free the model", "start=Start now", "skip=Don't start"], "a model server has the card: three buttons")
                Ollama.fails = True
                c.answer("free")
                note = c.notice(2)
                c.check(note["body"] == "Couldn't free the model. The game keeps waiting." and len(note["buttons"]) == 3, "Free the model fails: the notice says so, with the buttons", note)
                Ollama.fails = False
                Ollama.asked.clear()
                c.answer("free", 2)
                c.until(lambda: Ollama.asked == unload, "the model is unloaded")
                time.sleep(1.5)
                c.check(c.times() == 0 and c.notices() == 2, "it works: no new notice, the game waits for the card")
            c.pid()
            c.check(True, "and starts when the card is free")
            c.let_end()
            c.end(p)
    finally:
        server.shutdown()
        server.server_close()
    with c.held("LM Studio", server="lmstudio"):
        code = c.turn("free", env={"LD_LIBRARY_PATH": "/nowhere"})[0]
        c.check(code == 0 and lms_log() == "unload --all\n", "LM Studio: lms unload --all, without Steam's libraries", (code, lms_log()))
        lms.unlink()
        fake_lms(c.home / ".lmstudio/bin/lms", "exit 1")
        code = c.turn("free")[0]
        c.check(code == 1 and lms_log().count("\n") == 2, "lms from its own folder, and its failure is told", (code, lms_log()))
        fake_lms(c.home / ".lmstudio/bin/lms", "exec sleep 60")
        began = time.monotonic()
        c.check(c.turn("free")[0] == 1 and time.monotonic() - began < 15, "an lms that hangs is given up after 5 s")


def main():
    # Started with nohup or in the background, these would be ignored in every program below, whatever gpu-turn does
    for number in (signal.SIGHUP, signal.SIGINT, signal.SIGQUIT, signal.SIGTERM):
        signal.signal(number, signal.SIG_DFL)
    word = sys.argv[1] if len(sys.argv) > 1 else ""
    cases = [(n, f) for n, f in globals().items() if n.startswith("case_") and word in n]

    def one(item):
        c = Case(item[0])
        try:
            item[1](c)
        except Failed as e:
            c.check(False, str(e))
        except Exception:
            c.check(False, "the check itself broke", traceback.format_exc())
        finally:
            c.close()
        return c
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        done = list(pool.map(one, cases))
    for c in done:
        print(f"-- {c.name[5:].replace('_', ' ')}")
        print("\n".join(c.lines))
    fails, count = sum(c.fails for c in done), sum(len(c.lines) for c in done)
    print(f"{count} checks, {fails} failed")
    return 1 if fails or not count else 0


if __name__ == "__main__":
    sys.exit(main())
