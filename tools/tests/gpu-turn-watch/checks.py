#!/usr/bin/env python3
"""The checks of tools/tests/gpu-turn-watch/run.sh (start that one).

1. decide(), with made-up times: whole evenings in a moment. fixtures.json has a real idle desktop and what is added to it.
2. The watcher itself, started as a process of its own with shorter times (--serve below). Real: the locks, signals, the
   files, the sockets (Hyprland's and the fan server's have a stand-in at the other end), and the queue of a listener
   that takes no connection, as a frozen Ollama. Stand-ins: the card's numbers (a file), systemctl with a made-up
   cgroup folder, notify-send.
3. The NVML calls, against a library made of Python functions; and the unit's lines.
"""
import concurrent.futures
import configparser
import contextlib
import copy
import ctypes
import importlib.util
import json
import os
import re
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import traceback

HERE = os.path.dirname(os.path.realpath(__file__))
REPO = os.path.realpath(os.path.join(HERE, "../../.."))
SCRIPT = os.environ.get("C4_WATCH_SCRIPT") or f"{REPO}/dots/.config/quickshell/ii/scripts/caelestia4/gpu-turn-watch.py"
UNIT = f"{REPO}/dots/.config/systemd/user/caelestia4-gpu-turn.service"
FAST = {"LOOK": 0.08, "GONE": 0.6, "TWO": 0.5, "FANS_UP": 0.4, "FANS_DOWN": 0.8, "OFF": 1.5, "BEAT": 0.2}
MIB = 1 << 20

sys.dont_write_bytecode = True


