#!/usr/bin/env python3
"""The checks of tools/tests/gpu-turn-together/run.sh (start that one).

Real: the launcher and gpu-turn.py in a made-up home, started as Steam or a terminal would; gpu-turn-watch.py and
fans-full.py as processes of their own, with all of their locks, files, signals and sockets; the programs that play a
game or an AI job, and every kill.
Stand-ins: the graphics card (card.json for what the watcher reads, nvml.json for its fans), the fan driver's folder
(plain files that behave as the driver does), Hyprland's socket, systemctl with a made-up cgroup folder, what systemd
does with the fan socket (class FanUnit), Ollama (a small server that takes no connection while it is "frozen", and a
second process while it has a model) and notify-send. The watcher and the fan server wait shorter than in real life;
gpu-turn's own waits are the real ones. case_agreement looks at the real numbers.
"""
import concurrent.futures
import contextlib
import http.client
import http.server
import importlib.util
import json
import os
import re
import select
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import traceback
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
II = REPO / "dots/.config/quickshell/ii"
SCRIPTS = II / "scripts/caelestia4"
LAUNCHER = REPO / "dots-extra/gpu-turn/gpu-turn"
HELPER = REPO / "tools/fans-full/fans-full.py"
SETUP = REPO / "tools/fans-full-setup.sh"
LONG = 40  # seconds at most for anything that should happen (a full machine is slow)
GIB = 1 << 30
GPU = "GPU-made-up"
WATCH = {"LOOK": 0.15, "GONE": 0.8, "TWO": 0.6, "FANS_UP": 0.6, "FANS_DOWN": 1.2, "OFF": 1.0, "BEAT": 0.3}
FANS = {"TICK": 0.05, "CHECK": 0.4, "SILENT": 2.0, "LINGER": 0.4}
GAME = "Tom & <b>Jerry_1_</b>"  # as any program may call itself
SHOWN = "Tom & ‹b›Jerry_1_‹/b›"

sys.dont_write_bytecode = True


