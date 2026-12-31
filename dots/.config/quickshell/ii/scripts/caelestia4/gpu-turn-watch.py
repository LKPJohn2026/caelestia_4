#!/usr/bin/env python3
"""caelestia4: one heavy app at a time on the graphics card, the part that watches (caelestia4-gpu-turn.service, which the
shell starts while caelestia.games.oneHeavyApp is on). The command `gpu-turn` makes a new game or AI job wait; this
script sees what was started without it.

Usage: python3 -I gpu-turn-watch.py          (the service)
       python3 -I gpu-turn-watch.py --thaw   (after the service's end, however it came: lets Ollama go on)

Every 3 seconds it looks at Hyprland's windows and at the card's processes (NVML) and
  - holds the turn (an flock on turn.lock) for a game or an AI model that was started without gpu-turn, so that the next
    one waits. The lock decides; the JSON files beside it only say who and what;
  - asks for full fans (caelestia.games.fansFull) while something heavy works: an open connection to root's fan server
    is the request, so a watcher that dies has already taken it back;
  - pauses Ollama while a game has the turn, if it has no model loaded and nobody is connected to it: requests that come
    then wait and are answered afterwards;
  - says once when two heavy apps share the card.
It never stops, kills or unloads anything, and the only thing it ever freezes is that idle Ollama server. When a part
is missing (no NVIDIA driver, no Hyprland, no fan server) it sees less and so holds back less, never more.

decide() is where everything is decided: what was seen, the clock and what it remembered go in, what to do comes out.
It touches nothing, so tools/tests/gpu-turn-watch can go through a day without a card. The classes below it do the
touching. No card, board, monitor or program of one computer is named here.
"""
import ctypes
import fcntl
import importlib.util
import itertools
import json
import os
import re
import select
import shutil
import signal
import socket
import stat
import subprocess
import sys
import threading
import time
import unicodedata

LOOK = 3.0            # seconds between two looks
LIMIT = 2.0           # for each request to something else; the service's watchdog (30 s) is for what this can't catch
GIB = 1 << 30
AI_BYTES = 2 * GIB    # card memory of a job's compute processes from which it is an AI job, in two looks in a row
EXE_BYTES = 1 * GIB   # card memory from which a window named after a Windows program is a game
LOAD = 20             # percent of the card from which an AI job is working and not only loaded
GONE = 10.0           # a job that hasn't been heavy for this long has given up the turn
TWO = 10.0            # two at once for this long are worth a notice
FANS_UP = 20.0        # working for this long, before the fans go up
FANS_DOWN = 60.0      # without work for this long, before they go back
OFF = 10.0            # the switch off for this long, by a file that can be read, ends the service
SAID = 0.5            # the shell stops the service at once and writes the switch into the file up to this much later
AGAIN = 10.0          # a notice whose server went away is shown again after this
FOR_GOOD = 24 * 86400 * 1000  # ms, for a notice, as in gpu-turn.py: the shell's popups take 0 as "the usual time", 5 s
BEAT = 8.0            # a sign of life for the fan server at the first look after this (it is due every 10 s)
OLLAMA_PORT = 11434   # Ollama's usual one, for when its own sockets can't be read
UNIT = "ollama.service"

PROC = "/proc"
CGROUPS = "/sys/fs/cgroup"
FANS_SOCKET = "/run/caelestia4-fans.sock"

# The desktop itself and what is always there. A program can have a build for each processor (voxtype-avx512), which is
# what /proc/PID/exe names, so the name it was started with is looked at too
NEVER = re.compile(r"(qs|quickshell|Hyprland|Xwayland|voxtype(-[\w.]+)?|obs)")
# Chromium's names for its own child processes. An AI script may have a --type= of its own (`train.py --type=lora`)
CHILD = re.compile(r"--type=(gpu-process|renderer|utility|zygote|broker|sandbox-ipc|crashpad-handler|ppapi.*|nacl.*)")
LM_STUDIO = re.compile(r"\.?lm[-_ ]?studio([-_ .].*)?|\.mount_LM[-_ ]?Stu.*", re.IGNORECASE)
INTERPRETER = re.compile(r"(python[0-9.]*|node|electron[0-9]*)")
# Script names that say nothing: the folder they were started in does (ComfyUI is `python main.py`)
SCRIPT = re.compile(r"(__main__|main|app|run|server|launch|webui|start|cli)\.py")
STEAM_FOLDER = re.compile(r"[/\\]steamapps[/\\]common[/\\]([^/\\]+)")
STEAM_TOOL = re.compile(r"Proton|SteamLinuxRuntime")


# ---- what is what: only looks at its arguments

def clean(name):
    """A program's or window's name as it may be shown: any app chooses its own, so no control characters or marks that
    turn the text's direction, and not longer than a line"""
    kept = "".join(" " if c.isspace() else c for c in str(name) if c.isspace() or unicodedata.category(c)[0] != "C")
    return " ".join(kept.split())[:60]


def base(path):
    return path.rsplit("/", 1)[-1]


def never(process):
    """The desktop's own programs, and the child processes of Chromium and Electron. Those write over their command
    line, which leaves one text with spaces instead of a list"""
    args = process["args"]
    if NEVER.fullmatch(base(process["exe"])) or (args and NEVER.fullmatch(base(args[0]))):
        return True
    return any(CHILD.fullmatch(a) for a in (args[0].split() if len(args) == 1 else args))


def tagged(window):
    """Whether hypr/hyprland/gaming.lua, or a rule of the user's, says it is a game (a rule's tag ends in *)"""
    tags = window.get("tags")
    tags = re.split(r"[\s,]+", tags) if isinstance(tags, str) else tags if isinstance(tags, list) else []
    return "game" in tags or "game*" in tags


def is_exe(window):
    return str(window.get("class") or "").lower().endswith(".exe")


def above(pid, processes):
    """pid and the processes above it, as far as they are known"""
    chain = []
    while pid in processes and pid not in chain:
        chain.append(pid)
        pid = processes[pid]["ppid"]
    return chain


def steam_app(process):
    args = process["args"]
    if args and base(args[0]) == "reaper" and "SteamLaunch" in args:
        return next((a[6:] for a in args if re.fullmatch(r"AppId=\d+", a)), None)
    return None


