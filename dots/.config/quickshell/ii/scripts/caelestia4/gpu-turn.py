#!/usr/bin/env python3
"""caelestia4: one heavy app at a time on the graphics card. A game or a local AI job started through this waits until
the card is free (Nexus > Power & idle > One heavy app at a time, caelestia.games.oneHeavyApp, off by default).

  gpu-turn run [--name N] [--kind game|ai] [--no-wait] -- CMD...
      Starts CMD when it is its turn and stays its parent; exits as CMD does (128 + N after signal N). A game shows a
      notice while it waits (Free the model, Start now, Don't start), anything else prints one line on stderr.
      --no-wait: when the card is taken, one line and exit 75 instead. Without --kind it is a game when Steam, Lutris or
      Heroic starts it, else ai; without --name, the game's folder in Steam or CMD's file name.
  gpu-turn status [--json]
      free (exit 0), taken (1) or unknown (2: nobody watches the card, so a program started without this doesn't show),
      then who waits and what the fans do.
  gpu-turn free
      Unloads the model Ollama or LM Studio holds the card with. 0 done, 1 failed, 2 there is none. For the person at
      the computer: an agent never calls it, the model may be somebody else's.

(~/.local/bin/gpu-turn, from dots-extra/gpu-turn, starts this file. Python's standard library only.)

What the lock guarantees. Whoever holds turn.lock (flock) has the turn, and nobody else does: of two started in the same
moment one gets it. The kernel lets go of it when its holder ends, however it ends, kill -9 and a crash included, so a
turn can't be left behind. No child inherits it, so a program CMD leaves running in the background doesn't keep the turn
either (when that is a heavy one, the watcher, gpu-turn-watch.py, takes the turn for it). The other files in the folder
only tell: names for the notices, and what the watcher sees. A wrong or missing one never decides that two may run.
An ai job may start while a model server (Ollama, LM Studio) has the turn, since it may be what asks that server. A second
lock, server.lock, sees to it that one does so at a time, and that it gets the turn after the server.
An ai job leaves a free lock alone while a game waits. Otherwise an agent that starts one job after another would get it
each time: a new job asks at once, and the game once a second.
It guarantees nothing about programs started another way. Those the watcher finds, and it holds the lock for them.

Why an error starts CMD anyway. Turns are a comfort: without them two heavy programs share the card and are slow. A game
that doesn't start because of a full disk or a mistake in here is worse. So whatever goes wrong before CMD has started,
this process says so in one line, lets go of everything and becomes CMD. Afterwards nothing here can hurt it: it isn't
stopped, frozen or killed, and when this process is killed, CMD lives on.
"""
import contextlib
import errno
import fcntl
import importlib.util
import json
import os
import re
import select
import signal
import subprocess
import sys
import time
import unicodedata

NOT_NOW = 75  # EX_TEMPFAIL: try again later
STATE_AGE = 15  # seconds; an older state.json means the watcher isn't running
BAD_READS = 3  # so many in a row of config.json mean that it is broken, and not just being written (as in the watcher)
FRESH_LOOK = 5  # seconds to wait for the watcher's next look, which comes every 3
NAME_CUT = 60
FOR_GOOD = 24 * 86400 * 1000  # ms, for a notice. Not 0, by which a notification asks to stay: the shell's popups take that as
# "the usual time" and go after 5 s, buttons and all. (More than 24 days don't fit its number, nor its timer)
FREE_LIMIT = 5  # seconds for each request to a model server
OLLAMA = ("127.0.0.1", 11434)
FORWARDED = (signal.SIGTERM, signal.SIGHUP)
STEAM_FOLDER = re.compile(r"steamapps/common/([^/]+)/")
NOT_THE_GAME = re.compile(r"Proton|SteamLinuxRuntime")
GAME_LAUNCHERS = ("SteamGameId", "SteamAppId", "LUTRIS_GAME_UUID", "HEROIC_APP_NAME")

_translate = None


# ---- What is said