def load(path):
    spec = importlib.util.spec_from_file_location("part", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def rename_in(path, text):
    """Whole or not at all, as every reader here expects"""
    new = Path(f"{path}.{threading.get_ident()}.new")
    new.write_text(text)
    new.rename(path)


# ---- the two services, each in a process of its own: the real file, with this folder in place of the computer

def watcher(folder, args):
    module = load(SCRIPTS / "gpu-turn-watch.py")
    for name, value in json.loads(Path(folder, "watch.json").read_text()).items():
        setattr(module, name, value)

    def card(_):
        seen = json.loads(Path(folder, "card.json").read_text())
        return {kind: {int(p): n for p, n in seen[kind].items()} for kind in ("compute", "graphics", "load")}
    module.Card.look = card
    return module.main(args)


def fans(folder, args):
    module = load(HELPER)
    module.SYS, module.RUN = f"{folder}/sys", f"{folder}/fans"
    for name, value in FANS.items():
        setattr(module, name, value)
    log, put = Path(folder, "writes.log"), module.put

    def note(text):
        with open(log, "a", encoding="ascii") as f:
            f.write(f"{text}\n")

    def driver(path, value):
        note(f"{os.path.basename(path)}={value}")
        put(path, value)
        if re.fullmatch(r"pwm\d+", os.path.basename(path)):
            Path(f"{path}_enable").write_text("1\n")  # a speed sets the manual bit

    class Nvml:
        file = Path(folder, "nvml.json")

        def change(self, fan, **values):
            state = json.loads(self.file.read_text())
            state[fan].update(values)
            rename_in(self.file, json.dumps(state))

        def cards(self):
            return [GPU]

        def fans(self, _):
            return len(json.loads(self.file.read_text()))

        def policy(self, _, fan):
            return json.loads(self.file.read_text())[fan]["policy"]

        def target(self, _, fan):
            return json.loads(self.file.read_text())[fan]["target"]

        def maximum(self, _):
            return 100

        def set_full(self, _, fan):
            note(f"gpu{fan}=full")
            self.change(fan, policy=1, target=100)

        def set_default(self, _, fan):
            note(f"gpu{fan}=default")
            self.change(fan, policy=0, target=30)

        def set_auto(self, _, fan):
            self.change(fan, policy=0)

        def close(self):
            pass

    module.put, module.Nvml = driver, Nvml
    os.geteuid = lambda: 0  # (it works for root only)
    if args[0] == "serve":
        os.dup2(int(args[1]), 3)  # where systemd puts a unit's socket
    return module.main(["fans-full", args[0]])


if sys.argv[1:2] == ["--watcher"]:
    sys.exit(watcher(sys.argv[2], sys.argv[3:]))
if sys.argv[1:2] == ["--fans"]:
    sys.exit(fans(sys.argv[2], sys.argv[3:]))


# ---- the stand-ins

NOTIFY = """#!/usr/bin/python3 -I
import json, os, signal, sys, time
me = {folder!r} + "/notes/" + str(time.monotonic_ns())
def closed(*_):
    open(me + ".closed", "w").close()
    os._exit(0)
signal.signal(signal.SIGINT, closed)
with open(me + ".new", "w") as f: json.dump(sys.argv[1:], f)
os.rename(me + ".new", me + ".json")
while not os.path.exists(me + ".answer"): time.sleep(0.02)
print(open(me + ".answer").read())
"""
SYSTEMCTL = """#!/usr/bin/python3 -I
import sys
group = {folder!r} + "/cgroup/app.slice/ollama.service/"
word = sys.argv[2]
if word == "show":
    frozen = open(group + "cgroup.freeze").read().strip() == "1"
    print("LoadState=loaded\\nActiveState=active\\nControlGroup=/app.slice/ollama.service\\nFreezerState=" + ("frozen" if frozen else "running"))
elif word in ("freeze", "thaw") and sys.argv[3] == "ollama.service":
    open(group + "cgroup.freeze", "w").write("1\\n" if word == "freeze" else "0\\n")
else: sys.exit(9)
"""


class Failed(Exception):
    pass


class Ollama:
    """The server of ollama.service. With a model it has a second process, which is what the card lists"""

    def __init__(self, place):
        self.place, self.model, self.on = place, None, True
        me = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def reply(self, body):
                self.send_response(200)
                self.end_headers()
                self.wfile.write(json.dumps(body).encode())

            def do_GET(self):
                self.reply({"models": [{"name": "made-up:7b"}] if me.model else []})

            def do_POST(self):
                asked = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                if asked.get("keep_alive") == 0:
                    me.unload()
                self.reply({"response": "hello"})
        self.server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        self.server.timeout = 0.02
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.serve)
        self.thread.start()

    def serve(self):
        while self.on:
            if self.place.frozen():
                time.sleep(0.02)
            else:
                self.server.handle_request()

    def load(self):
        self.model = self.place.program("ollama")
        self.place.group("cgroup.procs", f"9999911\n{self.model.pid}\n")
        self.place.card(self.model.pid, compute=5 * GIB)

    def unload(self):
        self.model.kill()
        self.model.wait()
        self.place.card(self.model.pid)
        self.place.group("cgroup.procs", "9999911\n")
        self.model = None

    def ask(self):
        """A program's request, in a thread: a list that holds the answer once it is there"""
        got = []

        def request():
            connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=LONG)
            with contextlib.suppress(OSError, http.client.HTTPException):
                connection.request("POST", "/api/generate", body=json.dumps({"model": "made-up:7b", "prompt": "hi"}))
                got.append(json.loads(connection.getresponse().read()))
            connection.close()
        threading.Thread(target=request, daemon=True).start()
        return got

    def close(self):
        self.on = False
        self.thread.join()
        self.server.server_close()


class FanUnit:
    """systemd for caelestia4-fans.socket and .service: starts the server at a connection, and "normal" after its every end"""

    def __init__(self, folder):
        self.folder, self.on, self.server, self.starts = folder, True, None, 0
        self.listener = socket.socket(socket.AF_UNIX)
        self.listener.bind(f"{folder}/fans.sock")
        self.listener.listen(8)
        self.thread = threading.Thread(target=self.run)
        self.thread.start()

    def command(self, *args, **more):
        return subprocess.Popen([sys.executable, "-I", os.path.realpath(__file__), "--fans", self.folder, *args],
                                stderr=subprocess.DEVNULL, **more)

    def run(self):
        while self.on:
            if not select.select([self.listener], [], [], 0.05)[0]:
                continue
            fd = self.listener.fileno()
            self.server = self.command("serve", str(fd), pass_fds=(fd,))
            self.starts += 1
            while self.server.poll() is None:
                if not self.on:
                    self.server.terminate()
                time.sleep(0.02)
            self.server = None
            self.command("normal").wait()

    def close(self):
        self.on = False
        self.thread.join()
        self.listener.close()