def is_game(run):
    """A `gpu-turn run --kind game` whose program has started: somebody said so, whatever its window looks like. Hyprland's
    rules know Steam's games, Windows programs and Minecraft, not every native game of Lutris or Heroic"""
    return run["kind"] == "game" and run["state"] != "waiting"


def unit_of(process):
    units = [part for part in process["cgroup"].split("/") if part.endswith((".service", ".scope"))]
    return f"unit:{units[-1]}" if units else None


def job_of(pid, processes, runs):
    """What a process belongs to: a `gpu-turn run` above it, else the game Steam started, else its systemd unit"""
    chain = above(pid, processes)
    for p in chain:
        if p in runs:
            return f"run:{p}"
    app = next(filter(None, (steam_app(processes[p]) for p in chain)), None)
    if app:
        # Steam's reaper adopts what a game leaves behind, also from below a `gpu-turn run` in the launch options
        for run in runs:
            if any(steam_app(processes[p]) == app for p in above(run, processes)):
                return f"run:{run}"
        return f"steam:{app}"
    return unit_of(processes[pid]) or f"pid:{pid}"


def server_of(key, members, processes):
    """The model server a job is, which `gpu-turn free` can ask to let go of its model"""
    if key == f"unit:{UNIT}" or any(base(processes[p]["exe"]) == "ollama" for p in members):
        return "ollama"
    for p in members:
        paths = [processes[p]["exe"], *processes[p]["args"][:1]]
        # A script's own path, but no other argument: a program that reads a model from LM Studio's folder isn't it
        if INTERPRETER.fullmatch(base(processes[p]["exe"])):
            paths += [a for a in processes[p]["args"][1:2] if not a.startswith("-")]
        if any(LM_STUDIO.fullmatch(part) for path in paths for part in path.split("/")):
            return "lmstudio"
    return None


def program_name(process):
    args = process["args"]
    name = base(process["exe"]) or (base(args[0]) if args else "")
    if INTERPRETER.fullmatch(name):
        script = next((a for a in args[1:] if a.endswith(".py")), "")
        if script and SCRIPT.fullmatch(base(script)):
            return base(os.path.dirname(os.path.join(process.get("cwd") or "", script))) or base(script)
        if script:
            return base(script)
        if "-m" in args[:-1]:
            return args[args.index("-m") + 1]
    return name


def game_name(windows, members, processes):
    for p in members:
        for q in above(p, processes):
            found = [n for a in processes[q]["args"] for n in STEAM_FOLDER.findall(a) if not STEAM_TOOL.match(n)]
            if found:
                return found[-1]
    window = windows[0]
    name = str(window.get("class") or "")
    if is_exe(window):
        return name[:-4]
    return window.get("title") or name if not name or name.startswith("steam_app_") else name


def group(look):
    """{key: job} of everything that has a game's window, is on the card or was started as a game, heavy or not"""
    processes, runs, card = look["processes"], look["runs"], look["card"] or {}
    compute, graphics, load = (card.get(k) or {} for k in ("compute", "graphics", "load"))
    windows = [w for w in look["windows"] or [] if tagged(w) and w.get("pid") in processes]
    jobs, new = {}, lambda: {"members": [], "compute": 0, "memory": 0, "load": 0, "windows": [], "chosen": []}
    for pid in sorted({*compute, *graphics, *load, *(w["pid"] for w in windows)}):
        if pid not in processes or never(processes[pid]):
            continue
        key = job_of(pid, processes, runs)
        job = jobs.setdefault(key, new())
        job["members"].append(pid)
        job["compute"] += compute.get(pid, 0)
        job["memory"] += max(compute.get(pid, 0), graphics.get(pid, 0))
        job["load"] += load.get(pid, 0)
        job["windows"] += [w for w in windows if w["pid"] == pid]
    for pid in [p for p, r in runs.items() if is_game(r)]:
        job = jobs.setdefault(f"run:{pid}", new())
        job["chosen"] = job["members"][:]
        # Wine starts programs so that they are below nobody. A game's window in the unit this run is in, while it has none
        # of its own, is its game and not a second one
        away = unit_of(processes[pid]) if pid in processes else None
        if not job["windows"] and away in jobs and jobs[away]["windows"]:
            for k, v in jobs.pop(away).items():
                job[k] = job[k] + v
    for key, job in jobs.items():
        run = runs[int(key[4:])] if key.startswith("run:") else None
        # Under plain Wine every program has the tag, a music player too; a game also fills the card
        job["windows"] = [w for w in job["windows"] if not is_exe(w) or job["memory"] >= EXE_BYTES]
        job["game"] = bool(job["windows"]) or bool(run and is_game(run))
        job["run"] = run
        job["server"] = None if run or job["game"] else server_of(key, job["members"], processes)
        # Only the job's own: a job is known again by them when its key changes (its `gpu-turn run` was killed)
        job["pids"], job["chosen"] = ({(p, processes[p]["start"]) for p in job[k]} for k in ("members", "chosen"))
        if run:
            name = run["name"]
        elif job["game"]:
            name = game_name(job["windows"], job["members"], processes)
        elif job["server"]:
            name = {"ollama": "Ollama", "lmstudio": "LM Studio"}[job["server"]]
        else:
            name = program_name(processes[max(job["members"], key=lambda p: compute.get(p, 0))])
        job["name"] = clean(name) or "?"
    return jobs


FIRST = {"windows": [], "jobs": {}, "turn": None, "free": False, "pairs": {}, "told": {}, "fullscreen": [], "covered": False,
         "open": False, "ask": 0.0, "streak": None, "missed": 0, "worked": 0.0, "up": False}