def tr(text, *args):
    """tr.py's, which is loaded at the first text: a run that starts at once says nothing"""
    global _translate
    if _translate is None:
        try:
            sys.dont_write_bytecode = True
            path = os.path.join(os.path.dirname(os.path.realpath(__file__)), "tr.py")
            spec = importlib.util.spec_from_file_location("c4_tr", path)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            _translate = module.tr
        except (Exception, SystemExit):  # (half an update: the text stays English)
            _translate = lambda t, *a: re.sub(r"%([1-9])", lambda m: str(a[int(m[1]) - 1]), t)
    return _translate(text, *args)


def say(text):
    # Not print(): what is still in a buffer at the end could change the exit code, which is CMD's
    with contextlib.suppress(OSError):
        os.write(2, (text + "\n").encode("utf-8", "replace"))


def shown(name):
    """A program's name for a notice or the terminal. Anybody can choose it (a folder, --name), so: nothing that breaks
    the line, moves the cursor or turns the letters round, and no < or > that a notification server could take for
    markup. They become look-alikes and not &lt;, since the shell shows titles, and texts with its hint for plain ones,
    as they are: every Command & Conquer would read &amp;"""
    text = str(name).encode("utf-8", "replace").decode("utf-8")
    text = "".join(" " if unicodedata.category(c) in ("Cc", "Zl", "Zp") else c for c in text
                   if unicodedata.category(c) != "Cf")
    text = " ".join(text.replace("<", "‹").replace(">", "›").split())
    return (text if len(text) <= NAME_CUT else text[:NAME_CUT - 1] + "…") or "…"


def helper_env():
    """The environment for our own helpers. Steam sets the first two for the game: with its libraries they may not start"""
    return {k: v for k, v in os.environ.items() if k not in ("LD_PRELOAD", "LD_LIBRARY_PATH")}


# ---- What the files say

def folder():
    return os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "caelestia4/gpu-turn")


def read(name):
    try:
        with open(os.path.join(folder(), name), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError, RecursionError):
        return None
    return data if isinstance(data, dict) else None


def write(name, data):
    """By rename: a reader finds all of it or the one before"""
    new = os.path.join(folder(), f".{name}.{os.getpid()}")
    try:
        with open(new, "w", encoding="utf-8") as f:
            json.dump(data, f)
        os.rename(new, os.path.join(folder(), name))
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(new)
        raise


def remove(name):
    with contextlib.suppress(OSError):
        os.unlink(os.path.join(folder(), name))


def switch():
    """On (True), off (False), or None when config.json can't be read"""
    path = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "illogical-impulse/config.json")
    try:
        with open(path, encoding="utf-8") as f:
            config = json.load(f)
    except (OSError, ValueError, RecursionError):
        return None
    try:
        return config["caelestia"]["games"]["oneHeavyApp"] is True
    except (KeyError, TypeError):
        return False


def switch_on():
    """At the start. A file that can't be read means off, but only at the third look: settings.py and nexus-profile.sh
    write over it in place, so a reader can meet half of it"""
    for attempt in range(BAD_READS):
        if attempt:
            time.sleep(0.05)
        value = switch()
        if value is not None:
            return value
    return False


def started(pid):
    """When a process started, in clock ticks since the boot. With its number that names one process for good. One that has
    ended and only waits for its parent to ask how is gone, though it is still listed: a launcher may never ask"""
    with open(f"/proc/{pid}/stat", "rb") as f:
        fields = f.read().rpartition(b")")[2].split()  # (the name before it may hold spaces and brackets)
    if fields[0] in (b"Z", b"X"):
        raise ProcessLookupError(errno.ESRCH, "it has ended")
    return int(fields[19])


def alive(entry):
    try:
        return isinstance(entry["pid"], int) and started(entry["pid"]) == entry["start"]
    except (OSError, ValueError, KeyError, TypeError, IndexError):
        return False


def holder():
    """Who has the turn. Only to be asked while the lock is held: the file may outlive its holder's turn"""
    entry = read("holder.json")
    return entry if entry and alive(entry) else None