class Place:
    """A computer, in a folder of its own"""

    def __init__(self, name, board="made-up-board", fans_full=True):
        self.name, self.lines, self.fails, self.children, self.watch, self.files = name, [], 0, [], None, 0
        self.dir = Path(tempfile.mkdtemp(prefix="together."))
        self.home, self.D = self.dir / "home", self.dir / "run/caelestia4/gpu-turn"
        for d in ("bin", "notes", "fans", "run/hypr/x", "cgroup/app.slice/ollama.service", "home/.local/bin",
                  "home/.config/illogical-impulse", "home/.config/quickshell/ii/scripts/caelestia4"):
            (self.dir / d).mkdir(parents=True)
        for command, text in (("notify-send", NOTIFY), ("systemctl", SYSTEMCTL)):
            (self.dir / "bin" / command).write_text(text.format(folder=str(self.dir)))
            (self.dir / "bin" / command).chmod(0o755)
        self.group("cgroup.procs", "9999911\n")
        self.group("cgroup.freeze", "0\n")
        self.ollama = Ollama(self)
        # The command as it is installed. Only Ollama's port is another one: several tests may run in here
        self.command = self.home / ".local/bin/gpu-turn"
        shutil.copy(LAUNCHER, self.command)
        scripts = self.home / ".config/quickshell/ii/scripts/caelestia4"
        shutil.copy(SCRIPTS / "tr.py", scripts)
        text = (SCRIPTS / "gpu-turn.py").read_text()
        assert text.count('("127.0.0.1", 11434)') == 1
        (scripts / "gpu-turn.py").write_text(text.replace('("127.0.0.1", 11434)', f'("127.0.0.1", {self.ollama.port})'))
        self.numbers()
        # The card and the board: three channels on automatic, one that somebody set by hand
        self.seen = {"compute": {}, "graphics": {}, "load": {}}
        self.card(0)
        rename_in(self.dir / "nvml.json", json.dumps([{"policy": 0, "target": 30}] * 2))
        hwmon, driver, module = (self.dir / "sys" / d for d in ("class/hwmon/hwmon3", "bus/drivers/nct6687", "module/nct6687"))
        for d in (hwmon / "device", driver, module / "parameters"):
            d.mkdir(parents=True)
        (hwmon / "device/driver").symlink_to(driver)
        (driver / "module").symlink_to(module)
        (module / "parameters/fan_config").write_text(f"{board}\n")
        (hwmon / "fan_control_watchdog").write_text("0\n")
        for n, mode in enumerate((2, 2, 1, 2), 1):
            (hwmon / f"pwm{n}").write_text("90\n")
            (hwmon / f"pwm{n}_enable").write_text(f"{mode}\n")
        self.hwmon = hwmon
        (self.dir / "writes.log").touch()
        self.unit = FanUnit(str(self.dir))
        # Hyprland
        self.windows = []
        self.hyprland = socket.socket(socket.AF_UNIX)
        self.hyprland.bind(str(self.dir / "run/hypr/x/.socket.sock"))
        self.hyprland.listen()
        threading.Thread(target=self.answer_clients, daemon=True).start()
        self.env = {"HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.dir / "run"), "PATH": f"{self.dir}/bin:/usr/bin:/bin",
                    "LANG": "C.UTF-8", "HYPRLAND_INSTANCE_SIGNATURE": "x"}
        self.switch(True, fans_full)

    def numbers(self, **more):
        rename_in(self.dir / "watch.json", json.dumps({**WATCH, "CGROUPS": f"{self.dir}/cgroup", "FANS_SOCKET": f"{self.dir}/fans.sock",
                                                       "OLLAMA_PORT": self.ollama.port, **more}))

    def answer_clients(self):
        with contextlib.suppress(OSError):
            while True:
                s, _ = self.hyprland.accept()
                with s, contextlib.suppress(OSError):
                    s.recv(100)
                    s.sendall(json.dumps(self.windows).encode())

    # -- what is said about it
    def check(self, good, what, more=""):
        self.lines.append(f"ok: {what}" if good else f"FAIL: {what}{f' ({more})' if more != '' else ''}"[:900])
        self.fails += not good

    def until(self, test, what, limit=LONG):
        """Waits for it, and it is a check: what never comes ends this case"""
        end = time.monotonic() + limit
        while time.monotonic() < end:
            got = test()
            if got:
                self.check(True, what)
                return got
            time.sleep(0.02)
        raise Failed(f"never: {what}; state.json: {self.get('state.json')}, holder.json: {self.get('holder.json')}, "
                     f"card's fans and board: {self.fans()}")

    def never(self, test, what, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end and not test():
            time.sleep(0.02)
        self.check(not test(), what, self.get("state.json"))

    # -- the computer
    def switch(self, on, fans_full=False):
        rename_in(self.home / ".config/illogical-impulse/config.json",
                  json.dumps({"caelestia": {"games": {"oneHeavyApp": on, "fansFull": fans_full}}}))

    def group(self, name, text=None):
        path = self.dir / "cgroup/app.slice/ollama.service" / name
        if text is not None:
            path.write_text(text)
        return path.read_text()

    def frozen(self):
        return self.group("cgroup.freeze") == "1\n"

    def card(self, pid, compute=0, graphics=0, load=0):
        """What the card lists for this process; nothing: it is gone from there"""
        for kind, n in (("compute", compute), ("graphics", graphics), ("load", load)):
            self.seen[kind].pop(pid, None)
            if n:
                self.seen[kind][pid] = n
        rename_in(self.dir / "card.json", json.dumps(self.seen))

    def program(self, name):
        """A process of this name that does nothing"""
        path = self.dir / "programs" / name
        path.parent.mkdir(exist_ok=True)
        if not path.exists():
            shutil.copy("/usr/bin/sleep", path)
        p = subprocess.Popen([str(path), "300"])
        self.children.append(p)
        return p

    def fans(self):
        """(policy of each of the card's fans, mode of each channel, their speeds, the lease)"""
        def number(name):
            return int((self.hwmon / name).read_text() or -1)
        try:
            return ([f["policy"] for f in json.loads((self.dir / "nvml.json").read_text())], [number(f"pwm{n}_enable") for n in range(1, 5)],
                    [number(f"pwm{n}") for n in range(1, 5)], number("fan_control_watchdog"))
        except ValueError:
            return None

    def loud(self):
        return self.fans() == ([1, 1], [1, 1, 1, 1], [255, 255, 90, 255], 60)

    def quiet(self):
        now = self.fans()
        return now is not None and (now[0], now[1], now[3]) == ([0, 0], [2, 2, 1, 2], 0)

    def writes(self):
        return (self.dir / "writes.log").read_text().split()

    # -- the parts
    def start_watcher(self, *args):
        p = subprocess.Popen([sys.executable, "-I", os.path.realpath(__file__), "--watcher", str(self.dir), *args], env=self.env)
        self.children.append(p)
        if not args:
            self.watch = p
        return p

    def get(self, name):
        try:
            return json.loads((self.D / name).read_text())
        except (OSError, ValueError):
            return None

    def state(self, *keys):
        found = self.get("state.json")
        for key in keys:
            found = found.get(key) if isinstance(found, dict) else None
        return found

    def turn(self, *args, **env):
        out, err = (open(self.dir / f"{kind}{self.files}", "w+", encoding="utf-8") for kind in ("out", "err"))
        self.files += 1
        p = subprocess.Popen([str(self.command), *args], env={**self.env, **env}, stdin=subprocess.DEVNULL, stdout=out, stderr=err)
        p.out, p.err = (lambda: Path(out.name).read_text()), (lambda: Path(err.name).read_text())
        self.children.append(p)
        return p

    def ends(self, p):
        try:
            return p.wait(LONG)
        except subprocess.TimeoutExpired:
            raise Failed(f"it doesn't end: {p.args}") from None

    def status(self):
        p = self.turn("status", "--json")
        return self.ends(p), json.loads(p.out())

    def app(self, name, code=0):
        """A CMD for gpu-turn: it writes down that it started and runs until let_end(name)"""
        path = self.dir / name
        path.write_text(f"#!/bin/sh\necho $$ >>'{path}.pid'\nwhile [ ! -e '{path}.go' ]; do sleep 0.02; done\nexit {code}\n")
        path.chmod(0o755)
        return str(path)

    def pids(self, name):
        try:
            return [int(x) for x in (self.dir / f"{name}.pid").read_text().split()]
        except OSError:
            return []

    def runs(self, name):
        """The app has started, once, and lives"""
        found = self.pids(name)
        return len(found) == 1 and os.path.exists(f"/proc/{found[0]}")

    def let_end(self, name):
        (self.dir / f"{name}.go").touch()

    def plays(self, name, **window):
        """The app's window comes up and it fills the card"""
        pid = self.pids(name)[0]
        self.card(pid, graphics=3 * GIB)
        self.windows = [*self.windows, {"class": "made-up-game", "title": name, "pid": pid, "tags": ["game*"], "fullscreen": 0, **window}]

    def quits(self, name):
        self.windows = [w for w in self.windows if w["pid"] != self.pids(name)[0]]
        self.card(self.pids(name)[0])
        self.let_end(name)

    # -- the notices
    def notice(self, title):
        for path in sorted((self.dir / "notes").glob("*.json")):
            args = json.loads(path.read_text())
            if args[args.index("--") + 1] == title:
                return {"path": str(path)[:-5], "body": args[-1], "plain": "boolean:x-caelestia4-plain:true" in args,
                        "buttons": [args[i + 1].split("=")[0] for i, a in enumerate(args) if a == "-A"],
                        "closed": os.path.exists(f"{path}"[:-5] + ".closed")}
        return None

    def press(self, title, button):
        rename_in(self.notice(title)["path"] + ".answer", button)

    def close(self):
        for p in self.children:
            if p.poll() is None:
                p.kill()
            p.wait()
        for path in self.dir.glob("*.pid"):
            for pid in path.read_text().split():
                with contextlib.suppress(OSError):
                    os.kill(int(pid), signal.SIGKILL)
        self.ollama.close()
        self.unit.close()
        self.hyprland.close()
        shutil.rmtree(self.dir, ignore_errors=True)


# ---- An evening: a model, a game that waits for it, an AI job that waits for the game

def case_evening(c):
    c.ollama.load()
    c.start_watcher()
    c.until(lambda: c.state("holder", "name") == "Ollama", "the watcher takes the turn for a model that was started without gpu-turn")
    code, said = c.status()
    c.check(code == 1 and (said["turn"], said["watcher"], said["holder"]["name"], said["holder"]["server"], said["holder"]["by"])
            == ("taken", True, "Ollama", "ollama", "watch"), "gpu-turn status reads that", said)
    c.check(said["fans"]["state"] == "off" and c.unit.starts == 0, "a model that is only loaded: the fans stay as they are", said)

    game = c.turn("run", "--name", GAME, "--", c.app("game", 7), SteamAppId="1")
    title = f"{SHOWN} is waiting"
    c.until(lambda: c.notice(title), "a game that is started now waits, with a notice")
    note = c.notice(title)
    c.check(note["body"] == "Ollama is using the graphics card. The game starts by itself when that ends." and note["plain"]
            and note["buttons"] == ["free", "start", "skip"], "which names Ollama and can free its model", note)
    c.until(lambda: c.state("waiting") == [GAME], "the watcher sees who waits")
    p = c.turn("run", "--no-wait", "--", "true")
    c.check(c.ends(p) == 75 and p.err() == "Not started: Ollama is using the graphics card.\n", "an agent's --no-wait: 75, and who has the card", p.err())
    c.check(c.pids("game") == [] and not c.frozen(), "nothing of the game has started, and Ollama isn't paused for a game that only waits")

    c.press(title, "free")
    c.until(lambda: c.runs("game"), "Free the model: Ollama unloads it, the watcher lets go, the game starts")
    c.check(c.ollama.model is None and c.get("holder.json")["by"] == "run", "with a turn of its own", c.get("holder.json"))
    c.until(c.frozen, "Ollama, now without a model, is paused")
    c.plays("game")
    c.until(lambda: c.state("heavy") and c.state("heavy")[0]["run"] == game.pid, "the watcher knows the game's window as that run's")
    time.sleep(0.1)  # (the stand-in may have been about to take one more)
    answer = c.ollama.ask()
    c.until(lambda: c.notice("Ollama is waiting"), "a request to Ollama waits, and that is said once")
    note = c.notice("Ollama is waiting")
    c.check(note["body"] == f"{SHOWN} is using the graphics card. Ollama answers when that ends." and note["plain"]
            and note["buttons"] == ["let"], "with the game's name written as in its own notice", note)
    c.until(c.loud, "the fans go to full speed, but for the one somebody set by hand")
    c.until(lambda: c.state("fans") == {"state": "full", "gpu": [2, 2], "board": [3, 3], "why": ""}, "and the fan server's word is in state.json")
    c.check(c.status()[1]["fans"]["state"] == "full", "where gpu-turn status finds it")

    job = c.turn("run", "--name", "train.py", "--", c.app("job"))
    c.until(lambda: job.err() == f"Waiting: {SHOWN} is using the graphics card.\n", "an AI job waits for the game, with one line in the terminal")
    c.never(lambda: c.pids("job") or answer or c.notice("Two heavy apps at once"), "it doesn't start, Ollama doesn't answer, and nobody is told of two", 1.5)

    c.quits("game")
    c.check(c.ends(game) == 7, "the game ends: gpu-turn's exit code is the game's")
    c.until(lambda: answer, "Ollama goes on and answers the request that waited")
    c.check(answer == [{"response": "hello"}], "as if nothing had been", answer)
    c.until(lambda: c.notice("Ollama is waiting")["closed"], "its notice closes")
    c.until(lambda: c.runs("job"), "the AI job gets its turn")
    c.until(c.quiet, "the fans go back to normal, and the driver's lease is ended")
    c.until(lambda: c.unit.server is None, "the root part ends")
    c.check(json.loads((c.dir / "fans/taken.json").read_text()) == {"v": 1, "gpu": [], "board": []}, "with nothing left to give back")
    speeds = {w for w in c.writes() if not w.startswith("gpu")}
    c.check(speeds <= {f"pwm{n}=255" for n in (1, 2, 4)} | {f"pwm{n}_enable=2" for n in (1, 2, 4)} | {"fan_control_watchdog=60", "fan_control_watchdog=0"},
            "no other speed was ever written", speeds)
    c.ollama.load()  # (the job may be the one that asks for it)
    c.until(lambda: len(c.state("heavy") or []) == 1 and c.state("heavy")[0]["run"] == job.pid, "a model that Ollama loads now counts as the job's own")
    c.never(lambda: c.notice("Two heavy apps at once"), "and isn't a second heavy app", 1.0)
    c.ollama.unload()
    c.let_end("job")
    c.check(c.ends(job) == 0, "the job ends")
    c.until(lambda: c.status()[0] == 0, "the card is free")
    c.watch.terminate()
    c.check(c.ends(c.watch) == 0 and sorted(f.name for f in c.D.iterdir()) == ["server.lock", "state.json", "turn.lock", "watch.lock"], "the service ends and leaves only the locks' files and its last look",
            sorted(f.name for f in c.D.iterdir()))


# ---- An agent's jobs that use the model which is still loaded from the last one

def case_own_model(c):
    c.ollama.load()
    c.start_watcher()
    c.until(lambda: c.state("holder", "name") == "Ollama", "a model that is only loaded has the turn")
    job = c.turn("run", "--no-wait", "--name", "ask.py", "--", c.app("job"))
    c.until(lambda: c.runs("job") or job.poll() is not None, "a job that may be what asks it starts or is refused")
    c.check(c.runs("job"), "it starts", job.err())
    c.card(c.pids("job")[0], compute=3 * GIB)
    c.until(lambda: len(c.state("heavy")) == 2, "the watcher sees both, also when the job itself is heavy")
    c.never(lambda: c.notice("Two heavy apps at once"), "and doesn't call them two apps", 1.5)
    p = c.turn("run", "--no-wait", "--", "true")
    c.check(c.ends(p) == 75 and p.err() == "Not started: ask.py is using the graphics card.\n", "a second job is refused, because of the first", p.err())
    c.card(c.pids("job")[0])
    c.until(lambda: len(c.state("heavy")) == 1, "the job only asks the model now")
    game = c.turn("run", "--kind", "game", "--name", "Game", "--", c.app("game"))
    c.until(lambda: c.notice("Game is waiting"), "a game waits")
    c.ollama.unload()
    c.until(lambda: (c.get("holder.json") or {}).get("pid") == job.pid, "the model is unloaded: the job gets the turn, before the game")
    c.never(lambda: c.pids("game") or c.frozen(), "which goes on waiting, and Ollama stays open", 2.0)
    c.ollama.load()
    c.until(lambda: c.state("heavy") and c.state("heavy")[0]["run"] == job.pid, "a model that is loaded again counts as the job's")
    c.ollama.unload()
    c.let_end("job")
    c.check(c.ends(job) == 0, "the job ends")
    c.until(lambda: c.runs("game"), "the game starts by itself")
    c.let_end("game")
    c.ends(game)


# ---- Every part killed in the middle of a game

def case_kills(c):
    c.start_watcher()
    c.until(lambda: c.state("heavy") == [], "the watcher runs")
    run = c.turn("run", "--kind", "game", "--name", GAME, "--", c.app("game"))
    c.until(lambda: c.runs("game"), "the card is free: a game starts at once")
    c.plays("game")
    c.until(lambda: c.loud() and c.frozen() and c.state("fans", "state") == "full", "the fans are up and Ollama is paused")
    second = c.turn("run", "--kind", "game", "--name", "Second", "--", c.app("second"))
    c.until(lambda: c.notice("Second is waiting"), "a second game waits")

    before = len(c.writes())
    run.kill()
    c.until(lambda: (c.get("holder.json") or {}).get("by") == "watch", "gpu-turn killed: the watcher takes the turn for the game")
    c.never(lambda: c.pids("second") or not c.runs("game") or not c.frozen(), "the game lives on, Ollama stays paused, the second one goes on waiting", 2.5)
    c.check(c.loud() and not any("default" in w or w.endswith("_enable=2") for w in c.writes()[before:]), "and the fans never went down", c.writes()[before:])

    before = len(c.writes())
    c.unit.server.kill()
    c.until(lambda: "gpu0=default" in c.writes()[before:], "the fan server killed: systemd's second start gives the fans back")
    c.until(lambda: c.loud() and c.state("fans", "state") == "full", "the watcher asks again, and they are up again")
    c.check(c.runs("game") and c.pids("second") == [], "nobody else noticed")

    c.watch.kill()
    c.until(c.quiet, "the watcher killed: the fans go back to normal by themselves")
    c.check(c.ends(c.start_watcher("--thaw")) == 0 and not c.frozen() and not (c.D / "ollama-paused").exists(), "and what systemd runs afterwards lets Ollama go on")
    c.never(lambda: c.pids("second") or not c.runs("game"), "until it is started again, the second game doesn't push in", 2.5)
    c.start_watcher()
    c.until(lambda: c.loud() and c.frozen() and (c.get("holder.json") or {}).get("pid") == c.watch.pid, "started again: the turn, the fans and Ollama as before")
    c.check(c.runs("game") and c.pids("second") == [], "the game never noticed, the second one still waits")

    c.quits("game")
    c.until(lambda: c.runs("second"), "the game ends, and the second one starts by itself")
    c.check(c.notice("Second is waiting")["closed"], "its notice is gone")
    c.let_end("second")
    c.ends(second)


# ---- The service is started again (an update), and switched off, while a game waits for a model

def case_restart(c):
    c.ollama.load()
    c.numbers(LOOK=1.0)  # (long enough for the game to read what one look wrote)
    c.start_watcher()
    c.until(lambda: c.state("holder", "name") == "Ollama", "a model has the turn")
    game = c.turn("run", "--kind", "game", "--name", "Game", "--", c.app("game"))
    c.until(lambda: c.notice("Game is waiting"), "a game waits")
    c.watch.terminate()
    c.check(c.ends(c.watch) == 0 and c.pids("game") == [], "the watcher ends as it should, for an update")
    c.never(lambda: c.pids("game"), "the game waits for longer than its 5 seconds, since the next one may be slow to come on a busy computer", 8.0)
    c.start_watcher()
    c.until(lambda: c.state("holder", "name") == "Ollama", "a new watcher finds the model and takes the turn for it again")
    c.never(lambda: c.pids("game"), "the game hasn't used the gap", 1.0)
    c.check(c.frozen() is False, "and Ollama, with its model, was never paused")
    card = (c.dir / "card.json").read_text()
    rename_in(c.dir / "card.json", "no numbers")
    c.check(c.ends(c.watch) == 1, "the watcher ends by an error of its own")
    c.never(lambda: c.pids("game"), "the game waits for longer than its 5 seconds: systemd's next start and the look after it take 8", 8.0)
    rename_in(c.dir / "card.json", card)
    c.start_watcher()
    c.until(lambda: (c.get("holder.json") or {}).get("pid") == c.watch.pid, "the next watcher takes the turn for the model once more")
    c.check(c.pids("game") == [], "and the game still waits")
    c.switch(False)
    c.until(lambda: c.runs("game"), "the switch goes off: the game starts")
    c.check(c.ends(c.watch) == 0 and c.get("state.json") is None and c.ollama.model.poll() is None, "the watcher ends by itself, and the model is untouched")
    code, said = c.status()
    c.check((code, said["turn"], said["watcher"]) == (2, "unknown", False), "status: unknown, since nobody looks", said)
    c.let_end("game")
    c.check(c.ends(game) == 0, "the game ends")


# ---- Two at once, and a fan driver that doesn't know the board

def case_beside(c):
    ai = c.program("trainer")
    c.card(ai.pid, compute=6 * GIB, load=95)
    c.start_watcher()
    c.until(lambda: c.state("holder", "name") == "trainer", "an AI job that was started without gpu-turn has the turn")
    c.until(lambda: c.state("fans") == {"state": "partial", "gpu": [2, 2], "board": [0, 3], "why": "driver"}, "it works: the card's fans go up, and why the board's don't is told")
    c.check(c.fans()[1:] == ([2, 2, 1, 2], [90, 90, 90, 90], 0) and all(w.startswith("gpu") for w in c.writes()), "nothing was written to the board", c.writes())
    game = c.turn("run", "--kind", "game", "--name", "Game", "--", c.app("game"))
    c.until(lambda: c.notice("Game is waiting"), "a game waits")
    c.check(c.notice("Game is waiting")["buttons"] == ["start", "skip"], "with nothing to free", c.notice("Game is waiting"))
    c.press("Game is waiting", "start")
    c.until(lambda: c.runs("game"), "Start now: it starts beside the job")
    c.plays("game")
    c.until(lambda: len(c.state("heavy")) == 2, "the watcher sees both")
    c.never(lambda: c.notice("Two heavy apps at once") or c.state("holder", "name") != "trainer", "and says nothing: the person chose that", 1.5)
    other = c.program("renderer_*_")
    c.card(other.pid, compute=4 * GIB)
    c.until(lambda: c.notice("Two heavy apps at once"), "a third that nobody chose: one notice")
    note = c.notice("Two heavy apps at once")
    c.check(note["body"] == "trainer and renderer_*_ share the graphics card. Close one if it gets slow." and note["plain"], "with their names", note)
    c.card(other.pid)
    c.until(lambda: c.notice("Two heavy apps at once")["closed"], "it closes when that is over")
    c.switch(True, False)
    c.until(lambda: c.quiet() and c.state("fans", "state") == "off", "the fans' switch goes off: back to normal, and the turn stays")
    c.check(all(p.poll() is None for p in (ai, other, game)) and c.runs("game"), "nothing was ever ended")
    c.quits("game")
    c.ends(game)


# ---- What the parts have to agree on, in the real files

def case_agreement(c):
    run, watch, fan = load(SCRIPTS / "gpu-turn.py"), load(SCRIPTS / "gpu-turn-watch.py"), load(HELPER)
    setup, qml = SETUP.read_text(), (II / "modules/caelestia/adapters/GpuTurn.qml").read_text()
    starter = (II / "modules/caelestia/OneHeavyApp.qml").read_text()
    unit = REPO / "dots/.config/systemd/user" / re.search(r'unit: "([^"]+)"', starter)[1]
    c.check(unit.is_file(), "the unit the shell starts is the one that is installed", unit)
    c.check(watch.LOOK + 3 * watch.LIMIT + watch.BEAT < fan.SILENT, "a watcher that is slow is still heard by the fan server in time")
    c.check(2 * watch.LOOK + 3 * watch.LIMIT < run.STATE_AGE, "and isn't taken for one that isn't running")
    c.check(watch.LOOK < run.FRESH_LOOK, "gpu-turn waits long enough for the watcher's next look")
    # The watcher has the lock for a moment at each look, to learn whether it is free (here: longer, to be sure to meet it)
    c.D.mkdir(parents=True)
    run.folder, turn = (lambda: str(c.D)), watch.Turn(str(c.D))
    c.check(turn.probe() == "free" and run.taken_now(), "the watcher's look has the lock")
    threading.Timer(0.03, turn.keep, [None]).start()
    c.check(not run.is_taken(), "and gpu-turn status doesn't take that for a turn")
    c.check(int(re.search(r"staleSeconds: (\d+)", qml)[1]) == run.STATE_AGE, "the shell and gpu-turn call state.json old at the same age")
    c.check(fan.CHECK * 2 < fan.LEASE, "the board's lease is renewed in time even when one look is missed")
    c.check(run.OLLAMA == ("127.0.0.1", watch.OLLAMA_PORT), "one Ollama")
    c.check(f"listen={watch.FANS_SOCKET}\n" in setup, "one fan socket")
    stamp = re.search(r'fansStamp: "([^"]+)"', qml)[1]
    c.check(f"installed={stamp.removesuffix('.stamp')}\n" in setup and 'stamp_file=$lib/fans-full.stamp' in setup, "the shell looks for the stamp that the setup tool writes")
    c.check("sudo tools/fans-full-setup.sh enable" in qml, "and names the command that writes it")
    c.check("scripts/caelestia4/gpu-turn.py" in LAUNCHER.read_text(), "tools/uwsm-setup.sh knows the launcher as ours")


def main():
    # Started with nohup or in the background, these would be ignored in every program below, whatever the parts do
    for number in (signal.SIGHUP, signal.SIGINT, signal.SIGQUIT, signal.SIGTERM):
        signal.signal(number, signal.SIG_DFL)
    word = sys.argv[1] if len(sys.argv) > 1 else ""
    cases = [(n, f) for n, f in globals().items() if n.startswith("case_") and word in n]

    def one(item):
        c = Place(item[0], **({"board": "default"} if item[0] == "case_beside" else {}))
        try:
            item[1](c)
        except Failed as e:
            c.check(False, str(e))
        except Exception:  # noqa: BLE001 (the others still count)
            c.check(False, "the check itself broke", traceback.format_exc())
        finally:
            c.close()
        return c
    with concurrent.futures.ThreadPoolExecutor() as pool:
        done = list(pool.map(one, cases))
    for c in done:
        print(f"-- {c.name[5:]}")
        print("\n".join(c.lines))
    fails, count = sum(c.fails for c in done), sum(len(c.lines) for c in done)
    print(f"{count} checks, {fails} failed")
    return 1 if fails or not count else 0


if __name__ == "__main__":
    sys.exit(main())