def decide(look, now, wall, old):
    """What to do after one look. look: windows (None: no answer; "away" in one: on a workspace no monitor shows),
    processes, card (None: no NVML), runs ({pid: its run-PID.json}), lock ("mine", "free" or "other"), holder (holder.json,
    when another has the lock), waiting (requests that Ollama hasn't taken) and events ("let": the button, "busy": Ollama got a model while it was being paused, "lost":
    the notice about Ollama has gone without anybody closing it).
    now is the monotonic clock, wall the time of day, old what the last call returned as new (at first: FIRST).
    Returns (do, new) and changes neither look nor old."""
    # No answer from Hyprland is not an answer without the game: what it showed last counts for as long as those processes
    # live. A game that was never seen does need an answer
    windows = old["windows"]
    if look["windows"] is not None:
        windows = [(w, look["processes"][w["pid"]]["start"]) for w in look["windows"] if tagged(w) and w.get("pid") in look["processes"]]
    jobs = group({**look, "windows": [w for w, start in windows if look["processes"].get(w["pid"], {}).get("start") == start]})

    # ---- which are heavy, and since when
    known, heavy, renamed = {}, [], {}
    for key, job in jobs.items():
        was = old["jobs"].get(key)
        was_key = key if was and was["entry"] else next(
            (k for k, b in old["jobs"].items() if k not in jobs and b["pids"] & job["pids"]), key)
        was = old["jobs"].get(was_key)
        if was and was_key != key:
            renamed[was_key] = key
        big = job["compute"] >= AI_BYTES
        entry, last, played = (was["entry"], was["last"], was["played"]) if was else (None, None, None)
        # Whose gpu-turn was killed: nothing but these processes tells any more that it was started as a game
        chosen = job["chosen"] or (was["chosen"] if was else set())
        if job["game"] or chosen & job["pids"]:
            played = now
        # (the second look in a row is for a new job. One that is remembered has shown before that it is heavy)
        is_heavy = played == now or (big and bool(was) and (was["big"] or was["last"] is not None))
        if is_heavy:
            run, name, server = job["run"], job["name"], job["server"]
            kind = "game" if job["game"] else run["kind"] if run else "ai"
            if not job["game"] and played is not None and now - played < GONE:
                # One of those, or a game that uses CUDA too (DLSS) in a look that didn't see its window: a reload of
                # Hyprland's config took the tag away for a moment. As an AI job it would let Ollama load a model
                kind, name, server = "game", entry["name"], None
            entry = {"job": key, "name": name, "kind": kind, "server": server, "since": entry["since"] if entry else int(wall),
                     "run": run["pid"] if run else None}
            last = now
            heavy.append(entry)
        elif last is not None and now - last >= GONE:
            entry = last = played = None
            chosen = set()
        known[key] = {"pids": job["pids"], "big": big, "entry": entry, "last": last, "played": played, "chosen": chosen}
    for key, was in old["jobs"].items():  # a heavy job is remembered for a while: one missed look changes nothing
        if key not in known and key not in renamed and was["last"] is not None and now - was["last"] < GONE:
            known[key] = was
    heavy.sort(key=lambda e: (e["since"], e["job"]))
    remembered = {k for k, j in known.items() if j["entry"]}

    # ---- whose turn it is
    turn, holder = None, look["holder"]
    if look["lock"] != "other":
        turn = renamed.get(old["turn"], old["turn"]) if look["lock"] == "mine" else None
        if turn not in remembered:
            # A job below a `run` is that run's to hold the lock for. Only one that chose to start beside the other
            # hasn't got it, and one whose gpu-turn failed: that one shows when the lock stays free
            turn = next((e["job"] for e in heavy if not e["run"] or look["lock"] == "mine" or old["free"]
                         or look["runs"][e["run"]]["state"] == "beside"), None)
        holder = known[turn]["entry"] if turn else None
    asking = {p for p, r in look["runs"].items() if r["state"] == "beside" and r["kind"] == "ai"}  # the AI jobs beside one
    if turn is None and holder and holder["kind"] == "ai":
        # The script that has the turn may be the one that asks the model server
        asking.add(holder["pid"])
        heavy = [{**e, "run": holder["pid"]} if e["server"] and not e["run"] else e for e in heavy]

    # ---- Ollama waits for a game, unless it was let go once: then it stays open until the game's turn ends
    game = bool(holder) and holder["kind"] == "game"
    is_open = game and (old["open"] or bool(look["events"] & {"let", "busy"}))
    pause = game and not is_open

    # ---- notices, never over a game that has the whole screen
    # fullscreen: the processes of such windows. One stays a game's, tag or not, until it is smaller. covered: whether one
    # of them is on a screen now. A game keeps its full screen while somebody works on another workspace, and there a
    # notice covers nothing, and is the only thing that says why Ollama doesn't answer
    fullscreen, covered = old["fullscreen"], old["covered"]
    if look["windows"] is not None:
        games = {p for p, r in look["runs"].items() if is_game(r)}
        full = [w for w in look["windows"] if w.get("fullscreen") == 2 and
                (tagged(w) or w.get("pid") in old["fullscreen"] or games & set(above(w.get("pid"), look["processes"])))]
        fullscreen, covered = [w.get("pid") for w in full], any(not w.get("away") for w in full)
    # Nobody needs to be told of a game that somebody started beside another (Start now). An AI job gets there by itself, and
    # only beside a model server, which it may be asking: a third program is news. While the server has its model, its own
    # pair with that third one says so
    server = any(e["server"] for e in heavy)
    beside = {p for p, r in look["runs"].items() if r["state"] == "beside" and (r["kind"] == "game" or server)}
    # Such a job and the model server are one party for a third program: the server loads and unloads its model every few
    # minutes, and each time it would be a new pair with the same news. So no notice while the other one's is there
    party = {e["job"] for e in heavy if e["server"] or e["run"] in asking} if asking else set()
    pairs, show = {}, []
    before = {frozenset(renamed.get(k, k) for k in p): since for p, since in old["pairs"].items()}
    told = {}
    for pair, of_game in old["told"].items():
        # A model server loads and unloads all the time beside the same game, and that is still the same pair
        pair = frozenset(renamed.get(k, k) for k in pair)
        of_game = {renamed.get(k, k) for k in of_game}
        if (of_game or pair) <= remembered:
            told[pair] = of_game
    for a, b in itertools.combinations(heavy, 2):
        if (a["run"] or a["job"]) == (b["run"] or b["job"]) or a["run"] in beside or b["run"] in beside:
            continue
        pair = frozenset((a["job"], b["job"]))
        pairs[pair] = before.get(pair, now)
        said = pair in told or any(pair - {one} | {other} in told for one in pair & party for other in party)
        if now - pairs[pair] >= TWO and not said and not covered:
            told[pair] = {e["job"] for e in (a, b) if e["kind"] == "game"}
            show.append({"id": pair, "text": "two", "names": [a["name"], b["name"]]})
    # Once in a game, but a restart of the shell takes the notice along, and then nothing would say why a request waits
    ask = 0.0 if not pause else now + AGAIN if "lost" in look["events"] else old["ask"]
    if pause and look["waiting"] and now >= ask and not covered:
        ask = float("inf")
        show.append({"id": "ollama", "text": "ollama", "names": [holder["name"]]})
    still = {p for p in told if p <= remembered} | ({"ollama"} if pause else set())

    # ---- the fans: work without a break raises them, and only a long pause lets them down, so they don't jump
    working = any(e["kind"] == "game" for e in heavy) or any(
        j["load"] >= LOAD and (known[k]["last"] == now or (j["run"] and j["run"]["state"] != "waiting"))
        for k, j in jobs.items())
    streak, missed, worked = old["streak"], old["missed"], old["worked"]
    if working:
        streak, missed, worked = now if streak is None else streak, 0, now
    else:
        missed += 1
        if missed > 1:
            streak = None
    if old["up"]:
        up = now - worked < FANS_DOWN
    else:
        up = working and now - streak >= FANS_UP

    do = {"heavy": heavy, "holder": holder, "turn": turn, "pause": pause, "show": show, "still": still,
          "waiting": [r["name"] for r in look["runs"].values() if r["state"] == "waiting"],
          "fans": "up" if up else "soon" if streak is not None else "off"}
    new = {"windows": windows, "jobs": known, "turn": turn, "free": look["lock"] == "free" and turn is None, "pairs": pairs, "told": told,
           "fullscreen": fullscreen, "covered": covered, "open": is_open, "ask": ask, "streak": streak, "missed": missed,
           "worked": worked, "up": up}
    return do, new