def all_runs():
    """The run-PID.json of every `gpu-turn run` that lives, the oldest first"""
    try:
        names = [f for f in os.listdir(folder()) if re.fullmatch(r"run-\d+\.json", f)]
    except OSError:
        return []
    return sorted((r for r in map(read, names) if r and alive(r)), key=lambda r: str(r.get("since")))


def waiting():
    return [str(r.get("name")) for r in all_runs() if r.get("state") == "waiting"]


def model_server(entry):
    """Whether this holder is the watcher, for Ollama or LM Studio with a model"""
    return entry is not None and entry.get("by") == "watch" and entry.get("server") in ("ollama", "lmstudio")


def last_look(after=None):
    """The watcher's state.json: when it is one of now, or newer than the moment `after`"""
    state = read("state.json")
    at = state.get("at") if state else None
    if not isinstance(at, (int, float)) or not abs(time.time() - at) <= STATE_AGE or (after is not None and at <= after):
        return None
    return state


def heavy(state):
    jobs = state.get("heavy") if state else None
    return [j for j in jobs if isinstance(j, dict)] if isinstance(jobs, list) else []


# ---- The lock

def take_lock(name="turn.lock"):
    """The lock as an open file, or None when somebody has it. Python's files are closed on exec, so CMD never has it"""
    fd = os.open(os.path.join(folder(), name), os.O_RDWR | os.O_CREAT | os.O_CLOEXEC | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return fd
    except BlockingIOError:
        os.close(fd)
        return None
    except BaseException:
        os.close(fd)
        raise


def is_taken():
    """For status and free. The look holds a shared lock for an instant, which is why a run tries three times. So does this:
    the watcher too has the lock for an instant at each of its looks, to learn whether it is free"""
    for attempt in range(3):
        if attempt:
            time.sleep(0.05)
        if not taken_now():
            return False
    return True


def taken_now(name="turn.lock"):
    try:
        fd = os.open(os.path.join(folder(), name), os.O_RDONLY | os.O_CLOEXEC)
    except FileNotFoundError:
        return False
    try:
        fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        return False
    except BlockingIOError:
        return True
    finally:
        os.close(fd)


# ---- The notice of a waiting game

class Notice:
    """notify-send, which prints the pressed button's name and ends, or ends without a word when the notice is closed. When
    the shell is started again the notice goes with it, but notify-send waits on: lost() tells"""

    def __init__(self, title, body, buttons):
        self.server = self.find_server()
        command = ["notify-send", "-a", "Shell", "-t", str(FOR_GOOD),
                   # The shell's own hints (modules/caelestia/notifications/Notification.qml): open, with its buttons, and
                   # no Markdown, or a name with _ or * would come out changed
                   "-h", "boolean:x-caelestia4-expand:true", "-h", "boolean:x-caelestia4-plain:true"]
        for name, label in buttons:
            command += ["-A", f"{name}={label}"]
        # (notify-send reads \n, \074 and the like in the text, not in the title)
        command += ["--", title, body.replace("\\", "\\\\")]
        # If this process is killed, the notice goes too: its buttons would do nothing
        import shutil
        if shutil.which("setpriv"):
            command = ["setpriv", "--pdeathsig", "INT", "--", *command]
        # In the C locale it refuses buttons with letters outside ASCII
        self.process = subprocess.Popen(command, env={**helper_env(), "LC_ALL": "C.UTF-8"}, stdin=subprocess.DEVNULL,
                                        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.output = self.process.stdout.fileno()
        self.said = b""

    @staticmethod
    def find_server():
        """The process that shows the notices, as an entry for alive(), or None when that can't be told"""
        try:
            done = subprocess.run(["busctl", "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                   "GetConnectionUnixProcessID", "s", "org.freedesktop.Notifications"], env=helper_env(),
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=2)
            pid = int(done.stdout.split()[1])
            return {"pid": pid, "start": started(pid)}
        except (OSError, subprocess.SubprocessError, ValueError, IndexError):
            return None

    def lost(self):
        """Whether the notice went away with the process that showed it. Only a look at one file"""
        return self.server is not None and not alive(self.server)

    def answer(self):
        """To be called when there is something to read. None: not yet; else (exit code, button or "")"""
        part = os.read(self.output, 4096)
        self.said += part
        if part:
            return None
        self.process.stdout.close()
        try:
            code = self.process.wait(2)
        except subprocess.TimeoutExpired:
            self.close()
            code = 1
        return code, self.said.decode("utf-8", "replace").strip()

    def close(self):
        # SIGINT is its sign to close the notice and end. Not when that is lost: it would ask the next server to close its
        # notice of the same number, which is another one
        end(self.process, signal.SIGKILL if self.lost() else signal.SIGINT)


def end(process, how):
    """Ends one of our own helpers, never CMD"""
    with contextlib.suppress(OSError):
        process.send_signal(how)
    try:
        process.wait(1)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()


# ---- run

def exit_code(returncode):
    return returncode if returncode >= 0 else 128 - returncode


def environment():
    """The one this process got. In the C locale Python adds LC_CTYPE to it, which CMD shouldn't notice"""
    env = dict(os.environ)
    with contextlib.suppress(OSError):
        with open("/proc/self/environ", "rb") as f:
            if not any(entry.startswith(b"LC_CTYPE=") for entry in f.read().split(b"\0")):
                env.pop("LC_CTYPE", None)
    return env


def as_script(command, env):
    """A script without a #! line, for /bin/sh, as a shell or env would start it"""
    import shutil
    return ["/bin/sh", shutil.which(command[0], path=env.get("PATH")) or command[0], *command[1:]]


def become(command):
    """This process becomes CMD. It returns, with an exit code, only when CMD can't be started at all"""
    env = environment()
    for number in (signal.SIGPIPE, signal.SIGXFSZ):  # (Python ignores them, and that would be passed on)
        signal.signal(number, signal.SIG_DFL)
    try:
        try:
            os.execvpe(command[0], command, env)
        except OSError as e:
            if e.errno != errno.ENOEXEC:
                raise
            command = as_script(command, env)
            os.execve(command[0], command, env)
    except (OSError, ValueError) as e:
        say(f"gpu-turn: {shown(command[0])}: {getattr(e, 'strerror', None) or e}")
        return 127 if isinstance(e, FileNotFoundError) else 126


def name_of(command):
    folders = [f for part in command for f in STEAM_FOLDER.findall(part) if not NOT_THE_GAME.match(f)]
    return folders[-1] if folders else os.path.basename(command[0]) or command[0]


class Run:
    def __init__(self, command, name, kind, wait):
        self.command = command
        self.name = (name or name_of(command)).encode("utf-8", "replace").decode("utf-8")[:200]
        self.kind = kind or ("game" if any(os.environ.get(v) for v in GAME_LAUNCHERS) else "ai")
        self.may_wait = wait
        self.me = {}
        self.lock = None
        self.place = None  # server.lock, while this runs beside a model server (beside_model)
        self.child = None
        self.child_ended = False
        self.stopped = 0  # the signal that ended the wait
        self.wake = None
        self.notice = None
        self.notice_for = None  # what the notice says: (name, model server or None)
        self.notice_after = 0.0  # not before this time; for good (inf) once the person closed it
        self.freeing = None
        self.free_failed = False
        self.told = False
        self.unknown = 0

    def go(self):
        """Starts CMD, waits for its end and gives its exit code"""
        if not switch_on() or self.nested():
            return become(self.command)
        self.listen()
        os.makedirs(folder(), mode=0o700, exist_ok=True)
        self.me = {"v": 1, "pid": os.getpid(), "start": started(os.getpid()), "name": self.name, "kind": self.kind}
        for attempt in range(3):
            if attempt:
                time.sleep(0.05)
            if self.hold(self.take_turn()):
                return self.start("running")
            if self.beside_model():
                return self.start("beside")
        if not self.may_wait:
            say(tr("Not started: %1 is using the graphics card.", shown(self.blocker()[0] or "")))
            return NOT_NOW
        self.tell("waiting")
        how = self.wait()
        if how == "stop":
            self.leave()
            return 128 + self.stopped if self.stopped else 0
        if how == "off":
            self.leave()
            return become(self.command)
        return self.start(how)

    def nested(self):
        """Whether this is started by a program that has its turn already: it would wait for itself. That is so below any
        run that started CMD, with the turn or beside it. Its file is there as long as it runs; a dead process's file
        means that the run was killed, and its CMD, which started this, lives on"""
        pid = os.environ.get("C4_GPU_TURN", "")
        if not re.fullmatch(r"[1-9][0-9]{0,9}", pid):
            return False
        entry = read(f"run-{pid}.json")
        return bool(entry) and entry.get("pid") == int(pid) and entry.get("state") in ("running", "beside")

    # -- the files and the lock
    def tell(self, state):
        write(f"run-{os.getpid()}.json", {**self.me, "state": state, "since": int(time.time())})

    def hold(self, lock):
        if lock is None:
            return False
        self.lock = lock
        write("holder.json", {**self.me, "by": "run", "server": None, "since": int(time.time())})
        return True

    def let_go(self):
        if self.lock is not None:
            remove("holder.json")
            os.close(self.lock)
            self.lock = None

    def take_turn(self):
        """The lock. Not for an ai job while a game waits, which takes it within a second. Not when an ai job runs beside a
        model server that has just given up its turn either: that job was here first, and takes the lock itself within a
        second (take_over)"""
        if self.kind == "ai" and self.waiting_game():
            return None
        lock = take_lock()
        if lock is not None and taken_now("server.lock"):
            os.close(lock)
            return None
        return lock

    def beside_model(self):
        """For an ai job that finds the card taken: whether it may start beside the holder, since that is a model server
        and the job may well be what asks it. A model stays loaded for minutes after its last request, and the job would
        wait for the very model it wants, or be sent away.
        Still one at a time: server.lock is for the one job that does so, until it ends. None starts
        beside another program either, nor before a game that waits: jobs that keep the model loaded would keep it
        waiting for good"""
        if self.kind != "ai" or not model_server(holder()):
            return False
        place = take_lock("server.lock")
        if place is None:
            return False
        # (the holder once more: whoever gets the turn from now on sees server.lock)
        if model_server(holder()) and not self.in_use() and not any(r.get("kind") == "game" for r in self.others()):
            self.place = place
            return True
        os.close(place)
        return False

    def others(self):
        return [r for r in all_runs() if r.get("pid") != os.getpid()]

    def waiting_game(self):
        return next((r for r in self.others() if r.get("kind") == "game" and r.get("state") == "waiting"), None)

    def in_use(self):
        """What uses the card beside its holder: runs that have started, and what the watcher sees without one"""
        return [r for r in self.others() if r.get("state") != "waiting"] + [
            j for j in self.in_the_way(last_look()) if not j.get("run")]

    def blocker(self):
        """Who is in the way: (name, model server or None)"""
        entry = holder()
        if self.kind == "ai" and model_server(entry) or entry is None and taken_now("server.lock"):
            others = self.in_use()  # (the model server itself isn't what stops an ai job)
            if others:
                return others[0].get("name"), None
        entry = entry or (self.waiting_game() if self.kind == "ai" else None)  # (the card is free, but it is next)
        return (entry.get("name"), entry.get("server")) if entry else (None, None)

    def leave(self):
        """Nothing of ours stays, whether CMD has ended, never starts, or this process is about to become it"""
        # (what others read goes first, in case the rest fails: this process may live on as CMD)
        if self.me:
            remove(f"run-{os.getpid()}.json")
        self.let_go()
        if self.place is not None:
            os.close(self.place)
            self.place = None
        self.close_notice()
        if self.freeing:
            end(self.freeing, signal.SIGTERM)
            self.freeing = None

    # -- signals
    def listen(self):
        # A signal ends the wait at once: Python writes to this pipe, which the wait listens to
        self.wake, write_end = os.pipe2(os.O_CLOEXEC | os.O_NONBLOCK)
        signal.set_wakeup_fd(write_end, warn_on_full_buffer=False)
        for number in (*FORWARDED, signal.SIGINT, signal.SIGQUIT):
            # One that is ignored (nohup, a job in the background) stays so, for CMD too. The others are its own again
            # when it starts, since a function of ours can't be passed on
            if signal.getsignal(number) != signal.SIG_IGN:
                signal.signal(number, self.on_signal)
        if signal.getsignal(signal.SIGCHLD) == signal.SIG_IGN:  # (the kernel would keep CMD's exit code from us)
            signal.signal(signal.SIGCHLD, signal.SIG_DFL)

    def on_signal(self, number, _frame):
        if self.child is None:
            self.stopped = self.stopped or number
        elif number in FORWARDED:
            self.forward(number)
        # Ctrl+C and Ctrl+\ go to all of the terminal's programs, CMD included: whether it ends is its own business

    def forward(self, number):
        if not self.child_ended:
            with contextlib.suppress(OSError):
                os.kill(self.child.pid, number)

    # -- the wait
    def in_the_way(self, state):
        """The heavy apps the watcher sees that aren't this run's own. While an ai job has the turn, a model server
        counts as its own: it may well be what the job talks to"""
        return [j for j in heavy(state) if j.get("run") != os.getpid() and not (self.kind == "ai" and j.get("server"))]

    def wait(self):
        """Until it is our turn ("running", with the lock), "beside" (Start now, or a model server has the turn), "off"
        (the switch) or "stop" """
        look_at_switch = time.monotonic() + 2
        bad_reads = 0
        since = until = 0.0
        while True:
            now = time.monotonic()
            if now >= look_at_switch:
                look_at_switch = now + 2
                value = switch()
                bad_reads = bad_reads + 1 if value is None else 0
                if value is False or bad_reads >= BAD_READS:
                    return "off"
            blocker = None
            if self.lock is None:
                lock = self.take_turn()
                others = self.in_the_way(last_look())
                if lock is None:
                    if self.beside_model():
                        return "beside"
                    blocker = self.blocker()
                elif others:
                    # The turn ended, but another heavy app runs that never asked for one. The watcher takes the turn for
                    # it, and can only do so while we leave the lock alone
                    os.close(lock)
                    blocker = others[0].get("name"), others[0].get("server")
                else:
                    self.hold(lock)
                    since, until = time.time(), now + FRESH_LOOK
            if self.lock is not None:
                # The card may have been taken without a turn while we waited. The watcher's next look tells; without a
                # watcher nothing can, and we start
                state = last_look(after=since)
                others = self.in_the_way(state)
                if others:
                    self.let_go()
                    blocker = others[0].get("name"), others[0].get("server")
                elif state or now >= until:
                    return "running"
            if blocker:
                self.show(*blocker)
            pressed = self.pause(1 if self.lock is None else 0.2)
            if self.stopped or pressed == "skip":
                return "stop"
            if pressed == "start":
                self.let_go()
                return "beside"
            if pressed == "free" and not self.freeing:
                self.freeing = subprocess.Popen([sys.executable, "-I", os.path.realpath(__file__), "free"], env=helper_env(),
                                                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def pause(self, seconds):
        """Waits, less when a signal comes or the notice ends. Gives the pressed button"""
        poll = select.poll()
        poll.register(self.wake, select.POLLIN)
        if self.notice:
            poll.register(self.notice.output, select.POLLIN)
        ready = [fd for fd, _ in poll.poll(seconds * 1000)]
        if self.wake in ready:
            with contextlib.suppress(BlockingIOError):
                os.read(self.wake, 4096)
        if self.freeing and self.freeing.poll() is not None:
            # A pressed button closed the notice. It comes back when this didn't help: at once with the reason, or when
            # the game still waits after half a minute (the watcher needs some 10 s to see that the model is gone)
            self.free_failed = self.freeing.returncode == 1 or self.freeing.returncode < 0
            self.notice_after = time.monotonic() + (0 if self.free_failed else 30)
            self.freeing = None
        if not self.notice or self.notice.output not in ready:
            return None
        answer = self.notice.answer()
        if answer is None:
            return None
        self.notice = None
        code, button = answer
        if code == 0 and not button:
            self.notice_after = float("inf")
        elif code != 0:  # no notification server, or one that is just restarting
            self.notice_after = time.monotonic() + 10
            self.say_waiting(self.notice_for[0])
        return button if code == 0 else None

    def show(self, name, server):
        if not name:
            # The holder is about to write its name. If it never does, we wait for "…"
            self.unknown += 1
            if self.unknown < 3:
                return
        name = shown(name or "")
        if self.kind != "game":
            return self.say_waiting(name)
        if self.freeing or time.monotonic() < self.notice_after:
            return
        if self.notice:
            if self.notice_for == (name, server) and not self.notice.lost():
                return
            self.close_notice()  # somebody else has the card now, or the shell was started again
        body = tr("%1 is using the graphics card. The game starts by itself when that ends.", name)
        if self.free_failed:
            body = tr("Couldn't free the model. The game keeps waiting.")
            self.free_failed = False
        buttons = [("free", tr("Free the model"))] if server in ("ollama", "lmstudio") else []
        buttons += [("start", tr("Start now")), ("skip", tr("Don't start"))]
        self.notice_for = name, server
        try:
            self.notice = Notice(tr("%1 is waiting", shown(self.name)), body, buttons)
        except OSError:  # no notify-send: the wait goes on without a notice
            self.notice_after = float("inf")
            self.say_waiting(name)

    def say_waiting(self, name):
        if not self.told:
            self.told = True
            say(tr("Waiting: %1 is using the graphics card.", name))

    def close_notice(self):
        if self.notice:
            self.notice.close()
            self.notice.process.stdout.close()
            self.notice = None

    # -- CMD
    def start(self, state):
        self.close_notice()
        self.tell(state)
        env = {**environment(), "C4_GPU_TURN": str(os.getpid())}
        if self.stopped:
            self.leave()
            return 128 + self.stopped
        try:
            # close_fds=False: a file its caller opened for CMD (3<file, <(...)) is still CMD's. Ours close by themselves
            try:
                self.child = subprocess.Popen(self.command, env=env, close_fds=False)
            except OSError as e:
                if e.errno != errno.ENOEXEC:
                    raise
                self.child = subprocess.Popen(as_script(self.command, env), env=env, close_fds=False)
        except (FileNotFoundError, NotADirectoryError, PermissionError):  # CMD's own trouble, told as such
            self.leave()
            return become(self.command)
        if self.stopped:  # it came while CMD was being started
            self.forward(self.stopped)
        return self.finish()

    def take_over(self):
        """Beside a model server, until CMD ends or the server gives up the turn, which then is ours: otherwise the next
        program would start beside this one"""
        ended = os.pidfd_open(self.child.pid)
        try:
            poll = select.poll()
            poll.register(ended, select.POLLIN)
            while not poll.poll(1000):
                if self.hold(take_lock()):
                    self.tell("running")
                    return
        finally:
            os.close(ended)

    def finish(self):
        if self.place is not None and self.lock is None:
            with contextlib.suppress(Exception):  # (server.lock, or the turn, is still held then)
                self.take_over()
        # First wait without taking its exit code: until then its number can't be another process's, which forward()
        # would hit
        with contextlib.suppress(ChildProcessError):
            os.waitid(os.P_PID, self.child.pid, os.WEXITED | os.WNOWAIT)
        self.child_ended = True
        code = exit_code(self.child.wait())
        with contextlib.suppress(Exception):
            self.leave()
        return code


def run(args):
    name = kind = ""
    wait = True
    while args and args[0].startswith("-"):
        option, args = args[0], args[1:]
        if option == "--":
            break
        key, given, value = option.partition("=")
        if key in ("--name", "--kind"):
            if not given:
                value, args = (args[0], args[1:]) if args else ("", [])
            if key == "--name":
                name = value
            elif value in ("game", "ai"):
                kind = value
            else:
                say(f"gpu-turn: --kind is game or ai, not {shown(value)}")
        elif option == "--no-wait":
            wait = False
        else:
            # Not a reason to start nothing: a slip in a launch option would otherwise be a game that doesn't start, with
            # the reason where nobody looks
            say(f"gpu-turn: unknown option {shown(option)}")
    if not args:
        return usage()
    this = None
    try:
        this = Run(args, name, kind, wait)
        return this.go()
    except (Exception, SystemExit) as e:
        if this and this.child:
            return this.finish()
        if this:
            with contextlib.suppress(Exception):  # (the lock goes in any case: it is closed on exec)
                this.leave()
            if this.stopped:
                return 128 + this.stopped
        with contextlib.suppress(Exception):
            say(f"""{tr("Turn-taking doesn't work right now: starting anyway.")} ({type(e).__name__}: {shown(e)})""")
        return become(args)


# ---- status

def status(args):
    if args not in ([], ["--json"]):
        return usage()
    try:
        taken = is_taken()
    except OSError:
        taken = None
    state = last_look() if taken is not None else None
    jobs = heavy(state)
    entry = holder() if taken else None
    if taken or jobs:
        turn, code = "taken", 1
    elif state:
        turn, code = "free", 0
    else:
        turn, code = "unknown", 2
    runs = waiting()
    if args:
        text = json.dumps({"v": 1, "turn": turn, "watcher": state is not None, "holder": entry, "heavy": jobs, "waiting": runs,
                           "ollama": (state or {}).get("ollama"), "fans": (state or {}).get("fans")})
    else:
        # Fixed words, not sentences: scripts and agents read this in every language
        who = entry or (jobs[0] if jobs else None)
        lines = [f"{turn}: {shown(who.get('name'))} ({shown(who.get('kind'))})" if who else turn]
        lines += [f"waiting: {shown(n)}" for n in runs]
        fans = (state or {}).get("fans")
        if isinstance(fans, dict):
            lines.append(f"fans: {shown(fans.get('state'))}")
        text = "\n".join(lines)
    with contextlib.suppress(OSError):
        os.write(1, (text + "\n").encode("utf-8", "replace"))
    return code


# ---- free

@contextlib.contextmanager
def limit(seconds):
    """For all of a request: a socket's own limit starts again with every byte that comes"""
    def over(*_):
        raise TimeoutError(f"no answer in {seconds} s")
    signal.signal(signal.SIGALRM, over)
    signal.setitimer(signal.ITIMER_REAL, seconds)
    try:
        yield
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)


def ask_ollama(method, path, body=None):
    import http.client  # (not at the top: a run doesn't need it, and it loads OpenSSL, which Steam has its own copy of)
    with limit(FREE_LIMIT):
        connection = http.client.HTTPConnection(*OLLAMA, timeout=FREE_LIMIT)
        try:
            connection.request(method, path, body=None if body is None else json.dumps(body),
                               headers={"Content-Type": "application/json"} if body is not None else {})
            answer = connection.getresponse()
            data = answer.read()
        finally:
            connection.close()
    if answer.status != 200:
        raise OSError(f"Ollama answered {answer.status}")
    return json.loads(data)


def free(args):
    if args:
        return usage()
    entry = holder() if is_taken() else None
    server = entry.get("server") if entry else None
    try:
        if server == "ollama":
            models = [m["name"] for m in ask_ollama("GET", "/api/ps").get("models") or []]
            for model in models:
                ask_ollama("POST", "/api/generate", {"model": model, "keep_alive": 0})
        elif server == "lmstudio":
            import shutil
            lms = shutil.which("lms") or os.path.expanduser("~/.lmstudio/bin/lms")
            subprocess.run([lms, "unload", "--all"], env=helper_env(), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           timeout=FREE_LIMIT, check=True)
        else:
            say("gpu-turn: no model server has the graphics card")
            return 2
    except Exception as e:
        say(f"gpu-turn: {shown(e)}")
        return 1
    return 0


def usage():
    say("\n".join(line for line in __doc__.splitlines() if line.startswith("  gpu-turn ")))
    return 2


def main(args):
    command, rest = (args[0], args[1:]) if args else ("", [])
    if command == "ready":  # for the launcher: this file is whole and Python can read it
        print("ready")
        return 0
    return {"run": run, "status": status, "free": free}.get(command, lambda _: usage())(rest)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