def load():
    spec = importlib.util.spec_from_file_location("watch", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def serve(folder, args):
    """The real script in a process of its own, with what checks.py put in folder in place of the computer"""
    module = load()
    with open(f"{folder}/constants.json", encoding="utf-8") as f:
        for name, value in json.load(f).items():
            setattr(module, name, value)

    def card(_):
        try:
            with open(f"{folder}/card.json", encoding="utf-8") as f:
                seen = json.load(f)
        except (OSError, ValueError):
            return None
        return seen and {kind: {int(p): n for p, n in seen[kind].items()} for kind in ("compute", "graphics", "load")}
    module.Card.look = card
    return module.main(args)


if sys.argv[1:2] == ["--serve"]:
    sys.exit(serve(sys.argv[2], sys.argv[3:]))

W = load()
with open(f"{HERE}/fixtures.json", encoding="utf-8") as f_:
    FIXTURES = json.load(f_)
said = threading.local()  # each part's lines, printed together when it has ended


def check(ok, what, seen=None):
    said.lines.append(("ok: " if ok else "FAIL: ") + what + ("" if ok or seen is None else f" (seen: {seen!r})"[:600]))


# ---- 1. decide()

def desk(*parts, runs=(), **more):
    """One look at the idle desktop with these parts of fixtures.json added"""
    look = {"windows": [], "processes": {}, "card": {"compute": {}, "graphics": {}, "load": {}}, "waiting": 0, "events": set(),
            "lock": None, "holder": None, "runs": {r["pid"]: r for r in runs}}
    for name in ("idle", *parts):
        part = copy.deepcopy(FIXTURES[name])
        look["windows"] += part["windows"]
        look["processes"].update({int(p): {"cwd": "", **v} for p, v in part["processes"].items()})
        for kind, unit in (("compute", MIB), ("graphics", MIB), ("load", 1)):
            look["card"][kind].update({int(p): n * unit for p, n in part[kind].items()})
    look.update(more)
    return look


def run_of(pid, name="Job", kind="ai", state="running"):
    return {"v": 1, "pid": pid, "start": 1, "name": name, "kind": kind, "state": state, "since": 5}


def below(look, run, *pids):
    """Puts these processes below a `gpu-turn run`"""
    look["processes"][run] = {"ppid": look["processes"][pids[0]]["ppid"], "start": 1, "exe": "/usr/bin/python3",
                              "args": ["python3", "gpu-turn.py"], "cwd": "", "cgroup": look["processes"][pids[0]]["cgroup"]}
    for pid in pids:
        look["processes"][pid]["ppid"] = run
    return look


class Day:
    """decide() look after look, with the lock as the watcher would find it"""

    def __init__(self):
        self.now, self.memory, self.do, self.shown, self.other = 1000.0, W.FIRST, None, [], None

    def look(self, look, seconds=3.0):
        self.now += seconds
        if look["lock"] is None:
            look["lock"] = "other" if self.other else "mine" if self.do and self.do["turn"] else "free"
            look["holder"] = self.other
        self.do, self.memory = W.decide(look, self.now, self.now + 1e9, self.memory)
        self.shown += self.do["show"]
        return self.do

    def looks(self, make, seconds):
        for _ in range(round(seconds / 3)):
            self.look(make())
        return self.do


def named(do):
    return [(e["name"], e["kind"]) for e in do["heavy"]]


def decisions():
    day = Day()
    do = day.looks(desk, 300)
    check(do["heavy"] == [] and do["turn"] is None and do["fans"] == "off" and not day.shown, "an idle desktop has nothing heavy", do)
    look = desk()
    look["card"]["compute"].update({1827: 6000 * MIB, 4408: 6000 * MIB})
    look["card"]["load"].update({1827: 99, 4408: 99, 2010: 99})
    day = Day()
    do = day.looks(lambda: copy.deepcopy(look), 60)
    check(do["heavy"] == [] and do["fans"] == "off", "dictation and a browser's child never count, whatever they use", do)
    look = desk()
    look["processes"][1827].update(exe="/opt/other/transcriber", args=["transcriber"])
    look["card"]["compute"][1827] = 6000 * MIB
    day = Day()
    check(day.looks(lambda: copy.deepcopy(look), 6)["heavy"], "(the same numbers from another program do)")

    for args, heavy in ((["python", "train.py", "--type=lora"], True), (["python", "train.py", "--type", "utility"], True),
                        (["app", "--type=utility", "--lang=vi"], False), (["/opt/app/app --type=gpu-process --x"], False)):
        look = desk("comfy")
        look["processes"][9301]["args"] = args
        check(bool(Day().looks(lambda look=look: copy.deepcopy(look), 9)["heavy"]) == heavy, f"{args}: {'counts' if heavy else 'a child of Chromium'}")

    # Games
    do = Day().looks(lambda: desk("wine"), 60)
    check(do["heavy"] == [], "a music player under plain Wine isn't a game, although it has the tag", do)
    look = desk("wine")
    look["card"]["graphics"][9200] = 1100 * MIB
    do = Day().look(look)
    check(named(do) == [("player", "game")], "a Windows program that fills the card is", do)
    day = Day()
    do = day.look(desk("steam"))
    check(named(do) == [("A Game", "game")] and do["heavy"][0]["job"] == "steam:12345",
          "a game in the background, with its helpers and its use of CUDA, is one job at the first look, by Steam's name", do)
    check(do["turn"] == "steam:12345" and do["holder"]["kind"] == "game" and do["pause"], "it takes the free turn, and Ollama waits", do)
    look = desk("steam", card=None)
    check(named(Day().look(look)) == [("A Game", "game")], "without NVML a tagged game counts")
    look = desk("wine", card=None)
    check(Day().look(look)["heavy"] == [], "but a Windows program without known memory doesn't")
    look = desk("steam")
    look["windows"][-1]["tags"] = []
    look["card"]["compute"] = {}
    check(Day().look(look)["heavy"] == [], "a program that only draws, without the tag, isn't a game")
    look = desk("steam")
    look["windows"][-1].update({"class": "", "title": "Bad\n\x1b[31mname\u202e " + "x" * 90})
    look["processes"][9100]["args"] = look["processes"][9100]["args"][:3]
    check(named(Day().look(look)) == [(("Bad [31mname " + "x" * 90)[:60], "game")], "a window's title is made safe to show", named(Day().look(look)))
    look = desk("steam")
    look["windows"][-1]["tags"] = ["game"]
    check(Day().look(look)["heavy"], "a tag from a dispatcher (without *) counts too")

    # AI jobs
    day = Day()
    first, second = day.look(desk("comfy")), day.look(desk("comfy"))
    check(first["heavy"] == [] and named(second) == [("ComfyUI", "ai")], "3 GiB of compute memory are heavy at the second look in a row", (first, second))
    day = Day()
    seen = [day.look(desk(*p))["heavy"] for p in (["comfy"], [], ["comfy"], [], ["comfy"])]
    check(seen == [[]] * 5, "not with a look without it in between", seen)
    day = Day()
    check(named(day.looks(lambda: desk("train"), 6)) == [("train.py", "ai")], "two processes of one job are added up")
    look = desk("train")
    look["processes"][9401].update(ppid=1, cgroup="/user.slice/other.scope")
    check(Day().looks(lambda: copy.deepcopy(look), 9)["heavy"] == [], "two jobs aren't")
    do = Day().looks(lambda: desk("comfy", windows=None), 6)
    check(named(do) == [("ComfyUI", "ai")], "without Hyprland AI jobs still count")
    check(Day().looks(lambda: desk("steam", "comfy", windows=None, card=None), 30)["turn"] is None, "without both nothing is held")
    for part, name, server in (("ollama", "Ollama", "ollama"), ("lmstudio", "LM Studio", "lmstudio")):
        do = Day().looks(lambda part=part: desk(part), 6)
        check(named(do) == [(name, "ai")] and do["holder"]["server"] == server, f"{name}'s model is a model server's job", do)
    look = desk("comfy")
    look["processes"][9301]["args"] = ["python", "/home/someone/work/chat.py", "/home/someone/.lmstudio/models/m.gguf"]
    check(Day().looks(lambda: copy.deepcopy(look), 6)["heavy"][0]["server"] is None, "a script with a model from LM Studio's folder isn't LM Studio")

    # The turn
    day = Day()
    day.looks(lambda: desk("comfy"), 30)
    since = day.do["holder"]["since"]
    day.looks(desk, 6)
    check(day.do["turn"] and day.do["heavy"] == [], "the turn stays for a job that is gone for a few seconds", day.do)
    day.looks(lambda: desk("comfy"), 6)
    check(day.do["holder"]["since"] == since, "and it is still the same job then")
    day.looks(desk, 12)
    check(day.do["turn"] is None and day.do["holder"] is None, "after 10 seconds it ends", day.do)
    day = Day()
    day.looks(lambda: desk("comfy"), 6)
    day.looks(lambda: desk("comfy", "steam"), 6)
    check(day.do["holder"]["name"] == "ComfyUI" and not day.do["pause"], "the first keeps it when a game comes", day.do)
    day.looks(lambda: desk("steam"), 12)
    check(day.do["holder"]["name"] == "A Game", "then it goes to the one that is left", day.do)

    # Below a `gpu-turn run`
    run = run_of(8000, "Night job")
    holder = {**run, "by": "run", "server": None}
    day = Day()
    day.other = holder
    make = lambda: below(desk("comfy", runs=[run]), 8000, 9301)  # noqa: E731
    do = day.looks(make, 6)
    check([(e["job"], e["name"], e["run"]) for e in do["heavy"]] == [("run:8000", "Night job", 8000)] and do["turn"] is None
          and do["holder"]["name"] == "Night job", "a job below a run is the run's", do)
    day.other = None
    do = day.look(make())
    check(do["turn"] is None, "a lock that is free for a moment isn't taken from a run", do)
    do = day.look(make())
    check(do["turn"] == "run:8000", "one that stays free is: that gpu-turn had an error", do)
    day = Day()
    day.other = holder
    day.looks(make, 6)
    day.other = None
    do = day.look(desk("comfy"))
    check(do["turn"] == "unit:app-kitty-9300.scope" and do["holder"]["kind"] == "ai", "gpu-turn killed: its job goes on, and the watcher takes the turn at once", do)
    look = desk("steam", runs=[run_of(8000, "A Game", "game")])
    look["processes"][8000] = {**look["processes"][9100], "ppid": 9100, "args": ["python3", "gpu-turn.py"], "exe": "/usr/bin/python3"}
    do = Day().look(look)
    check([e["job"] for e in do["heavy"]] == ["run:8000"], "what Steam's reaper adopts from below a run stays the run's", do)
    day = Day()
    day.other = holder
    do = day.looks(lambda: below(desk("comfy", "ollama", runs=[run]), 8000, 9301), 60)
    check([(e["job"], e["run"]) for e in do["heavy"]] == [("run:8000", 8000), ("unit:ollama.service", 8000)] and not day.shown,
          "the model server a run may be asking counts as the run's", do)
    day = Day()
    day.other = {**holder, "kind": "game"}
    do = day.looks(lambda: below(desk("steam", "ollama", runs=[run_of(8000, "G", "game")]), 8000, 9105), 30)
    check(do["heavy"][1]["run"] is None and len(day.shown) == 1, "not beside a game's run", do)
    waiting = run_of(8100, "Other game", "game", "waiting")
    check(Day().looks(lambda: desk("comfy", runs=[waiting]), 6)["waiting"] == ["Other game"], "who waits is named")

    # A game that somebody started with --kind game, without the tag: a native one from Lutris or Heroic, an emulator
    def native(state="running", *parts, tag=False, fullscreen=0, card=True, killed=False, **more):
        look = desk(*parts, runs=[] if killed else [run_of(8000, "Native", "game", state)], **more)
        cgroup = "/user.slice/app-lutris-7900.scope"
        look["processes"][7900] = {"ppid": 1, "start": 1, "exe": "/usr/bin/python3", "args": ["lutris"], "cwd": "", "cgroup": cgroup}
        look["processes"][8001] = {"ppid": 1 if killed else 8000, "start": 1, "exe": "/opt/native", "args": ["/opt/native"], "cwd": "", "cgroup": cgroup}
        if not killed:
            look["processes"][8000] = {**look["processes"][7900], "ppid": 7900, "args": ["python3", "gpu-turn.py"]}
        look["card"]["graphics"][7900] = 50 * MIB
        if card:
            look["card"]["graphics"][8001], look["card"]["load"][8001] = 3000 * MIB, 5
        look["windows"].append({"class": "native", "title": "", "pid": 8001, "tags": ["game*"] if tag else [], "fullscreen": fullscreen})
        return look

    def holds(state="running"):
        day = Day()
        day.other = {**run_of(8000, "Native", "game", state), "by": "run", "server": None}
        return day
    for what, more in (("with 5 percent load", {}), ("that hasn't come to the card yet", {"card": False})):
        day = holds()
        seen = [day.look(native(**more))["fans"] for _ in range(10)]
        check([(e["job"], e["name"], e["kind"], e["run"]) for e in day.do["heavy"]] == [("run:8000", "Native", "game", 8000)] and seen[-1] == "up",
              f"a run of kind game {what} counts as a game, and has the fans", (seen, day.do))
    do = holds().looks(lambda: native("waiting", card=False), 30)
    check(do["heavy"] == [] and do["fans"] == "off", "one that waits doesn't", do)
    day = holds()
    day.looks(lambda: native("running", "comfy"), 30)
    check([sorted(n["names"]) for n in day.shown] == [["ComfyUI", "Native"]], "beside an AI job it is one of two", day.shown)
    day = holds()
    day.looks(lambda: native("running", "comfy", fullscreen=2, waiting=1), 30)
    check(not day.shown, "no notice over its full screen", day.shown)
    day.look(native("running", "comfy", fullscreen=1, waiting=1))
    check(len(day.shown) == 2, "they come afterwards", day.shown)
    day = holds()
    day.looks(lambda: native(waiting=1), 6)
    look = native("running", "comfy", waiting=1)
    look["windows"].append({"class": "film", "pid": 9301, "tags": [], "fullscreen": 2})
    day.shown = []
    day.looks(lambda: copy.deepcopy(look), 30)
    check([n["text"] for n in day.shown] == ["two"], "another program's full screen holds nothing back", day.shown)
    day = Day()
    day.other = {**run_of(8200, "Other", "ai"), "by": "run", "server": None}
    do = day.looks(lambda: native("beside", "comfy"), 60)
    check(len(do["heavy"]) == 2 and not day.shown and do["fans"] == "up" and not do["pause"], "started with Start now: the fans, and no notice", do)
    day = holds()
    day.looks(native, 30)
    day.other = None
    seen = [day.look(native(killed=True)) for _ in range(20)]
    check(all(d["holder"]["kind"] == "game" and d["holder"]["name"] == "Native" and d["turn"] and d["pause"] and d["fans"] == "up" for d in seen),
          "its gpu-turn is killed: it is still that game, and the watcher takes the turn for it", seen[-1])

    def ended():
        look = native(killed=True, card=False)
        look["windows"].pop()
        return look
    do = day.looks(ended, 15)
    check(do["turn"] is None and do["heavy"] == [], "until it ends. The launcher that stays in the same unit isn't a game", do)

    # Wine's programs are below nobody: only the launcher's unit is the same
    def wine(**more):
        look = native(tag=True, **more)
        look["processes"][8001]["ppid"] = 7900
        return look
    day = holds()
    do = day.looks(wine, 60)
    check([(e["job"], e["name"]) for e in do["heavy"]] == [("run:8000", "Native")] and not day.shown, "a game that Wine took away from below its run isn't a second one", do)
    day.other = None
    do = day.looks(lambda: wine(killed=True), 30)
    check(named(do) == [("native", "game")] and do["turn"], "its gpu-turn is killed: the tag tells", do)
    do = day.looks(ended, 15)
    check(do["turn"] is None and do["heavy"] == [], "and the launcher isn't that game either", do)

    # Two at once
    day = Day()
    day.looks(lambda: desk("comfy"), 6)
    day.looks(lambda: desk("comfy", "steam"), 9)
    check(not day.shown, "two at once for less than 10 seconds: no notice")
    day.looks(lambda: desk("comfy", "steam"), 120)
    check([n["names"] for n in day.shown] == [["ComfyUI", "A Game"]], "two at once: one notice, with both names", day.shown)
    day.looks(lambda: desk("steam"), 60)
    check(not day.do["still"] - {"ollama"}, "it goes away when one has ended", day.do)
    day = Day()
    for _ in range(3):  # a model that comes and goes beside one game
        day.looks(lambda: desk("steam", "ollama"), 60)
        day.looks(lambda: desk("steam"), 60)
    check(len([n for n in day.shown if n["text"] == "two"]) == 1, "a model loaded again beside the same game: no second notice", day.shown)
    day.looks(desk, 60)
    day.looks(lambda: desk("steam", "ollama"), 60)
    check(len([n for n in day.shown if n["text"] == "two"]) == 2, "in the next game there is one again", day.shown)
    day = Day()
    beside = run_of(8000, "A Game", "game", "beside")
    do = day.looks(lambda: below(desk("steam", "comfy", runs=[beside]), 8000, 9105), 60)
    check(not day.shown and len(do["heavy"]) == 2, "none for a game that was started with Start now", day.shown)
    do = Day().look(below(desk("steam", runs=[beside]), 8000, 9105))
    check(do["turn"] == "run:8000", "and it gets the turn when that is free", do)

    # An AI job that gpu-turn let start beside a loaded model, and a third program that nobody asked about
    def job(*parts, state="beside", kind="ai"):
        look = desk(*parts, runs=[run_of(8000, "Night job", kind, state)])
        for pid, above in ((8000, 1), (8001, 8000)):
            look["processes"][pid] = {"ppid": above, "start": 1, "exe": "/opt/job", "args": ["/opt/job"], "cwd": "", "cgroup": "/app-kitty-7000.scope"}
        look["card"]["compute"][8001] = 3000 * MIB
        return look

    def third(*parts, **more):
        day = Day()
        day.looks(lambda: desk("ollama"), 9)
        day.looks(lambda: job("ollama", **more), 30)
        alone = list(day.shown)
        day.looks(lambda: job(*parts, **more), 60)
        return day, alone, [n["names"] for n in day.shown]
    day, alone, names = third("ollama", "comfy")
    check(not alone and names == [["Ollama", "ComfyUI"]], "a job beside a loaded model is no second app, but a third program is, and that is said once", (alone, names))
    day, alone, names = third("comfy")
    check(day.do["turn"] == "run:8000" and names == [["Night job", "ComfyUI"]], "also when the model is unloaded by then", (names, day.do))
    day.shown = []
    day.looks(lambda: job(), 30)
    check(not day.do["still"] and not day.shown, "until that program has ended", day.do)
    # The job asks the model every few minutes: it comes and goes, and the third program is no news any more
    day, alone, names = third("ollama", "comfy")
    most = 0
    for _ in range(3):
        for parts in (("comfy",), ("ollama", "comfy")):
            for _ in range(20):
                most = max(most, len(day.look(job(*parts))["still"]))
    names = [n["names"] for n in day.shown]
    check(names == [["Ollama", "ComfyUI"], ["Night job", "ComfyUI"]] and most == 1,
          "a model that is loaded again and again: one notice at a time about that program, and only one more, once the first isn't true", (names, most))
    day.looks(lambda: job("ollama"), 30)
    day.looks(lambda: job("ollama", "comfy"), 30)
    check(len(day.shown) == 3, "the program comes a second time: that is news", day.shown)
    day, alone, names = third("ollama", "comfy", "train")
    check(sorted(map(sorted, names)) == [["ComfyUI", "Ollama"], ["ComfyUI", "train.py"], ["Ollama", "train.py"]], "two such programs are both told of", names)
    # A job that has the turn itself, with its model loaded and a third program
    day = Day()
    day.other = {**run_of(8000, "Night job"), "by": "run", "server": None}
    day.looks(lambda: job("ollama", "comfy", state="running"), 60)
    check(len(day.shown) == 1 and len(day.do["still"]) == 1, "a job that has the turn, its model and a third program: one notice too", day.shown)
    check(third("lmstudio")[2] == [], "another model server may be what the job asks now")
    day, alone, names = third("steam")
    check(names == [["Night job", "A Game"]], "a game that joins the job is one too", names)
    check(third("comfy", kind="game")[2] == [], "a game that was started with Start now stays without a notice")

    def full(*parts, **more):
        look = desk(*parts, **more)
        for w in look["windows"] or []:
            if w["tags"]:
                w["fullscreen"] = 2
        return look
    day = Day()
    day.looks(lambda: full("steam", "comfy", waiting=2), 60)
    day.looks(lambda: full("steam", "comfy", waiting=2, windows=None), 3)
    check(not day.shown, "no notice over a game that has the whole screen", day.shown)
    day.look(desk("steam", "comfy", waiting=2))
    check(sorted(n["text"] for n in day.shown) == ["ollama", "two"], "they come afterwards", day.shown)
    day = Day()
    day.looks(lambda: full("steam", "comfy"), 60)
    day.looks(lambda: desk("steam"), 60)
    check(not day.shown, "but not when it isn't true any more", day.shown)
    look = desk("steam", "comfy")
    look["windows"][-1]["fullscreen"] = 1
    look["windows"][0]["fullscreen"] = 2
    day = Day()
    day.looks(lambda: copy.deepcopy(look), 30)
    check(len(day.shown) == 1, "a maximised game or another app in full screen holds nothing back", day.shown)

    def elsewhere(away):
        look = full("steam", "comfy", waiting=2)
        look["windows"][-1]["away"] = away
        return look
    day = Day()
    day.looks(lambda: elsewhere(False), 30)
    day.look({**elsewhere(False), "windows": None})
    check(not day.shown, "(nor over one on the workspace somebody looks at)", day.shown)
    day.look(elsewhere(True))
    check(sorted(n["text"] for n in day.shown) == ["ollama", "two"], "the game keeps its full screen on a workspace nobody looks at: they come", day.shown)

    # A game that uses CUDA too, in a look without its window or its tag
    def cuda(windows=True, tag=True, fullscreen=0):
        look = desk("steam", "comfy", waiting=1)
        look["card"]["compute"][9105] = 3000 * MIB
        look["windows"][-1].update(tags=["game*"] if tag else [], fullscreen=fullscreen)
        return look if windows else {**look, "windows": None}
    for what, missed in (("a look without Hyprland's answer", {"windows": False}), ("one without the tag", {"tag": False})):
        day = Day()
        day.looks(cuda, 30)
        before, shown = day.do["holder"], len(day.shown)
        do = day.look(cuda(**missed))
        check(do["holder"] == before and do["pause"] and "ollama" in do["still"] and ("A Game", "game") in named(do),
              f"{what} makes no AI job of a game that uses CUDA too: Ollama stays paused", do)
        day.looks(cuda, 30)
        check(len(day.shown) == shown, "and nothing is said a second time", day.shown)
    do = day.looks(lambda: cuda(tag=False), 12)
    check(do["holder"]["kind"] == "ai" and not do["pause"], "after 10 seconds without the window it is one", do)
    day = Day()
    day.looks(lambda: cuda(fullscreen=2), 30)
    day.look(cuda(tag=False, fullscreen=2))
    check(not day.shown, "without its tag for a moment the full screen is still the game's: no notice over it", day.shown)
    day.look(cuda())
    check(len(day.shown) == 2, "(they come afterwards)", day.shown)

    # Hyprland gives no answer for a long time: a game it has shown before is one for as long as it is on the card
    for what, compute in (("that uses CUDA too", 3000), ("that only draws", 0)):
        def silent(*parts, compute=compute, **more):
            look = desk("steam", *parts, waiting=1, windows=None, **more)
            look["card"]["compute"][9105] = compute * MIB
            return look
        day = Day()
        day.looks(lambda: {**silent(), "windows": desk("steam")["windows"]}, 30)
        before = day.do["holder"]
        seen = [day.look(silent()) for _ in range(20)]
        check(all(d["holder"] == before and d["pause"] and named(d) == [("A Game", "game")] and d["fans"] == "up" for d in seen) and len(day.shown) == 1,
              f"a minute without Hyprland's answer: a game {what} stays one, and Ollama paused", (seen[-1], day.shown))
        do = day.looks(lambda: desk(windows=None), 12)
        check(do["turn"] is None and not do["pause"], "until it has left the card", do)
        look = silent()
        look["processes"][9105]["start"] += 1
        do = day.looks(lambda: copy.deepcopy(look), 12)
        check(not do["pause"], "another process with its number isn't it", do)
    day = Day()
    day.looks(cuda, 30)
    day.looks(lambda: cuda(windows=False), 30)
    do = day.looks(lambda: cuda(tag=False), 12)
    check(do["holder"]["kind"] == "ai" and not do["pause"], "an answer without the game counts again", do)
    day = holds()
    day.looks(lambda: wine(waiting=1), 30)
    away = {**wine(), "windows": None}
    away["card"]["compute"][8001] = 3000 * MIB
    do = day.looks(lambda: copy.deepcopy(away), 60)
    check([e["job"] for e in do["heavy"]] == ["run:8000"] and [n["text"] for n in day.shown] == ["ollama"], "nor is one that Wine took away from its run a second app then", (do, day.shown))

    # Ollama
    day = Day()
    do = day.looks(lambda: desk("steam", waiting=0), 30)
    check(do["pause"] and not day.shown, "Ollama waits for a game without a word")
    day.looks(lambda: desk("steam", waiting=3), 60)
    check([(n["id"], n["names"]) for n in day.shown] == [("ollama", ["A Game"])], "at the first request there is one notice", day.shown)
    do = day.look(desk("steam", waiting=3, events={"let"}))
    check(not do["pause"] and "ollama" not in do["still"], "Let Ollama run")
    check(not day.looks(lambda: desk("steam", waiting=3), 60)["pause"], "for the rest of this game")
    day.looks(desk, 15)
    check(day.look(desk("steam"))["pause"], "not for the next one")
    day = Day()
    day.looks(lambda: desk("steam", waiting=1), 6)
    day.look(desk("steam", waiting=1, events={"lost"}))
    check(day.do["pause"] and len(day.shown) == 1, "the notice was lost: Ollama stays paused", day.do)
    day.looks(lambda: desk("steam", waiting=1), 60)
    check([n["text"] for n in day.shown] == ["ollama"] * 2, "and it comes once more, a little later", day.shown)
    check(not Day().looks(lambda: desk("comfy"), 30)["pause"], "an AI job doesn't pause it")
    day = Day()
    day.other = {**run_of(8000, "G", "game"), "by": "run", "server": None}
    check(day.look(desk())["pause"], "a game that gpu-turn started does")

    # The fans
    def fans(day, look, seconds):
        seen = []
        for _ in range(round(seconds / 3)):
            seen.append(day.look(look())["fans"])
        return seen
    day = Day()
    seen = fans(day, lambda: desk("steam"), 30)
    check(seen == ["soon"] * 7 + ["up"] * 3, "the fans go up after 20 seconds of a game", seen)
    seen = fans(day, desk, 75)
    check(seen == ["up"] * 19 + ["off"] * 6, "and down after 60 seconds without", seen)
    day = Day()
    seen = fans(day, lambda: desk("comfy"), 12) + fans(day, desk, 60)
    check("up" not in seen, "a job of 10 seconds never raises them", seen)

    def idle_model():
        look = desk("ollama")
        look["card"]["load"].pop(9501)
        return look
    day = Day()
    first = fans(day, lambda: desk("ollama"), 45)
    after = fans(day, idle_model, 75)
    check(first[-1] == "up" and after[0] == "up" and after[-1] == "off" and day.do["turn"], "a model that is only loaded lets them down and keeps the turn", (first, after))
    day = Day()
    fans(day, lambda: desk("comfy"), 30)
    seen = [x for _ in range(20) for x in fans(day, lambda: desk("comfy"), 6) + fans(day, lambda: desk(), 3)]
    check(set(seen) == {"up"}, "load that comes and goes doesn't make them jump", seen)
    day = Day()
    seen = [x for _ in range(20) for x in fans(day, lambda: desk("ollama"), 3) + fans(day, idle_model, 6)]
    check("up" not in seen, "nor do short answers of a model raise them", seen)
    day = Day()
    seen = fans(day, lambda: desk("steam"), 9) + fans(day, lambda: desk(), 3) + fans(day, lambda: desk("steam"), 15)
    check(seen[-1] == "up", "one missed look doesn't start the 20 seconds again", seen)
    for what, missed in (("NVML gives no answer", {"card": None}), ("the job isn't seen", None)):
        day = Day()
        seen = fans(day, lambda: desk("comfy"), 12) + fans(day, lambda missed=missed: desk("comfy", **missed) if missed else desk(), 3)
        seen += fans(day, lambda: desk("comfy"), 3)
        check(named(day.do) == [("ComfyUI", "ai")], f"{what} in one look: the job is heavy again in the next", day.do)
        seen += fans(day, lambda: desk("comfy"), 9)
        check(seen[-1] == "up" and "off" not in seen[1:], "and its 20 seconds go on", seen)
    look = desk("comfy")
    look["card"]["load"] = {9301: 19}
    check(set(fans(Day(), lambda: copy.deepcopy(look), 60)) == {"off"}, "under 20 percent it isn't working")
    day = Day()
    check(fans(day, lambda: desk("train"), 60)[-1] == "up", "the load of a job's processes is added up")
    day, small = Day(), below(desk("comfy", runs=[run]), 8000, 9301)
    small["card"]["compute"][9301] = 500 * MIB
    day.other = holder
    seen = fans(day, lambda: copy.deepcopy(small), 30)
    check(seen[-1] == "up" and day.do["heavy"] == [], "a run that works with little memory has the fans too", (seen, day.do))

    # It changes nothing it was given, and is quick
    look, old = desk("steam", "comfy", "ollama", lock="free"), Day()
    old.looks(lambda: desk("steam", "comfy", "ollama"), 30)
    before = copy.deepcopy((look, old.memory))
    times = []
    for _ in range(50):
        began = time.perf_counter()
        W.decide(look, old.now + 3, 1e9, old.memory)
        times.append(time.perf_counter() - began)
    check((look, old.memory) == before, "decide() changes nothing it was given")
    check(sorted(times)[25] < 0.02, f"deciding takes under 20 ms ({sorted(times)[25] * 1000:.2f} ms)")
    check(W.clean("a<b>\n&\x1b[1m\u202e" + "x" * 90) == ("a<b> &[1m" + "x" * 90)[:60], "names: no control characters, one line, 60 letters", W.clean("a<b>\n&\x1b[1m\u202exx"))


# ---- 2. the watcher

SYSTEMCTL = """#!/usr/bin/python3 -I
import json, os, sys
s = {folder!r}
args = sys.argv[1:]
with open(s + "/systemctl.log", "a") as f: f.write(" ".join(args) + "\\n")
unit = json.load(open(s + "/unit.json"))
group = s + "/cgroup" + unit["ControlGroup"]
def write(name, text):
    with open(group + "/" + name, "w") as f: f.write(text)
if args[1] == "show":
    if os.path.exists(group + "/cgroup.freeze"):
        unit["FreezerState"] = "frozen" if open(group + "/cgroup.freeze").read().strip() == "1" else "running"
    print("\\n".join(k + "=" + v for k, v in unit.items() if isinstance(v, str)))
elif args[1:] == ["freeze", "ollama.service"]:
    if not os.path.exists(s + "/D/caelestia4/gpu-turn/ollama-paused"): open(s + "/no-file-before-freeze", "w")
    if unit.get("race"): write("cgroup.procs", "9999911\\n9999912\\n")
    write("cgroup.freeze", "1\\n")
    if unit.get("fail") == "freeze": sys.exit(1)
elif args[1:] == ["thaw", "ollama.service"]:
    if unit.get("fail") == "thaw" or unit["ActiveState"] != "active": sys.exit(1)
    write("cgroup.freeze", "0\\n")
else: sys.exit(9)
"""
# As notify-send 0.8: it stays until the notice is closed, prints the button that was pressed, and an interrupt closes it
NOTIFY = """#!/usr/bin/python3 -I
import json, os, sys, time
s = {folder!r}
me = s + "/notices/" + str(time.monotonic_ns())
with open(me + ".new", "w") as f: json.dump({{"args": sys.argv[1:], "env": dict(os.environ)}}, f)
os.rename(me + ".new", me + ".json")
try:
    while True:
        if os.path.exists(s + "/press"):
            print(open(s + "/press").read(), flush=True); os.unlink(s + "/press"); break
        time.sleep(0.02)
except KeyboardInterrupt: pass
open(me + ".closed", "w")
"""


class Place:
    """A computer for one watcher, in a folder of its own"""

    def __init__(self, on=True, fans=False, hyprland=True, **constants):
        self.temp = tempfile.TemporaryDirectory()
        self.path = s = self.temp.name
        self.d = f"{s}/D/caelestia4/gpu-turn"
        self.procs, self.windows, self.holds, self.monitors, self.asked = [], [], [], None, []
        for folder in ("bin", "config/illogical-impulse", "notices", "D/hypr/x", "cgroup/app.slice/ollama.service"):
            os.makedirs(f"{s}/{folder}")
        for name, text in (("systemctl", SYSTEMCTL), ("notify-send", NOTIFY)):
            with open(f"{s}/bin/{name}", "w", encoding="utf-8") as f:
                f.write(text.format(folder=s))
            os.chmod(f"{s}/bin/{name}", 0o755)
        # A listener that takes no connection is what a frozen Ollama looks like
        self.ollama = socket.create_server(("127.0.0.1", 0), backlog=16)
        self.holds.append(self.ollama)
        self.write("constants.json", {**FAST, "CGROUPS": f"{s}/cgroup", "FANS_SOCKET": f"{s}/fans.sock",
                                      "OLLAMA_PORT": self.ollama.getsockname()[1], **constants})
        self.unit(LoadState="loaded", ActiveState="active", ControlGroup="/app.slice/ollama.service")
        self.group("cgroup.procs", "9999911\n")  # (nobody's number: it can't be asked for its sockets)
        self.group("cgroup.freeze", "0\n")
        self.switch(on, fans)
        self.card()
        if hyprland:
            self.listener = socket.socket(socket.AF_UNIX)
            self.listener.bind(f"{s}/D/hypr/x/.socket.sock")
            self.listener.listen()
            self.holds.append(self.listener)
            threading.Thread(target=self.hyprland, daemon=True).start()

    def hyprland(self):
        with contextlib.suppress(OSError):
            while True:
                s, _ = self.listener.accept()
                with s, contextlib.suppress(OSError):
                    asked = s.recv(100)
                    self.asked.append(asked)
                    known = {b"j/clients": self.windows, b"j/monitors": self.monitors}
                    s.sendall(json.dumps(known[asked]).encode() if known.get(asked) is not None else b"unknown request")

    def write(self, name, value):
        with open(f"{self.path}/{name}.new", "w", encoding="utf-8") as f:
            json.dump(value, f)
        os.rename(f"{self.path}/{name}.new", f"{self.path}/{name}")

    def switch(self, on, fans=False):
        self.write("config/illogical-impulse/config.json", {"caelestia": {"games": {"oneHeavyApp": on, "fansFull": fans}}})

    def unit(self, **unit):
        self.write("unit.json", unit)

    def group(self, name, text=None):
        path = f"{self.path}/cgroup/app.slice/ollama.service/{name}"
        if text is None:
            return W.read(path)
        with open(path, "w", encoding="utf-8") as f:
            return f.write(text)

    def frozen(self):
        return self.group("cgroup.freeze") == "1\n"

    def card(self, compute=None, graphics=None, load=None):
        self.write("card.json", {"compute": compute or {}, "graphics": graphics or {}, "load": load or {}})

    def env(self):
        return {"PATH": f"{self.path}/bin:/usr/bin:/bin", "HOME": self.path, "XDG_RUNTIME_DIR": f"{self.path}/D", "LANG": "C.UTF-8",
                "XDG_CONFIG_HOME": f"{self.path}/config", "HYPRLAND_INSTANCE_SIGNATURE": "x", "C4_WATCH_SCRIPT": SCRIPT,
                "LD_PRELOAD": "", "LD_LIBRARY_PATH": "/nowhere"}

    def start(self, *args, **env):
        p = subprocess.Popen([sys.executable, "-I", os.path.realpath(__file__), "--serve", self.path, *args], env={**self.env(), **env})
        self.procs.append(p)
        return p

    def program(self):
        """A process that the stand-in card can name"""
        p = subprocess.Popen(["sleep", "300"])
        self.procs.append(p)
        return p

    def server(self, address, takes=False):
        """A process that listens as Ollama does, and its port. It takes no connection, or one, which it keeps"""
        code = ("import socket, sys, time\n"
                "s = socket.create_server((sys.argv[1], 0), family=socket.AF_INET6 if ':' in sys.argv[1] else socket.AF_INET, dualstack_ipv6=':' in sys.argv[1])\n"
                "print(s.getsockname()[1], flush=True)\n"
                "if sys.argv[2] == 'True':\n    c, _ = s.accept(); c.recv(100); print('taken', flush=True); c.recv(100); c.close()\n"
                "time.sleep(300)")
        p = subprocess.Popen([sys.executable, "-I", "-c", code, address, str(takes)], stdout=subprocess.PIPE)
        self.procs.append(p)
        self.holds.append(p.stdout)
        return p, int(p.stdout.readline())

    def game(self, pid, fullscreen=0, title="A <Game> & more"):
        self.windows = [{"class": "native-game", "title": title, "pid": pid, "tags": ["game*"], "fullscreen": fullscreen}]

    def state(self):
        try:
            return json.loads(W.read(f"{self.d}/state.json"))
        except ValueError:
            return {}

    def has(self, name):
        return os.path.lexists(f"{self.d}/{name}")

    def lock(self, name="turn.lock"):
        """Whether the lock is free, by taking it for a moment"""
        fd = W.try_lock(f"{self.d}/{name}")
        if fd is None:
            return False
        os.close(fd)
        return True

    def notices(self):
        return [json.loads(W.read(f"{self.path}/notices/{n}")) for n in sorted(os.listdir(f"{self.path}/notices")) if n.endswith(".json")]

    def __enter__(self):
        return self

    def __exit__(self, *_):
        for p in self.procs:
            if p.poll() is None:
                p.kill()
            p.wait()
        for s in self.holds:
            s.close()
        # A stand-in program (notify-send, systemctl) of a watcher that was killed is on its own, and may still write its log
        # into the folder while that is being removed: they end first
        mine = ["-f", re.escape(self.path)]
        subprocess.run(["pkill", "-KILL", *mine], check=False)
        until(lambda: subprocess.run(["pgrep", *mine], stdout=subprocess.DEVNULL, check=False).returncode == 1)
        self.temp.cleanup()


def until(true, seconds=8.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if true():
            return True
        time.sleep(0.02)
    return bool(true())


def never(true, seconds=0.8):
    return not until(true, seconds)


def log(place, word):
    return sum(line.split()[1:2] == [word] for line in W.read(f"{place.path}/systemctl.log").splitlines())


def the_turn():
    with Place() as at:
        w = at.start()
        check(until(lambda: at.state().get("v") == 1), "it starts and writes state.json")
        s = at.state()
        check(s["holder"] is None and s["heavy"] == [] and s["waiting"] == [] and s["ollama"] == "open" and abs(s["at"] - time.time()) < 5
              and s["fans"] == {"state": "off", "gpu": [0, 0], "board": [0, 0], "why": ""}, "nothing heavy", s)
        check(os.stat(at.d).st_mode & 0o777 == 0o700 and until(at.lock), "the folder is private and the turn free")
        second = at.start()
        check(second.wait(5) == 0 and w.poll() is None, "a second watcher ends at once, with success")
        check(at.start("--thaw").wait(5) == 0 and log(at, "thaw") == 0, "and what systemd runs after it leaves the first alone")
        ai = at.program()
        at.card(compute={ai.pid: 3 << 30})
        check(until(lambda: at.has("holder.json") and at.state().get("holder")), "a heavy job gets the turn")
        h, s = W.read_entry(f"{at.d}/holder.json"), at.state()
        check(h and h["pid"] == w.pid and h["by"] == "watch" and h["kind"] == "ai" and h["name"] == "sleep" and not at.lock(),
              "holder.json says so while the lock is held", h)
        check(set(s["holder"]) == {"v", "pid", "start", "name", "kind", "by", "server", "since"} and
              set(s["heavy"][0]) == {"job", "name", "kind", "server", "since", "run"}, "state.json has the agreed fields", s)
        at.write("D/caelestia4/gpu-turn/run-1.json", {"v": 1, "pid": os.getpid(), "start": W.stat_of(os.getpid())[1], "name": "A game",
                                                      "kind": "game", "state": "waiting", "since": 1})
        at.write("D/caelestia4/gpu-turn/run-2.json", {"v": 1, "pid": os.getpid(), "start": 5, "name": "Old", "kind": "game", "state": "waiting", "since": 1})
        at.write("D/caelestia4/gpu-turn/run-3.json", ["not", "a", "run"])
        gone = at.program()
        at.write("D/caelestia4/gpu-turn/run-4.json", {"v": 1, "pid": gone.pid, "start": W.stat_of(gone.pid)[1], "name": "Over", "kind": "game",
                                                      "state": "beside", "since": 1})
        check(until(lambda: "Over" in [e["name"] for e in at.state()["heavy"]]), "a game that was started with --kind game is heavy", at.state())
        gone.kill()  # nobody asks how it ended before this place is cleared
        check(until(lambda: "Over" not in [e["name"] for e in at.state()["heavy"]]), "until its gpu-turn is killed, also while its parent hasn't noticed",
              at.state())
        check(until(lambda: at.state().get("waiting") == ["A game"]), "who waits; an entry of an ended process or a broken one isn't there", at.state())
        w.kill()
        w.wait()
        check(at.lock() and at.lock("watch.lock"), "killed: both locks are free at once")
        w = at.start()
        check(until(lambda: at.state().get("holder", {}) and not at.lock()), "started again: it takes the turn for the same job")
        at.card()
        check(until(at.lock) and not at.has("holder.json"), "the job has ended: the turn is free and holder.json gone")
        fd = W.try_lock(f"{at.d}/turn.lock")
        at.write("D/caelestia4/gpu-turn/holder.json", {"v": 1, "pid": os.getpid(), "start": W.stat_of(os.getpid())[1], "name": "Mine", "kind": "ai",
                                                       "by": "run", "server": None, "since": 1})
        at.card(compute={ai.pid: 3 << 30})
        check(until(lambda: (at.state().get("holder") or {}).get("name") == "Mine" and at.state()["heavy"]) and W.read_entry(f"{at.d}/holder.json")["name"] == "Mine",
              "another holder's file is read, not written")
        os.close(fd)
        check(until(lambda: (at.state().get("holder") or {}).get("by") == "watch"), "the holder has gone: the watcher takes the turn")
        w.send_signal(signal.SIGTERM)
        check(w.wait(8) == 0 and at.lock() and not at.has("holder.json"), "TERM: it leaves the turn free, and no holder")
        check(at.state().get("heavy"),
              "but its last word about what is heavy, for a game that waits: an update starts it again", at.state())
        w = at.start()
        until(lambda: at.has("holder.json"))
        at.switch(False)
        w.send_signal(signal.SIGTERM)
        check(w.wait(8) == 0 and not at.has("state.json"), "with the switch off by then it leaves no such word")
        at.switch(True)
        w = at.start()
        until(lambda: at.has("holder.json"))
        w.send_signal(signal.SIGTERM)  # as the shell does it: the stop first, the file a moment later
        time.sleep(0.15)
        at.switch(False)
        check(w.wait(8) == 0 and not at.has("state.json"), "nor when the switch comes into the file a moment after the stop")
        at.switch(True)
        w = at.start()
        until(lambda: at.has("holder.json"))
        with open(f"{at.path}/config/illogical-impulse/config.json", "w", encoding="utf-8") as f:
            f.write('{"caelestia": {')
        w.send_signal(signal.SIGTERM)
        check(w.wait(8) == 0 and at.state().get("heavy"), "a file that is half written then isn't taken for the switch off")


def the_error():
    with Place() as at:
        ai, game = at.program(), at.program()
        at.card(compute={ai.pid: 3 << 30})
        w = at.start()
        until(lambda: at.state().get("holder"))
        at.windows = [{"class": "odd", "pid": pid, "tags": ["game"], "fullscreen": 2} for pid in ([1], {"a": 1}, "1", None)]
        looks = set()
        until(lambda: w.poll() is not None or looks.add(at.state().get("at")) or len(looks) > 4)
        check(w.poll() is None and len(looks) > 4, "windows with an odd process number are passed over", w.poll())
        at.windows = []
        at.card(compute={ai.pid: 3 << 30, game.pid: "a word"})  # as good as any error of its own
        check(w.wait(8) not in (0, None), "an error of its own ends it, and not with success: systemd starts it again")
        check([e["name"] for e in at.state().get("heavy", [])] == ["sleep"] and at.lock() and not at.has("holder.json"),
              "the turn is free, but its last word about what is heavy stays for a game that waits", at.state())
        at.card(compute={ai.pid: 3 << 30})
        w = at.start()
        check(until(lambda: at.has("holder.json")), "started again it takes the turn")
    with Place() as at:
        game = at.program()
        at.game(game.pid)
        w = at.start()
        until(at.frozen)
        at.card(compute={game.pid: "a word"})
        check(w.wait(8) != 0 and not at.frozen() and not at.has("ollama-paused"), "an error in the middle of a game: Ollama goes on")


def the_switch():
    with Place(on=False) as at:
        w = at.start()
        check(never(lambda: at.has("state.json") or w.poll() is not None, 0.5), "switched off: it looks at nothing")
        at.switch(True)
        check(until(lambda: at.has("state.json"), 3) and w.poll() is None, "the switch comes into the file a moment after the start: it goes on")
        game = at.program()
        at.game(game.pid)
        check(until(at.frozen), "a game pauses Ollama")
        at.switch(False)
        check(until(lambda: not at.frozen(), 3) and until(at.lock, 1), "switched off during a game: Ollama goes on, the turn is free")
        check(w.wait(5) == 0 and not at.has("state.json"), "and it ends")
    with Place() as at:
        at.game(at.program().pid)
        config = f"{at.path}/config/illogical-impulse/config.json"
        at.write("constants.json", {**json.loads(W.read(f"{at.path}/constants.json")), "LOOK": 0.5})
        w = at.start()
        until(at.frozen)
        with open(config, "w", encoding="utf-8") as f:
            f.write('{"caelestia": {')
        time.sleep(0.7)
        held = at.frozen()
        at.switch(True)
        check(held and never(lambda: not at.frozen()) and log(at, "thaw") == 0, "a file that is only half written for a moment changes nothing")
        with open(config, "w", encoding="utf-8") as f:
            f.write('{"caelestia": {')
        check(until(lambda: not at.frozen() and not at.has("state.json"), 4), "one that stays broken means off")
        check(never(lambda: w.poll() is not None or at.frozen(), FAST["OFF"] + 1.5), "but not the end: nothing would start it again")
        at.switch(True)
        check(until(at.frozen, 4) and until(lambda: at.state().get("holder")), "once the file is whole it goes on")
        with open(config, "w", encoding="utf-8") as f:
            f.write('{"caelestia": {')
        until(lambda: not at.frozen(), 4)
        at.switch(False)
        check(w.wait(6) == 0, "and when that says off it ends")
    with Place() as at:
        os.unlink(f"{at.path}/config/illogical-impulse/config.json")
        w = at.start()
        check(never(lambda: at.has("state.json") or w.poll() is not None, FAST["OFF"] + 0.5), "no settings: off, until there are some")
        at.switch(True)
        check(until(lambda: at.has("state.json")), "(then it looks)")


def the_ollama():
    with Place() as at:
        w = at.start()
        game = at.program()
        at.game(game.pid)
        check(until(lambda: at.state().get("ollama") == "paused") and at.frozen(), "a game: Ollama without a model is paused")
        check(not os.path.exists(f"{at.path}/no-file-before-freeze"), "ollama-paused was there first")
        check(never(at.notices, 0.4), "nobody asks: no notice")
        asked = socket.create_connection(("127.0.0.1", at.ollama.getsockname()[1]))
        check(until(at.notices), "a request waits: a notice")
        n = at.notices()[0]
        check(n["args"][:3] == ["-a", "Shell", "-t"] and int(n["args"][3]) > 20 * 86400 * 1000, "it stays on the screen: 0 would be the usual 5 seconds", n["args"])
        check(n["args"][4:9] == ["-h", "boolean:x-caelestia4-plain:true", "-A", "let=Let Ollama run", "--"] and
              n["args"][9:] == ["Ollama is waiting", "native-game is using the graphics card. Ollama answers when that ends."], "its text and button", n["args"])
        check("LD_PRELOAD" not in n["env"] and "LD_LIBRARY_PATH" not in n["env"], "without Steam's libraries")
        with open(f"{at.path}/press", "w", encoding="utf-8") as f:
            f.write("let")
        check(until(lambda: not at.frozen() and not at.has("ollama-paused"), 3), "Let Ollama run")
        check(never(at.frozen) and len(at.notices()) == 1, "for the rest of the game")
        asked.close()
        at.windows = []
        check(until(at.lock), "the game has ended")
        at.game(game.pid)
        check(until(at.frozen), "the next one pauses it again")
        at.windows = []
        check(until(lambda: not at.frozen() and not at.has("ollama-paused")), "and its end lets it go on")
        at.game(game.pid)
        until(at.frozen)
        at.group("cgroup.procs", "9999911\n9999912\n")
        check(until(lambda: not at.frozen(), 3) and never(at.frozen), "a model's process beside the paused server: it goes on, also when that is gone again")
        at.group("cgroup.procs", "9999911\n")
        check(never(at.frozen, 0.4), "(still open)")
        w.send_signal(signal.SIGTERM)
        w.wait(8)
        w = at.start()
        check(until(at.frozen), "paused again by a new watcher")
        w.send_signal(signal.SIGTERM)
        check(w.wait(8) == 0 and not at.frozen() and not at.has("ollama-paused"), "TERM lets it go on")
        w = at.start()
        until(at.frozen)
        check(at.start("--thaw").wait(8) == 0 and never(lambda: not at.frozen(), 0.3), "--thaw leaves a running watcher's pause alone")
        w.kill()
        w.wait()
        check(at.frozen() and at.has("ollama-paused"), "(killed: it is still paused)")
        check(at.start("--thaw").wait(8) == 0 and not at.frozen() and not at.has("ollama-paused"), "--thaw, which systemd runs then, lets it go on")
        w = at.start()
        until(at.frozen)
        w.kill()
        w.wait()
        before = log(at, "thaw")
        w = at.start()
        check(until(lambda: log(at, "thaw") > before and at.frozen()) and never(lambda: not at.frozen()), "a new watcher in the same game lets it go on, then pauses it again")
        w.kill()
        w.wait()
        at.windows = []
        w = at.start()
        check(until(lambda: not at.frozen() and not at.has("ollama-paused")), "a new watcher after the game lets it go on")
        at.group("cgroup.freeze", "0\n")
        at.game(game.pid)
        until(at.frozen)
        at.group("cgroup.freeze", "0\n")
        check(until(lambda: not at.has("ollama-paused")) and never(at.frozen, 0.4), "someone else let it go on: it stays so")
    with Place(AGAIN=0.5) as at:
        at.game(at.program().pid)
        w = at.start()
        until(at.frozen)
        shell = [at.program(), at.program()]
        with open(f"{at.path}/bin/busctl", "w", encoding="utf-8") as f:
            f.write(f"#!/bin/sh\n[ \"$*\" = '--user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus "
                    f"GetConnectionUnixProcessID s org.freedesktop.Notifications' ] && cat '{at.path}/shell'\n")
        os.chmod(f"{at.path}/bin/busctl", 0o755)
        with open(f"{at.path}/shell", "w", encoding="utf-8") as f:
            f.write(f"u {shell[0].pid}\n")
        asked = socket.create_connection(("127.0.0.1", at.ollama.getsockname()[1]))
        until(at.notices)
        check(never(lambda: len(at.notices()) > 1), "one notice while the notification server lives")
        with open(f"{at.path}/shell", "w", encoding="utf-8") as f:
            f.write(f"u {shell[1].pid}\n")
        shell[0].kill()  # notify-send doesn't notice that
        check(until(lambda: len(at.notices()) == 2) and at.frozen(), "the shell is started again, and the notice went with it: it is shown again")
        check(not any(n.endswith(".closed") for n in os.listdir(f"{at.path}/notices")), "without asking the new one to close anything")
        subprocess.run(["pkill", "-KILL", "-f", f"{at.path}/bin/notify-send"], check=False)
        check(until(lambda: len(at.notices()) == 3) and at.frozen(), "notify-send fails: shown again too")
        with open(f"{at.path}/press", "w", encoding="utf-8") as f:
            f.write("")
        check(until(lambda: not os.path.exists(f"{at.path}/press")) and never(lambda: len(at.notices()) > 3 or not at.frozen(), 1.2),
              "somebody closes it: that is an answer, and it doesn't come again")
        asked.close()
        with open(f"{at.path}/bin/notify-send", "w", encoding="utf-8") as f:
            f.write(f"#!/bin/sh\necho >>'{at.path}/tries'\nexit 1\n")
        at.windows = []
        until(at.lock)
        at.game(at.program().pid)
        until(at.frozen)
        asked = socket.create_connection(("127.0.0.1", at.ollama.getsockname()[1]))
        at.holds.append(asked)
        time.sleep(1.6)
        tries = len(W.read(f"{at.path}/tries"))
        check(1 < tries < 5 and w.poll() is None and at.frozen(), "no notification server at all: it tries now and then", tries)
    with Place(GONE=10) as at:
        game, looks = at.program(), set()
        at.card(compute={game.pid: 3 << 30}, graphics={game.pid: 5 << 30})
        at.game(game.pid)
        at.start()
        until(lambda: at.frozen() and at.state().get("holder"))
        at.windows = "not a list"
        until(lambda: looks.add(at.state()["at"]) or len(looks) > 4)
        check(len(looks) > 4 and log(at, "thaw") == 0 and at.frozen() and at.state()["holder"]["kind"] == "game",
              "Hyprland's answer can't be used for a few looks: a game that uses CUDA too keeps Ollama paused", at.state())
    with Place() as at:
        game = at.program()
        at.card(compute={game.pid: 3 << 30}, graphics={game.pid: 5 << 30})
        at.game(game.pid)
        w = at.start()
        until(lambda: at.frozen() and at.state().get("holder"))
        at.windows = "not a list"
        check(never(lambda: log(at, "thaw") or at.state()["holder"]["kind"] != "game", FAST["GONE"] + 1.5) and at.frozen() and w.poll() is None,
              "nor does it when that goes on for longer than a job is remembered", at.state())
        at.windows = []
        check(until(lambda: not at.frozen() and at.state()["holder"]["kind"] == "ai"), "an answer without its window lets Ollama go on")
    # The process of the window isn't always one that the card lists: another one of the game draws, there is no NVML, or
    # the driver is silent too (a card that hangs takes Hyprland along)
    for what, card in (("isn't on the card", {"compute": {}, "graphics": {}, "load": {}}), ("is known only by its window, as the driver is silent too", None)):
        with Place() as at:
            game = at.program()
            at.write("card.json", card)
            at.game(game.pid)
            w = at.start()
            until(lambda at=at: at.frozen() and at.state().get("holder"))
            at.windows = "not a list"
            check(never(lambda at=at: log(at, "thaw") or not at.state()["holder"], FAST["GONE"] + 1.5) and at.frozen() and w.poll() is None,
                  f"the same with a game whose window's process {what}", at.state())
            game.kill()
            check(until(lambda at=at: not at.frozen() and at.state()["holder"] is None), "until that process ends", at.state())
    with Place(LOOK=4) as at:
        at.unit(LoadState="loaded", ActiveState="active", ControlGroup="/app.slice/ollama.service", race=True)
        at.game(at.program().pid)
        at.start()
        check(until(lambda: log(at, "thaw") and not at.frozen() and not at.has("ollama-paused"), 3), "a model comes in the moment of the freeze: thawed at once")
        check(never(lambda: at.frozen() or log(at, "freeze") > 1, 5), "and left open for this game")
    with Place() as at:
        at.group("cgroup.procs", "9999911\n9999912\n")
        at.game(at.program().pid)
        at.start()
        check(until(lambda: at.state().get("holder")) and never(lambda: log(at, "freeze")), "a loaded model is never frozen")
        at.group("cgroup.procs", "9999911\n")
        check(until(at.frozen), "once it is unloaded the server is paused")
    # Where it listens is Ollama's own setting (OLLAMA_HOST), and what it is busy with only its connections tell
    for where, address in (("on another port", "127.0.0.1"), ("on every address, which is an IPv6 socket", "::")):
        with Place(OLLAMA_PORT=1) as at:
            server, port = at.server(address)
            at.group("cgroup.procs", f"{server.pid}\n")
            at.game(at.program().pid)
            at.start()
            check(until(at.frozen), f"an Ollama that listens {where} is paused", at.state())
            at.holds.append(socket.create_connection(("127.0.0.1", port)))
            check(until(at.notices), "and a request to it is noticed")
    with Place(OLLAMA_PORT=1) as at:
        at.game(at.program().pid)
        w = at.start()
        check(until(lambda: at.state().get("holder")) and never(lambda: log(at, "freeze")) and w.poll() is None,
              "one whose address can't be told isn't: nobody would hear of a request that waits")
    with Place(OLLAMA_PORT=1) as at:
        server, port = at.server("127.0.0.1", takes=True)
        at.group("cgroup.procs", f"{server.pid}\n")
        pull = socket.create_connection(("127.0.0.1", port))
        pull.sendall(b"POST /api/pull")
        check(server.stdout.readline() == b"taken\n", "(a download: the request is read, and the answer goes on for long)")
        at.game(at.program().pid)
        w = at.start()
        check(until(lambda: at.state().get("holder")) and never(lambda: log(at, "freeze"), 1.2), "an Ollama that is at work for somebody is left alone, also without a model", at.state())
        pull.close()
        check(until(at.frozen), "once that is over it is paused")
        check(w.poll() is None, "(the watcher goes on)")
    # A request that comes between that look and the freeze
    with tempfile.TemporaryDirectory() as folder:
        o, said_to, there = W.Ollama(folder), [], [False, True, False, False]
        o.show = lambda: {"LoadState": "loaded", "ActiveState": "active", "ControlGroup": f"/app.slice/{W.UNIT}"}
        o.processes, o.find_ports, o.systemctl, o.connected = lambda: 1, lambda: {1}, lambda *a: said_to.append(a[0]) or "", lambda: there.pop(0)
        first = o.follow(True)
        check(first is None and said_to == ["freeze", "thaw"] and not o.paused, "a request that is taken in the moment of the freeze: thawed at once", (first, said_to))
        o.follow(True)
        check(said_to[2:] == ["freeze"] and o.paused, "and paused at a later look", said_to)
    for what, unit in (("not running", {"ActiveState": "inactive", "LoadState": "loaded"}), ("not installed", {"ActiveState": "inactive", "LoadState": "not-found"})):
        with Place() as at:
            at.unit(**unit, ControlGroup="")
            at.game(at.program().pid)
            at.start()
            check(until(lambda at=at: at.state().get("holder")) and never(lambda at=at: log(at, "freeze") or at.has("ollama-paused")), f"Ollama {what}: nothing is done")
            if unit["LoadState"] == "not-found":
                check(log(at, "show") == 1, "nor asked again")
    with Place() as at:
        at.unit(LoadState="loaded", ActiveState="active", ControlGroup="/app.slice/ollama.service", fail="freeze")
        at.game(at.program().pid)
        w = at.start()
        check(until(lambda: log(at, "thaw") and not at.frozen() and not at.has("ollama-paused")), "a freeze that fails is taken back")
        check(never(lambda: log(at, "freeze") > 1, 0.4) and w.poll() is None, "and not tried again in this game")
    with Place() as at:
        at.game(at.program().pid)
        w = at.start()
        until(at.frozen)
        at.unit(LoadState="loaded", ActiveState="active", ControlGroup="/app.slice/ollama.service", fail="thaw")
        at.windows = []
        check(until(lambda: log(at, "thaw") > 2) and at.has("ollama-paused") and w.poll() is None, "a thaw that fails is tried again and again")
        at.unit(LoadState="loaded", ActiveState="active", ControlGroup="/app.slice/ollama.service")
        check(until(lambda: not at.frozen() and not at.has("ollama-paused")), "until it works")


def the_notices():
    with Place() as at:
        w = at.start()
        ai, game = at.program(), at.program()
        at.card(compute={ai.pid: 3 << 30})
        until(lambda: at.state().get("holder"))
        at.game(game.pid, fullscreen=2)
        at.windows[0]["class"] = ""
        until(lambda: len(at.state().get("heavy", [])) == 2)
        check(never(at.notices, 1.0), "two at once in full screen: no notice")
        at.windows[0]["fullscreen"] = 0
        check(until(at.notices), "afterwards there is one")
        n = at.notices()[0]["args"]
        check(n[4:] == ["-h", "boolean:x-caelestia4-plain:true", "--wait", "--", "Two heavy apps at once",
                        "sleep and A ‹Game› & more share the graphics card. Close one if it gets slow."],
              "with the names as text, not as markup, and the shell's hint for that", n)
        check(never(lambda: len(at.notices()) > 1), "only one")
        check(ai.poll() is None and game.poll() is None, "both go on")
        at.card()
        check(until(lambda: any(f.endswith(".closed") for f in os.listdir(f"{at.path}/notices"))), "it closes when one of them has ended")
        check(w.poll() is None, "(the watcher goes on)")
    with Place() as at:
        at.start()
        ai, game = at.program(), at.program()
        at.card(compute={ai.pid: 3 << 30})
        at.game(game.pid)
        until(lambda: len(at.state().get("heavy", [])) == 2)
        check(set(at.asked) == {b"j/clients"}, "without a full-screen window Hyprland is asked for its windows only", set(at.asked))
    # Hyprland keeps a window's full screen while another workspace is shown. As it says it (0.57): by the workspace's name,
    # since a special one has no number
    for what, workspace, monitors, shown in (
            ("on the monitor", "5", [("1", ""), ("5", "")], False), ("behind another workspace", "5", [("1", ""), ("2", "")], True),
            ("on a special workspace that is open", "special:games", [("1", "special:games")], False),
            ("on one that is closed", "special:games", [("1", "")], True), ("and the monitors can't be told", "5", None, False)):
        with Place() as at:
            ai, game = at.program(), at.program()
            at.card(compute={ai.pid: 3 << 30})
            at.game(game.pid, fullscreen=2)
            at.windows[0]["workspace"] = {"name": workspace}
            at.monitors = monitors and [{"activeWorkspace": {"id": int(a), "name": a}, "specialWorkspace": {"name": b}} for a, b in monitors]
            at.start()
            until(lambda at=at: len(at.state().get("heavy", [])) == 2)
            check(until(at.notices, 4) if shown else never(at.notices, 1.2), f"a game in full screen {what}: {'a' if shown else 'no'} notice", at.notices())
    with Place() as at:
        os.unlink(f"{at.path}/bin/notify-send")
        os.symlink("/usr/bin/python3", f"{at.path}/bin/python3")
        w = at.start(PATH=f"{at.path}/bin")
        ai, game = at.program(), at.program()
        at.card(compute={ai.pid: 3 << 30})
        at.game(game.pid)
        check(until(lambda: len(at.state().get("heavy", [])) == 2) and never(lambda: w.poll() is not None, 1.0), "without notify-send it goes on")


class FanServer:
    """The other end of the fan socket: keeps what came, and says what it is told to"""

    def __init__(self, path, line):
        self.path, self.line, self.open, self.bytes, self.met, self.client = path, line, False, b"", 0, None
        self.listener = socket.socket(socket.AF_UNIX)
        self.listener.bind(path)
        self.listener.listen()
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        with contextlib.suppress(OSError):
            while True:
                self.client, _ = self.listener.accept()
                with contextlib.suppress(OSError):
                    self.client.sendall(self.line)
                    self.met, self.open = self.met + 1, True  # (after its line: who waits for this may send the rest)
                    while data := self.client.recv(100):
                        self.bytes += data
                self.client.close()
                self.open = False


def fan_line(state="full", board=(0, 5), why="driver"):
    return json.dumps({"v": 1, "state": state, "gpu": [2, 2], "board": list(board), "why": why}).encode() + b"\n"


def the_fans():
    with Place(fans=True) as at:
        w = at.start()
        check(until(lambda: at.state().get("fans", {}).get("state") == "not-set-up"), "no fan server: said, also when nothing is heavy")
        ai = at.program()
        at.card(compute={ai.pid: 3 << 30}, load={ai.pid: 90})
        check(until(lambda: at.state().get("holder")) and never(lambda: at.state()["fans"]["state"] != "not-set-up", 0.8) and w.poll() is None, "turns work without it")
        at.card(compute={ai.pid: 3 << 30})
        time.sleep(FAST["FANS_DOWN"] + 0.3)
        server = FanServer(f"{at.path}/fans.sock", fan_line("partial")[:20])  # a line can come in pieces
        check(until(lambda: at.state()["fans"]["state"] == "off") and server.met == 0, "a model that is only loaded: no connection")
        at.card(compute={ai.pid: 3 << 30}, load={ai.pid: 90})
        check(until(lambda: at.state()["fans"]["state"] == "soon") and until(lambda: server.open), "it works: soon, then the connection")
        server.client.sendall(fan_line("partial")[20:])
        check(until(lambda: at.state()["fans"] == {"state": "partial", "gpu": [2, 2], "board": [0, 5], "why": "driver"}), "what the server says is passed on", at.state()["fans"])
        check(until(lambda: len(server.bytes) > 4) and set(server.bytes) == {ord(".")}, "a sign of life again and again", server.bytes)
        server.client.sendall(b"nonsense\n[1]\n{\"state\": \"slow\", \"gpu\": [1, 1], \"board\": [1, 1]}\n" + fan_line("full", (5, 5), ""))
        check(until(lambda: at.state()["fans"]["state"] == "full"), "broken lines are passed over", at.state()["fans"])
        server.line = fan_line()
        server.client.shutdown(socket.SHUT_RDWR)
        check(until(lambda: server.met == 2 and at.state()["fans"]["state"] == "full"), "the server ended the connection: it asks again")
        at.switch(True, False)
        check(until(lambda: not server.open) and until(lambda: at.state()["fans"]["state"] == "off") and at.state()["holder"], "the fans' switch goes off: closed, and the turn stays")
        at.switch(True, True)
        check(until(lambda: server.open), "and on again")
        w.kill()
        check(until(lambda: not server.open, 2), "killed: the connection is closed")
        w = at.start()
        check(until(lambda: server.open), "(a new one)")
        w.send_signal(signal.SIGTERM)
        check(until(lambda: not server.open, 3), "TERM closes it")
        server.listener.close()
    with Place(fans=True) as at:
        dead = socket.socket(socket.AF_UNIX)
        dead.bind(f"{at.path}/fans.sock")
        dead.close()
        ai = at.program()
        at.card(compute={ai.pid: 3 << 30}, load={ai.pid: 90})
        w = at.start()
        check(until(lambda: at.state().get("fans", {}).get("state") == "failed") and w.poll() is None and at.state()["holder"], "a fan server that is broken: failed, and the turn stays")
    with Place(fans=True) as at:
        server = FanServer(f"{at.path}/fans.sock", b"")
        ai = at.program()
        at.card(compute={ai.pid: 3 << 30}, load={ai.pid: 90})
        at.start()
        until(lambda: server.open)
        for _ in range(3):
            with contextlib.suppress(OSError):
                server.client.shutdown(socket.SHUT_RDWR)
            until(lambda: server.open, 1)
        time.sleep(0.2)
        check(at.state()["fans"]["state"] == "failed", "one that only takes connections and never answers isn't called soon for ever", at.state()["fans"])
        server.listener.close()


def the_rest():
    with Place(hyprland=False) as at:
        ai = at.program()
        at.card(compute={ai.pid: 3 << 30})
        w = at.start()
        check(until(lambda: at.state().get("holder")), "without Hyprland an AI job still gets the turn")
        at.write("card.json", None)
        check(until(at.lock) and until(lambda: at.state().get("heavy") == []) and w.poll() is None, "without NVML too nothing is held, and it goes on")
    with Place() as at, tempfile.TemporaryDirectory() as t:
        at.listener.close()
        os.unlink(f"{at.path}/D/hypr/x/.socket.sock")
        silent = socket.socket(socket.AF_UNIX)
        silent.bind(f"{at.path}/D/hypr/x/.socket.sock")
        silent.listen()
        ear = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        ear.bind(f"{t}/n")
        ear.settimeout(10)
        began = time.monotonic()
        w = at.start(NOTIFY_SOCKET=f"{t}/n")
        heard = [ear.recv(100), ear.recv(100)]
        took = time.monotonic() - began
        check(heard == [b"READY=1", b"WATCHDOG=1"] and 1.9 < took < 5, "a Hyprland that doesn't answer costs 2 seconds; systemd hears that it is ready and alive", (heard, took))
        second = at.start(NOTIFY_SOCKET=f"{t}/n")
        second.wait(5)
        ear.settimeout(0.01)
        heard = []
        with contextlib.suppress(OSError):
            while True:
                heard.append(ear.recv(100))
        check(b"READY=1" in heard, "a second watcher says it is ready before it ends, or systemd would start it over and over", heard)
        w.send_signal(signal.SIGTERM)
        check(w.wait(8) == 0, "TERM ends it also in the middle of a look")
        silent.close()
    check(subprocess.run([sys.executable, "-I", SCRIPT, "--freeze"], capture_output=True, check=False).returncode == 2, "an unknown word is refused")

    # One whole look with the stand-ins, in here
    with Place() as at:
        old, env = {k: getattr(W, k) for k in ("CGROUPS", "FANS_SOCKET", "OLLAMA_PORT")}, dict(os.environ)
        os.environ.update(at.env())
        W.CGROUPS, W.FANS_SOCKET, W.OLLAMA_PORT = f"{at.path}/cgroup", f"{at.path}/fans.sock", at.ollama.getsockname()[1]
        ps = [at.program().pid for _ in range(12)]
        at.windows = [w for part in ("idle", "steam") for w in copy.deepcopy(FIXTURES[part]["windows"])]
        at.windows[-1]["pid"] = ps[0]
        watcher = W.Watcher(W.runtime_folder())
        watcher.card.look = lambda: {"compute": {p: 3 << 30 for p in ps[:3]}, "graphics": {p: 1 << 20 for p in ps}, "load": {ps[0]: 50}}
        times = []
        for _ in range(40):
            began = time.perf_counter()
            watcher.look(False)
            times.append(time.perf_counter() - began)
        check(sorted(times)[20] < 0.02, f"a whole look takes under 20 ms without the card's own time ({sorted(times)[20] * 1000:.1f} ms)", times)
        watcher.stand_down()
        os.environ.clear()
        os.environ.update(env)
        for k, v in old.items():
            setattr(W, k, v)


# ---- 3. NVML and the unit

class Library:
    """NVML's functions as this script calls them, for two cards"""

    def __init__(self, **wrong):
        self.wrong, self.started, self.since = wrong, 0, []

    def nvmlInit_v2(self):
        self.started += 1
        return self.wrong.get("init", 0)

    def nvmlShutdown(self):
        return 0

    def nvmlDeviceGetCount_v2(self, count):
        count._obj.value = 2
        return self.wrong.get("count", 0)

    def nvmlDeviceGetHandleByIndex_v2(self, i, card):
        card._obj.value = i + 1
        return 0

    def fill(self, count, rows, entries):
        if count._obj.value < len(entries):
            count._obj.value = len(entries)
            return 7
        for row, entry in zip(rows, entries):
            for name, value in entry.items():
                setattr(row, name, value)
        count._obj.value = len(entries)
        return 0

    def nvmlDeviceGetComputeRunningProcesses_v3(self, card, count, rows):
        many = [{"pid": 1000 + i, "memory": 1} for i in range(300)] if card.value == 2 else []
        return self.wrong.get("list") or self.fill(count, rows, [{"pid": 10, "memory": 5 << 30}, {"pid": 11, "memory": (1 << 64) - 1}, *many])

    def nvmlDeviceGetGraphicsRunningProcesses_v3(self, card, count, rows):
        return self.fill(count, rows, [{"pid": 20, "memory": 7 << 20}])

    def nvmlDeviceGetProcessUtilization(self, card, rows, count, since):
        self.since.append(since.value)
        return 6 if card.value == 2 else self.fill(count, rows, [{"pid": 10, "load": 40}, {"pid": 10, "load": 30}, {"pid": 12, "load": 4000000}])


def the_card():
    real = ctypes.CDLL
    try:
        lib = Library()
        W.ctypes.CDLL = lambda name: lib
        card = W.Card()
        seen = card.look()
        check(seen and seen["compute"][10] == 10 << 30 and seen["compute"][11] == 0 and len(seen["compute"]) == 302,
              "NVML: a process's memory on all cards is added up, one that isn't known is nothing, and a long list is read whole", seen and len(seen["compute"]))
        check(seen["graphics"] == {20: 14 << 20} and seen["load"] == {10: 40}, "the load; a value that can't be one is left out", seen["load"])
        check(abs(lib.since[0] / 1e6 - time.time()) < 10, "asked for the last seconds")
        card.look()
        check(lib.started == 1, "it is started once")
        lib.wrong["list"] = 999
        check(card.look() is None, "an error: nothing seen")
        lib.wrong.clear()
        check(card.look() is None and lib.started == 1, "and not started again at every look")
        card.again = 0.0
        check(card.look() is not None and lib.started == 2, "but later")

        def missing(name):
            raise OSError(name)
        W.ctypes.CDLL = missing
        check(W.Card().look() is None, "no NVIDIA driver: nothing seen")
        gate = threading.Event()
        W.ctypes.CDLL = lambda name: gate.wait(20) and None
        W.LIMIT, limit = 0.5, W.LIMIT
        card, began = W.Card(), time.monotonic()
        first, second = card.look(), card.look()
        took = time.monotonic() - began
        W.LIMIT = limit
        gate.set()
        check(first is None and second is None and took < 0.95, "a driver that hangs is waited for once, not at every look", took)
    finally:
        W.ctypes.CDLL = real


def the_unit():
    unit = configparser.RawConfigParser(strict=False, delimiters="=", comment_prefixes="#")
    unit.optionxform = str
    unit.read(UNIT, encoding="utf-8")
    s, script = unit["Service"], "/usr/bin/python3 -I %h/.config/quickshell/ii/scripts/caelestia4/gpu-turn-watch.py"
    check(s["ExecStart"] == script and s["ExecStopPost"] == f"-{script} --thaw", "the unit starts the script, and thaws after every end")
    check((s["Type"], s["WatchdogSec"], s["Restart"], s["RestartSec"]) == ("notify", "30", "on-failure", "5") and
          unit["Unit"]["PartOf"] == "graphical-session.target" and "Install" not in unit, "as agreed: only the shell starts it")
    check(s["KillMode"] == "mixed", "only the watcher itself is asked to end, so that it can close its notices")
    check(os.path.isfile(SCRIPT), "the script is where the unit looks")


def run(part):
    said.lines = [f"-- {part.__name__.replace('_', ' ')}"]
    try:
        part()
    except Exception:  # noqa: BLE001 (the other parts still count)
        check(False, f"{part.__name__} came to its end\n{traceback.format_exc()}")
    print("\n".join(said.lines), flush=True)
    return sum(line.startswith("FAIL") for line in said.lines)


# These mostly wait, each for a watcher of its own, so they do it side by side. The others change this process itself, or
# measure time
with concurrent.futures.ThreadPoolExecutor() as pool:
    fails = sum(pool.map(run, (the_turn, the_error, the_switch, the_ollama, the_notices, the_fans)))
fails += sum(map(run, (decisions, the_card, the_unit, the_rest)))
print(f"{fails} failed" if fails else "All passed")
sys.exit(1 if fails else 0)