# ---- /proc

def read(path, limit=1 << 16):
    try:
        with open(path, "rb") as f:
            return f.read(limit).decode("utf-8", "replace")
    except OSError:
        return ""


def stat_of(pid):
    """(parent, start time) of a process, or None: also for one that has ended and only waits for its parent to ask how (a
    launcher may never do that, and its game would go on for ever). Its name can hold anything, so the fields count from
    the last )"""
    try:
        fields = read(f"{PROC}/{pid}/stat").rsplit(")", 1)[1].split()
        return None if fields[0] in ("Z", "X") else (int(fields[1]), int(fields[19]))
    except (IndexError, ValueError):
        return None


def link(path):
    try:
        # After an update the file a program runs from is gone, and the link says so
        return os.readlink(path).removesuffix(" (deleted)").encode("utf-8", "surrogateescape").decode("utf-8", "replace")
    except OSError:
        return ""


def read_process(pid):
    parent = stat_of(pid)
    if parent is None:
        return None
    args = read(f"{PROC}/{pid}/cmdline").rstrip("\0").split("\0")
    args = args if args != [""] else []
    return {"ppid": parent[0], "start": parent[1], "args": args, "exe": link(f"{PROC}/{pid}/exe") or "".join(args[:1]),
            "cwd": link(f"{PROC}/{pid}/cwd"), "cgroup": read(f"{PROC}/{pid}/cgroup").strip().rsplit("::", 1)[-1]}


def read_processes(pids):
    """These processes and all above them: that is a few dozen files, not the whole of /proc"""
    found = {}
    for pid in pids:
        while isinstance(pid, int) and pid > 1 and pid not in found:
            process = read_process(pid)
            if process is None:
                break
            found[pid] = process
            pid = process["ppid"]
    return found


# ---- the folder both sides meet in

def write_json(path, value):
    """Whole or not at all. These files only inform, so a full disk stops nothing"""
    new = f"{path}.{os.getpid()}"
    try:
        with open(new, "w", encoding="utf-8") as f:
            json.dump(value, f)
        os.replace(new, path)
    except OSError:
        remove(new)


def remove(path):
    try:
        os.unlink(path)
    except OSError:
        pass


def read_entry(path):
    """A holder.json or run-PID.json, checked, or None: also when its process has ended"""
    try:
        d = json.loads(read(path))
        pid, start, since = int(d["pid"]), int(d["start"]), int(d["since"])
        known = stat_of(pid)
        if d["v"] != 1 or not known or known[1] != start or d["kind"] not in ("game", "ai"):
            return None
        return {"v": 1, "pid": pid, "start": start, "name": clean(d["name"]) or "?", "kind": d["kind"], "since": since,
                "by": "watch" if d.get("by") == "watch" else "run", "state": d.get("state"),
                "server": d.get("server") if d.get("server") in ("ollama", "lmstudio") else None}
    except (ValueError, KeyError, TypeError, OverflowError, RecursionError):
        return None


def runtime_folder():
    path = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "caelestia4", "gpu-turn")
    os.makedirs(path, mode=0o700, exist_ok=True)
    st = os.lstat(path)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid():
        raise OSError(f"{path} isn't a folder of this user")
    os.chmod(path, 0o700)
    return path


def try_lock(path):
    """The open lock file, or None while another has it. Python opens files so that no child inherits them"""
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return fd
    except OSError:
        os.close(fd)
        return None


class Turn:
    """turn.lock and holder.json"""

    def __init__(self, folder):
        self.lock, self.file, self.fd, self.held, self.written = f"{folder}/turn.lock", f"{folder}/holder.json", None, False, None

    def probe(self):
        """"mine", "other", or "free": then it is ours from here to keep(), a moment later. Nothing else than having it
        tells whether it is free, and `gpu-turn run` tries three times because of this moment"""
        if self.held:
            return "mine"
        try:
            self.fd = try_lock(self.lock)
        except OSError:
            self.fd = None
        return "other" if self.fd is None else "free"

    def holder(self):
        return read_entry(self.file)

    def keep(self, entry):
        """Goes on holding the lock for this job, or lets it go"""
        if self.fd is None:
            return None
        if entry is None:
            if self.held:
                remove(self.file)  # before the lock: afterwards it could be the next holder's
            os.close(self.fd)
            self.fd, self.held, self.written = None, False, None
            return None
        self.held = True
        holder = {"v": 1, "pid": os.getpid(), "start": stat_of(os.getpid())[1], "name": entry["name"], "kind": entry["kind"],
                  "by": "watch", "server": entry["server"], "since": entry["since"]}
        if holder != self.written:
            write_json(self.file, holder)
            self.written = holder
        return holder


# ---- Hyprland and the card

class Hyprland:
    def look(self):
        """The windows, or None. One in full screen has "away" when no monitor shows its workspace; when that can't be told
        it counts as shown. (Its own "visible" is true on every workspace)"""
        windows = self.ask(b"j/clients")
        if not isinstance(windows, list):
            return None
        windows = [w for w in windows if isinstance(w, dict) and isinstance(w.get("pid"), int)]
        if any(w.get("fullscreen") == 2 for w in windows):
            # By the name: a special workspace has no number, and a monitor without one on it says ""
            monitors = self.ask(b"j/monitors")
            shown = {self.name(m.get(key)) for m in (monitors if isinstance(monitors, list) else []) if isinstance(m, dict)
                     for key in ("activeWorkspace", "specialWorkspace")} - {""}
            for w in windows:
                name = self.name(w.get("workspace"))
                w["away"] = bool(shown and name) and name not in shown
        return windows

    @staticmethod
    def name(workspace):
        return str(workspace.get("name") or "") if isinstance(workspace, dict) else ""

    def ask(self, what):
        """Its answer, or None. Straight from its socket: hyprctl would be a new process every 3 seconds"""
        run = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "hypr")
        end, answer = time.monotonic() + LIMIT, b""
        try:
            with socket.socket(socket.AF_UNIX) as s:
                s.settimeout(LIMIT)
                s.connect(f"{run}/{os.environ.get('HYPRLAND_INSTANCE_SIGNATURE', '')}/.socket.sock")
                s.sendall(what)
                while part := s.recv(1 << 16):
                    answer += part
                    s.settimeout(max(0.01, end - time.monotonic()))
            return json.loads(answer)
        except (OSError, ValueError, RecursionError):
            return None


class Card:
    """NVML, the library nvidia-smi is made of. Without it, or while it doesn't answer: None"""
    MISSING = (1 << 64) - 1  # NVML's "not known" for a process's memory
    TOO_SMALL, NOT_FOUND = 7, 6

    class Process(ctypes.Structure):
        _fields_ = [("pid", ctypes.c_uint), ("memory", ctypes.c_ulonglong), ("gi", ctypes.c_uint), ("ci", ctypes.c_uint)]

    class Sample(ctypes.Structure):
        _fields_ = [("pid", ctypes.c_uint), ("time", ctypes.c_ulonglong), ("load", ctypes.c_uint),
                    ("memory", ctypes.c_uint), ("encoder", ctypes.c_uint), ("decoder", ctypes.c_uint)]

    def __init__(self):
        self.lib, self.thread, self.again = None, None, 0.0

    def look(self):
        # In a thread of its own: a call into the driver has no time limit, and one that hangs must not take the rest along
        if self.thread and self.thread.is_alive():
            return None
        box = []
        self.thread = threading.Thread(target=lambda: box.append(self.read()), daemon=True)
        self.thread.start()
        self.thread.join(LIMIT)
        return box[0] if box else None

    def read(self):
        try:
            if self.lib is None:
                if time.monotonic() < self.again:
                    return None
                self.again = time.monotonic() + 60  # no driver, or one that was just updated
                lib = ctypes.CDLL("libnvidia-ml.so.1")
                if lib.nvmlInit_v2() != 0:
                    return None
                self.lib = lib
            seen = self.all_cards(self.lib)
            if seen is None:
                self.lib.nvmlShutdown()
                self.lib = None
            return seen
        except (OSError, AttributeError):  # no such library, or an old one without these functions
            self.lib = None
            return None

    def all_cards(self, lib):
        count = ctypes.c_uint()
        if lib.nvmlDeviceGetCount_v2(ctypes.byref(count)) != 0:
            return None
        seen = {"compute": {}, "graphics": {}, "load": {}}
        for i in range(count.value):
            card = ctypes.c_void_p()
            if lib.nvmlDeviceGetHandleByIndex_v2(i, ctypes.byref(card)) != 0:
                return None
            for kind, call in (("compute", lib.nvmlDeviceGetComputeRunningProcesses_v3),
                               ("graphics", lib.nvmlDeviceGetGraphicsRunningProcesses_v3)):
                rows = self.rows(self.Process, lambda n, rows: call(card, n, rows))
                if rows is None:
                    return None
                for p in rows:
                    seen[kind][p.pid] = seen[kind].get(p.pid, 0) + (0 if p.memory == self.MISSING else p.memory)
            # The samples since the last look, by the time of day: counted from now each time, not from the last sample,
            # which would be in the future after the clock was set back
            since = ctypes.c_ulonglong(max(0, int((time.time() - LOOK - 1) * 1e6)))
            for p in self.rows(self.Sample, lambda n, rows: lib.nvmlDeviceGetProcessUtilization(card, rows, n, since)) or []:
                if p.load <= 100:
                    seen["load"][p.pid] = max(seen["load"].get(p.pid, 0), p.load)
        return seen

    def rows(self, kind, call):
        size = 256
        for _ in range(3):
            count, rows = ctypes.c_uint(size), (kind * size)()
            result = call(ctypes.byref(count), rows)
            if result == 0:
                return rows[:min(count.value, size)]
            if result == self.NOT_FOUND:
                return []
            if result != self.TOO_SMALL:
                return None
            size = max(size, count.value) * 2
        return None


# ---- Ollama

class Ollama:
    """Pausing the user's ollama.service: `systemctl --user freeze` stops its processes where they are, and the kernel
    keeps new connections waiting. Only when it is one process: with a model there is a second one, and freezing that
    would keep the card's memory for nothing. And only while nobody is connected: without a model it may still be at work,
    with a download or with an answer it passes on from another computer, and nothing that works is ever frozen. The file ollama-paused is there before the freeze and until the thaw has
    worked, so whatever ends this script, the next one (or --thaw) knows"""

    def __init__(self, folder):
        self.file, self.group, self.absent, self.ports = f"{folder}/ollama-paused", "", False, set()

    @property
    def paused(self):
        return os.path.lexists(self.file)

    def systemctl(self, *args):
        """Its output, or None when it failed or took too long"""
        try:
            done = subprocess.run(["systemctl", "--user", *args], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, timeout=LIMIT, check=False)
        except (OSError, subprocess.SubprocessError):
            return None
        return done.stdout.decode("utf-8", "replace") if done.returncode == 0 else None

    def show(self):
        lines = (self.systemctl("show", UNIT, "-p", "LoadState,ActiveState,FreezerState,ControlGroup") or "").splitlines()
        return dict(line.split("=", 1) for line in lines if "=" in line)

    def pids(self):
        return [p for folder, _, _ in os.walk(CGROUPS + self.group) for p in read(f"{folder}/cgroup.procs", 1 << 20).split()]

    def processes(self):
        """How many processes the unit has; 0 also when that can't be read"""
        return len(self.pids())

    def sockets(self):
        """(port here, state, what waits in its receive queue, socket number) of every TCP socket. An Ollama for the whole
        network (OLLAMA_HOST=0.0.0.0) has an IPv6 one, which takes both kinds of connection"""
        for name in ("tcp", "tcp6"):
            for line in read(f"{PROC}/net/{name}", 1 << 22).splitlines()[1:]:
                field = line.split()
                try:
                    yield int(field[1].rsplit(":", 1)[1], 16), field[3], int(field[4].split(":")[1], 16), field[9]
                except (IndexError, ValueError):
                    continue

    def find_ports(self):
        """Where it listens: its own sockets say, since OLLAMA_HOST can name any port. When they can't be read: the usual
        port, if somebody listens there. Empty when that can't be told"""
        own = set()
        for pid in self.pids():
            try:
                own |= {link(f"{PROC}/{pid}/fd/{f}") for f in os.listdir(f"{PROC}/{pid}/fd")}
            except OSError:
                continue
        listening = [(port, f"socket:[{number}]" in own) for port, state, _, number in self.sockets() if state == "0A"]
        return {port for port, its in listening if its} or {port for port, _ in listening if port == OLLAMA_PORT}

    def connected(self):
        """Whether somebody's connection is open that it has taken (one that still waits for that has no number yet). It
        may be idle: a client can keep it for the next request. That can't be told from here, so it counts"""
        return any(port in self.ports and state == "01" and number != "0" for port, state, _, number in self.sockets())

    def follow(self, pause):
        """Pauses or continues as decided. "busy" when it got a model meanwhile: then it stays open for this game"""
        if not pause:
            self.absent = False
            self.thaw()
            return None
        if self.paused:
            if self.connected():  # (it was taken in the very moment of the freeze, and the thaw failed)
                self.thaw()
                return None
            # Not one process: it was restarted, stopped, or got a model in the very moment of the freeze. Not frozen any
            # more: someone else let it go on, and that counts
            if self.group and self.processes() == 1 and read(f"{CGROUPS}{self.group}/cgroup.freeze").strip() != "0":
                return None
            self.thaw()
            return "busy"
        if self.absent:
            return None
        unit = self.show()
        self.absent = unit.get("LoadState") == "not-found"  # nothing to ask about again during this game
        self.group = unit.get("ControlGroup", "")
        # (an empty group would count the whole system)
        if unit.get("ActiveState") != "active" or not self.group.endswith("/" + UNIT) or self.processes() != 1:
            return None
        self.ports = self.find_ports()
        # Not now, but maybe at the next look: it is at work for somebody, or a request that waits would go unnoticed
        if not self.ports or self.connected():
            return None
        try:
            os.close(os.open(self.file, os.O_WRONLY | os.O_CREAT, 0o600))
        except OSError:
            return None  # nobody would know to let it go on
        if self.systemctl("freeze", UNIT) is None or self.processes() != 1:
            self.thaw()
            return "busy"
        if self.connected():
            self.thaw()
        return None

    def thaw(self):
        """True when Ollama goes on. When it doesn't work the file stays, and the next look tries again"""
        if not self.paused:
            return True
        if self.systemctl("thaw", UNIT) is None:
            # It also fails for a unit that has ended or was let go on already
            unit = self.show()
            if not unit or (unit.get("ActiveState") == "active" and unit.get("FreezerState") != "running"):
                return False
        remove(self.file)
        return True

    def waiting(self):
        """Requests nobody has taken: connections the listener hasn't accepted (its receive queue counts them), and what
        came in on a connection that was open before"""
        # (0A: listening, 01: established)
        return sum(port in self.ports and state in ("0A", "01") and queue > 0 for port, state, queue, _ in self.sockets())


# ---- the fan server and the notices

class Fans:
    """The client of root's fan server. The open connection is the request, so there is nothing to take back"""
    STATES = ("full", "partial", "failed")

    def __init__(self):
        self.socket, self.beat, self.since, self.rest, self.said, self.trouble = None, 0.0, 0.0, b"", None, False

    def follow(self, up, now):
        if not up:
            self.close()
            return
        if self.socket is None:
            try:
                self.socket = socket.socket(socket.AF_UNIX)
                self.socket.settimeout(LIMIT)
                self.socket.connect(FANS_SOCKET)
                self.socket.setblocking(False)
                self.beat, self.since = now - BEAT, now  # (a trouble before this one is over when the server answers)
            except OSError:
                self.fail()
                return
        if now - self.beat >= BEAT:
            try:
                self.socket.send(b".")
                self.beat = now
            except OSError:
                self.fail()

    def fail(self):
        self.close()
        self.trouble = True

    def close(self):
        if self.socket:
            self.socket.close()
        self.socket, self.rest, self.said, self.trouble = None, b"", None, False

    def read(self):
        try:
            data = self.socket.recv(1 << 16)
        except BlockingIOError:
            return
        except OSError:
            data = b""
        if not data:
            self.fail()
            return
        *lines, self.rest = (self.rest + data)[-(1 << 16):].split(b"\n")
        for line in lines:
            try:
                d = json.loads(line)
                gpu, board = ([int(d[k][0]), int(d[k][1])] for k in ("gpu", "board"))
                if d["state"] in self.STATES:
                    self.said = {"state": d["state"], "gpu": gpu, "board": board, "why": str(d.get("why", ""))[:40]}
                    self.trouble = False
            except (ValueError, KeyError, IndexError, TypeError, RecursionError):
                continue

    def state(self, wanted, on, now):
        """For state.json. wanted: decide()'s word"""
        if self.said:
            return self.said
        state = wanted if on and wanted == "soon" else "off"
        if on and not os.path.exists(FANS_SOCKET):
            state = "not-set-up"  # said when nothing is heavy too: that is when there is time to set it up
        elif self.trouble or (self.socket and now - self.since >= 10):
            state = "failed"
        elif self.socket:
            state = "soon"  # asked, not answered yet
        return {"state": state, "gpu": [0, 0], "board": [0, 0], "why": ""}


class Notices:
    """notify-send stays until its notice is closed, and prints the button's name. An interrupt makes it close it. It also
    stays when the notification server ends (the shell is started again) and the notice with it, so that is looked at here"""

    def __init__(self):
        self.shown, self.server = {}, None
        self.tr = None

    def text(self, wanted):
        if self.tr is None:
            self.tr = load_tr()
        tr = self.tr
        # Names come from other programs. As in gpu-turn.py's notices, no < or > that a notification server could take for
        # markup; look-alikes and not &lt;, since the shell shows this text as it is (every Command & Conquer would read
        # &amp;). And notify-send reads \n, \074 and the like in the text
        names = [n.replace("<", "‹").replace(">", "›").replace("\\", "\\\\") for n in wanted["names"]]
        if wanted["text"] == "two":
            return (tr("Two heavy apps at once"), tr("%1 and %2 share the graphics card. Close one if it gets slow.", *names), {})
        return (tr("Ollama is waiting"), tr("%1 is using the graphics card. Ollama answers when that ends.", *names),
                {"let": tr("Let Ollama run")})

    def show(self, wanted):
        title, body, buttons = self.text(wanted)
        actions = [a for name, label in buttons.items() for a in ("-A", f"{name}={label}")]
        # The shell's hint for a text that is no Markdown: a name with _ or * would come out changed
        command = ["notify-send", "-a", "Shell", "-t", str(FOR_GOOD), "-h", "boolean:x-caelestia4-plain:true",
                   *(actions or ["--wait"]), "--", title, body]
        if shutil.which("notify-send") and shutil.which("setpriv"):
            # If this process is killed, the notice goes too: nobody would hear its button any more
            command = ["setpriv", "--pdeathsig", "INT", "--", *command]
        # Not Steam's libraries, nor the service's own line to systemd. In the C locale notify-send refuses a button with
        # letters outside ASCII
        if wanted["id"] == "ollama":
            self.server = self.find_server()
        env = {k: v for k, v in os.environ.items() if k not in ("LD_PRELOAD", "LD_LIBRARY_PATH", "NOTIFY_SOCKET", "WATCHDOG_USEC")}
        try:
            self.shown[wanted["id"]] = subprocess.Popen(command, env={**env, "LC_ALL": "C.UTF-8"}, stdin=subprocess.DEVNULL,
                                                        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        except OSError:
            pass  # without notify-send there is no notice, and nothing depends on one

    def find_server(self):
        """The process that shows the notices, as (pid, start time), or None when that can't be told"""
        try:
            done = subprocess.run(["busctl", "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                   "GetConnectionUnixProcessID", "s", "org.freedesktop.Notifications"], stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=LIMIT, check=False)
            pid = int(done.stdout.split()[1])
            return pid, stat_of(pid)[1]
        except (OSError, subprocess.SubprocessError, ValueError, IndexError, TypeError):
            return None

    def lost(self):
        """Whether the notice about Ollama went away with its server. Only a look at one file, so it can be at every look"""
        if "ollama" not in self.shown or not self.server or (stat_of(self.server[0]) or (0, 0))[1] == self.server[1]:
            return False
        # Not an interrupt: it would ask the next server to close its notice of the same number, which is another one
        process = self.shown.pop("ollama")
        process.kill()
        self.end(process)
        return True

    def files(self):
        return {p.stdout.fileno(): p for p in self.shown.values()}

    def read(self, process):
        """What came of a notice that is over: its button, "lost" when it was the one about Ollama and nobody closed it
        (notify-send fails when there is no notification server), or nothing"""
        answer = os.read(process.stdout.fileno(), 200).decode("utf-8", "replace").strip()
        ollama = self.shown.get("ollama") is process
        self.shown = {k: p for k, p in self.shown.items() if p is not process}
        self.end(process)
        return answer or ("lost" if ollama and process.returncode else "")

    def end(self, process):
        process.stdout.close()
        try:
            process.wait(0.5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()

    def close(self, keep=()):
        """Closes those that aren't true any more"""
        for key in [k for k in self.shown if k not in keep]:
            process = self.shown.pop(key)
            process.send_signal(signal.SIGINT)
            self.end(process)


def load_tr():
    """The shell's translations (tr.py says why it is loaded by its path). Without them the texts are English"""
    try:
        spec = importlib.util.spec_from_file_location("c4_tr", os.path.join(os.path.dirname(os.path.realpath(__file__)), "tr.py"))
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module.tr
    except Exception:  # noqa: BLE001 (whatever is wrong with it, the notice still has something to say)
        return lambda text, *args: re.sub(r"%([1-9])", lambda m: str(args[int(m[1]) - 1]) if int(m[1]) <= len(args) else m[0], text)


# ---- the service

class Settings:
    """caelestia.games.oneHeavyApp and fansFull. Read again only when the file has changed"""

    def __init__(self):
        config = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
        self.path, self.seen, self.last, self.unread = os.path.join(config, "illogical-impulse", "config.json"), None, (False, False), 0

    def read(self):
        """(one heavy app, fans). A file that can't be read means off, but only at the third look: the shell may be
        writing it right now, and off for one look would let the fans down and Ollama go"""
        try:
            st = os.stat(self.path)
            seen = (st.st_ino, st.st_size, st.st_mtime_ns)
            if seen != self.seen:
                with open(self.path, encoding="utf-8") as f:
                    config = json.load(f)
                games = config["caelestia"].get("games", {}) if "caelestia" in config else {}
                on = games.get("oneHeavyApp") is True
                self.last, self.seen = (on, on and games.get("fansFull") is True), seen
            self.unread = 0
        except (OSError, ValueError, AttributeError, TypeError, RecursionError):
            self.unread, self.seen = self.unread + 1, None
            if self.unread > 2:
                self.last = (False, False)
        return self.last


def tell_systemd(text):
    address = os.environ.get("NOTIFY_SOCKET")
    if not address:
        return
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as s:
            s.settimeout(LIMIT)
            s.connect("\0" + address[1:] if address[0] == "@" else address)
            s.send(text.encode())
    except OSError:
        pass


class Watcher:
    def __init__(self, folder):
        self.folder, self.settings, self.hyprland, self.card = folder, Settings(), Hyprland(), Card()
        self.turn, self.ollama, self.fans, self.notices = Turn(folder), Ollama(folder), Fans(), Notices()
        self.memory, self.events, self.stopping = FIRST, set(), False
        self.wake, self.waker = os.pipe()
        os.set_blocking(self.waker, False)

    def stop(self, *_):
        self.stopping = True

    def runs(self):
        found = {}
        try:
            names = os.listdir(self.folder)
        except OSError:
            names = []
        for name in names:
            if re.fullmatch(r"run-\d+\.json", name):
                run = read_entry(f"{self.folder}/{name}")
                if run and run["state"] in ("waiting", "running", "beside"):
                    found[run["pid"]] = run
        return found

    def look(self, fans_on):
        first = self.memory is FIRST
        if self.notices.lost():
            self.events.add("lost")
        windows, card, runs = self.hyprland.look(), self.card.look(), self.runs()
        # (the windows that count while Hyprland is silent too: the card may not list the process that has the window)
        remembered = [w for w, _ in self.memory["windows"]] if windows is None else windows
        pids = {w.get("pid") for w in remembered if tagged(w) or w.get("fullscreen") == 2} | set(runs)
        for part in (card or {}).values():
            pids |= set(part)
        look = {"windows": windows, "card": card, "runs": runs, "processes": read_processes(pids),
                "waiting": self.ollama.waiting() if self.ollama.paused else 0, "events": self.events}
        look["lock"] = self.turn.probe()  # last: from here to keep() a new `gpu-turn run` finds the turn taken
        look["holder"] = self.turn.holder() if look["lock"] == "other" else None
        do, self.memory = decide(look, time.monotonic(), time.time(), self.memory)
        holder = self.turn.keep(do["holder"] if do["turn"] else None) or look["holder"]
        self.events = set(filter(None, [self.ollama.follow(do["pause"])]))
        self.notices.close(keep=do["still"])
        for wanted in do["show"]:
            self.notices.show(wanted)
        now = time.monotonic()
        self.fans.follow(fans_on and do["fans"] == "up", now)
        if holder:
            holder = {k: holder[k] for k in ("v", "pid", "start", "name", "kind", "by", "server", "since")}
        if first:
            # A model counts from its second look on, so this one may not know yet that the card is taken. A game that
            # waits while this service is started again would take it for "nothing heavy" and start
            return
        write_json(f"{self.folder}/state.json", {
            "v": 1, "at": time.time(), "holder": holder, "heavy": do["heavy"], "waiting": do["waiting"],
            "ollama": "paused" if self.ollama.paused else "open", "fans": self.fans.state(do["fans"], fans_on, now)})

    def stand_down(self, back_soon=False):
        """Leaves everything as if this had never run. Ollama first: it is the only one that would stay as it is.
        back_soon: this ends, but the switch is on, so somebody starts it again: systemd after an error of its own, or
        tools/uwsm-setup.sh after an update. The next state.json comes some seconds later, on a busy computer maybe many.
        A game that waits then starts after 5 seconds without one, beside what is running. So the last one stays, as it does
        after a kill -9; it is out of date after 15 seconds"""
        self.ollama.thaw()
        self.fans.close()
        self.turn.keep(None)
        self.notices.close()
        if not back_soon:
            remove(f"{self.folder}/state.json")
        self.memory, self.events = FIRST, set()

    def wait(self, seconds):
        """Until the next look, or a button: that one is answered at once"""
        end = time.monotonic() + seconds
        while not self.stopping and not self.events - {"lost"} and (left := end - time.monotonic()) > 0:
            notices = self.notices.files()
            fans = [self.fans.socket] if self.fans.socket else []
            for ready in select.select([self.wake, *fans, *notices], [], [], left)[0]:
                if ready == self.wake:
                    os.read(self.wake, 100)
                elif ready in notices:
                    self.events |= {self.notices.read(notices[ready])} & {"let", "lost"}
                else:
                    self.fans.read()

    def run(self):
        signal.set_wakeup_fd(self.waker, warn_on_full_buffer=False)
        for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(number, self.stop)
        self.ollama.thaw()  # a watcher that was killed may have left it
        tell_systemd("READY=1")
        off_since, active, failed = None, False, True
        try:
            while not self.stopping:
                on, fans_on = self.settings.read()
                if on:
                    off_since, active = None, True
                    self.look(fans_on)
                else:
                    if active or self.ollama.paused:
                        self.stand_down()
                        active = False
                    # Not at once: the shell starts this at the very moment the switch goes on, maybe before that is in
                    # the file, and nothing would start it again. For the same reason not for a file that can't be read
                    # (a comma too many while somebody edits it): the shell keeps the settings it had, the switch on
                    if self.settings.unread:
                        off_since = None
                    elif off_since is None:
                        off_since = time.monotonic()
                    elif time.monotonic() - off_since >= OFF:
                        break
                tell_systemd("WATCHDOG=1")
                self.wait(LOOK)
            failed = False
        finally:
            tell_systemd("STOPPING=1")
            self.ollama.thaw()  # before anything that could go wrong: it is the only one that would stay as it is
            # Is this the end because the switch went off, or an update? Only the file says it, a moment after the stop. A
            # file that can't be read says nothing: then the last state.json stays, and is out of date soon
            end, off = time.monotonic() + SAID, False
            while not failed and not off and time.monotonic() < end:
                time.sleep(0.05)
                off = not self.settings.read()[0] and not self.settings.unread
            self.stand_down(back_soon=not off)


def thaw_only(folder):
    lock = try_lock(f"{folder}/watch.lock")
    if lock is None:
        return 0  # a watcher is running, and Ollama is its business (this one was a second that had nothing to do)
    ollama = Ollama(folder)
    for attempt in range(5):
        if ollama.thaw():
            return 0
        if attempt < 4:
            time.sleep(0.5)
    print("gpu-turn-watch: Ollama is still paused. To let it go on: systemctl --user thaw ollama.service", file=sys.stderr)
    return 1


def main(args):
    sys.dont_write_bytecode = True  # no __pycache__ among the shell's files
    if args not in ([], ["--thaw"]):
        print("Usage: gpu-turn-watch.py [--thaw]", file=sys.stderr)
        return 2
    folder = runtime_folder()
    if args:
        return thaw_only(folder)
    lock = try_lock(f"{folder}/watch.lock")
    if lock is None:
        tell_systemd("READY=1")  # systemd takes an end before this word for a failure, and would start it again and again
        return 0
    Watcher(folder).run()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
