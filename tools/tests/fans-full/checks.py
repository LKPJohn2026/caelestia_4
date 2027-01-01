#!/usr/bin/env python3
"""The checks of tools/tests/fans-full/run.sh (run that: it enters the sandbox first).

  python3 -I checks.py REPO          every check
  python3 -I checks.py REPO serve ROOT | normal ROOT
                                     the helper's serve() or normal() as a process of its own, against the made-up
                                     tree in ROOT: what the checks start, kill and start again

The helper (tools/fans-full/fans-full.py) is loaded as it is. Only its two folders (SYS, RUN), its waits and the NVML
class are replaced, and its put(), the one function that writes to a fan, is wrapped: every write is logged, and then
done to plain files the way the driver does it (a write of 255 to pwmN makes pwmN_enable read 1, and so on).
"""
import errno
import importlib.util
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time

REPO = os.path.abspath(sys.argv[1])
HELPER = os.path.join(REPO, "tools/fans-full/fans-full.py")
SETUP = os.path.join(REPO, "tools/fans-full-setup.sh")
ME = os.path.abspath(__file__)
CARD = "GPU-made-up-1"


def load():
    spec = importlib.util.spec_from_file_location("fans_full", HELPER)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


# ---- the made-up computer

def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    whole(path, f"{text}\n")


def whole(path, text):
    """All at once, as a real /sys does it: the helper may read the file at this very moment."""
    new = os.path.join(os.path.dirname(path), f".{os.path.basename(path)}.test")
    with open(new, "w") as f:
        f.write(text)
    os.replace(new, path)


def read(path):
    """(A file of a real /sys is never empty. The helper's write empties the made-up one first and fills it then, so an
    empty one is read again.)"""
    end = time.monotonic() + 1
    while True:
        with open(path) as f:
            text = f.read().strip()
        if text or time.monotonic() > end:
            return text
        time.sleep(0.001)


class Tree:
    """A /sys with one fan driver, and what the helper is told to do there (ROOT/how.json), so that a helper started
    as another process behaves the same."""

    def __init__(self, root, config="some_board", lease=True, module="nct6687", modes=(2, 2, 1, 2), cards=2):
        self.root = root
        self.sys = os.path.join(root, "sys")
        self.run = os.path.join(root, "run/caelestia4-fans")
        self.hwmon = os.path.join(self.sys, "class/hwmon/hwmon4")
        os.makedirs(self.run)
        # (another driver's folder first: one without the lease file is never the board)
        write(os.path.join(self.sys, "class/hwmon/hwmon2/pwm1"), 90)
        write(os.path.join(self.sys, "class/hwmon/hwmon2/pwm1_enable"), 2)
        for n, mode in enumerate(modes, 1):
            write(self.pwm(n), 255 if mode == 2 else 100)
            write(self.enable(n), mode)
        write(os.path.join(self.hwmon, "pwm9"), 77)  # (a pwm without a mode file is no channel)
        if lease:
            write(self.lease(), 0)
        device = os.path.join(self.sys, "devices/platform/made-up.1")
        driver = os.path.join(self.sys, "bus/platform/drivers", module)
        os.makedirs(device)
        os.makedirs(driver)
        os.makedirs(os.path.join(self.sys, "module", module))
        os.symlink(device, os.path.join(self.hwmon, "device"))
        os.symlink(driver, os.path.join(device, "driver"))
        os.symlink(os.path.join(self.sys, "module", module), os.path.join(driver, "module"))
        if config is not None:
            write(os.path.join(self.sys, "module/nct6687/parameters/fan_config"), config)
        self.how({})
        self.nvml({"cards": {CARD: {"max": 100, "fans": [{"policy": 0, "target": 30} for _ in range(cards)]}}} if cards
                  else {"cards": {}})
        write(self.log(), "")

    def pwm(self, n):
        return os.path.join(self.hwmon, f"pwm{n}")

    def enable(self, n):
        return os.path.join(self.hwmon, f"pwm{n}_enable")

    def lease(self):
        return os.path.join(self.hwmon, "fan_control_watchdog")

    def log(self):
        return os.path.join(self.root, "writes.log")

    def how(self, how):
        """refuse: [N] a write of 255 fails after the manual bit is set; stuck: [N] a write of 2 is taken and changes
        nothing; no_lease: the lease can't be written; sticky: the card's policy stays manual after "default";
        card_fails: the card's set call fails; card_half: it fails after it switched the fan to manual; card_stuck:
        the card's "default" call fails; no_nvml: no library; linger: seconds a served helper stays without a
        client."""
        whole(os.path.join(self.root, "how.json"), json.dumps(how))

    def nvml(self, state=None):
        path = os.path.join(self.root, "nvml.json")
        if state is not None:
            whole(path, json.dumps(state))
        with open(path) as f:
            return json.load(f)

    def fan(self, i):
        return self.nvml()["cards"][CARD]["fans"][i]

    def writes(self):
        """Every write to a fan so far, as "name=value"; "nvml ..." for the card's calls."""
        with open(self.log()) as f:
            return [line.strip() for line in f if line.strip()]

    def board_writes(self):
        return [w for w in self.writes() if not w.startswith("nvml ")]

    def modes(self):
        return [int(read(self.enable(n))) for n in range(1, 5)]

    def taken(self):
        with open(os.path.join(self.run, "taken.json")) as f:
            return json.load(f)

    def expire(self):
        """The driver's timer ran out: it puts every channel it saved back, and its lease reads 0."""
        for n in range(1, 5):
            if read(self.pwm(n)) == "255" and read(self.enable(n)) == "1":
                write(self.enable(n), 2)
        write(self.lease(), 0)


def wire(mod, root, fast=False):
    """The helper against the tree in ROOT."""
    mod.SYS = os.path.join(root, "sys")
    mod.RUN = os.path.join(root, "run/caelestia4-fans")
    real_put = mod.put
    log = os.path.join(root, "writes.log")

    def how():
        with open(os.path.join(root, "how.json")) as f:
            return json.load(f)

    if fast:
        mod.TICK, mod.CHECK, mod.SILENT, mod.LINGER = 0.05, 0.4, 2.0, how().get("linger", 0.8)

    def note(text):
        with open(log, "a") as f:
            f.write(f"{text}\n")

    def put(path, value):
        name = os.path.basename(path)
        folder = os.path.dirname(path)
        note(f"{name}={value}")
        # (what "normal" needs must be on disk before anything is written)
        with open(os.path.join(mod.RUN, "taken.json")) as f:
            taken = json.load(f)
        h = how()
        if name == mod.LEASE_FILE:
            if h.get("no_lease"):
                raise OSError(errno.EIO, "made up: the lease can't be set")
            real_put(path, value)
        elif name.endswith("_enable"):
            n = int(name[3:-7])
            assert n in taken["board"], f"pwm{n}_enable written, but it isn't in taken.json"
            if n in h.get("stuck", []):
                real_put(path, value)   # (the value is allowed)
                write(path, 1)          # ...and the driver's bit stays as it was
            else:
                real_put(path, value)
        else:
            n = int(name[3:])
            assert n in taken["board"], f"pwm{n} written, but it isn't in taken.json"
            if read(os.path.join(folder, mod.LEASE_FILE)) != str(mod.LEASE):
                note(f"UNLEASED {name}")
            write(f"{path}_enable", 1)  # the driver sets the manual bit first, and leaves it when the write fails
            if n in h.get("refuse", []):
                raise OSError(errno.EIO, "made up: refused")
            real_put(path, value)

    class Nvml:
        """The card: its state in ROOT/nvml.json, so that "normal" in another process finds what "serve" left."""

        def __init__(self):
            self.path = os.path.join(root, "nvml.json")
            if how().get("no_nvml"):
                raise mod.NvmlError("made up: no library")

        def state(self):
            with open(self.path) as f:
                return json.load(f)

        def change(self, card, fan, **values):
            state = self.state()
            state["cards"][card]["fans"][fan].update(values)
            with open(self.path + ".new", "w") as f:
                json.dump(state, f)
            os.replace(self.path + ".new", self.path)

        def cards(self):
            return sorted(self.state()["cards"])

        def fans(self, card):
            return len(self.state()["cards"][card]["fans"])

        def policy(self, card, fan):
            return self.state()["cards"][card]["fans"][fan]["policy"]

        def target(self, card, fan):
            return self.state()["cards"][card]["fans"][fan]["target"]

        def maximum(self, card):
            return self.state()["cards"][card]["max"]

        def set_full(self, card, fan):
            note(f"nvml full {fan}")
            with open(os.path.join(mod.RUN, "taken.json")) as f:
                assert [card, fan] in json.load(f)["gpu"], "the card's fan set, but it isn't in taken.json"
            if how().get("card_fails"):
                raise mod.NvmlError("made up: not permitted")
            if how().get("card_half"):
                self.change(card, fan, policy=1)  # (the speed stays the one it had)
                raise mod.NvmlError("made up: failed half way")
            self.change(card, fan, policy=1, target=self.maximum(card))

        def set_default(self, card, fan):
            note(f"nvml default {fan}")
            if how().get("card_stuck"):
                raise mod.NvmlError("made up: the card can't be asked")
            self.change(card, fan, target=30, policy=1 if how().get("sticky") else 0)

        def set_auto(self, card, fan):
            note(f"nvml auto {fan}")
            self.change(card, fan, policy=0)

        def close(self):
            pass

    mod.put = put
    mod.Nvml = Nvml
    if not fast:
        mod.say = lambda text: None  # (in this process: the checks say what happened)
    return real_put


# ---- as a process of its own

def child(what, root):
    mod = load()
    wire(mod, root, fast=True)
    if what == "normal":
        return mod.normal()
    listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    listener.bind(os.path.join(root, "sock"))
    listener.listen(8)
    fans = mod.left_behind()  # (as main() does)
    mod.normal(fans)
    return mod.serve(listener, fans, mod.notifier())


if len(sys.argv) == 4:
    sys.exit(child(sys.argv[2], sys.argv[3]))


# ---- the checks

fails = checks = 0
tmp = tempfile.mkdtemp(prefix="fans-full.")
count = 0


def check(name, ok, detail=""):
    global fails, checks
    checks += 1
    if ok:
        print(f"ok: {name}")
    else:
        fails += 1
        print(f"FAIL: {name}" + (f"\n    {detail}" if detail != "" else ""))


def tree(**options):
    global count
    count += 1
    return Tree(os.path.join(tmp, f"t{count}"), **options)


def fresh(t):
    mod = load()
    wire(mod, t.root)
    return mod, mod.Fans()


def normal_again(t):
    return t.modes() == [2, 2, 1, 2] and read(t.lease()) == "0" and [t.fan(i)["policy"] for i in (0, 1)] == [0, 0]


ALLOWED = {"pwm1=255", "pwm2=255", "pwm3=255", "pwm4=255", "pwm1_enable=2", "pwm2_enable=2", "pwm3_enable=2",
           "pwm4_enable=2", "fan_control_watchdog=60", "fan_control_watchdog=0"}

# -- a whole round: up, a look, down
t = tree()
mod, fans = fresh(t)
fans.full()
status = fans.status()
check("up: the channels on their own curve are at 255 and the card's fans at their maximum",
      [read(t.pwm(n)) for n in (1, 2, 4)] == ["255"] * 3 and t.modes() == [1, 1, 1, 1]
      and [t.fan(i) for i in (0, 1)] == [{"policy": 1, "target": 100}] * 2, (t.modes(), t.nvml()))
check("up: it says full, with every fan counted",
      status == {"v": 1, "state": "full", "gpu": [2, 2], "board": [3, 3], "why": ""}, status)
check("up: the lease is on before the first channel is written",
      t.board_writes()[0] == "fan_control_watchdog=60" and not any(w.startswith("UNLEASED") for w in t.writes()),
      t.writes())
check("up: what it took is written down (the wrapped put fails when it isn't there before the write)",
      t.taken() == {"v": 1, "gpu": [[CARD, 0], [CARD, 1]], "board": [1, 2, 4]}, t.taken())
check("a channel that was in manual mode already is left alone",
      read(t.pwm(3)) == "100" and not any(w.startswith("pwm3") for w in t.writes()), t.writes())
check("the other driver's folder is never written to",
      read(os.path.join(t.sys, "class/hwmon/hwmon2/pwm1")) == "90" and read(os.path.join(t.hwmon, "pwm9")) == "77")
before = len(t.writes())
fans.check()
check("a look with nothing changed only renews the lease", t.writes()[before:] == ["fan_control_watchdog=60"],
      t.writes()[before:])
done = fans.normal()
check("down: every channel reads automatic again, the lease is off, the card has its own control back",
      done and t.modes() == [2, 2, 1, 2] and read(t.lease()) == "0"
      and [t.fan(i) for i in (0, 1)] == [{"policy": 0, "target": 30}] * 2, (t.modes(), read(t.lease()), t.nvml()))
check("down: nothing is left written down", t.taken() == {"v": 1, "gpu": [], "board": []}, t.taken())
check("only 255, automatic (2) and the lease were ever written to the board",
      set(t.board_writes()) <= ALLOWED and len(t.board_writes()) >= 8, t.board_writes())
check("the card only got: full, default", {w.rsplit(" ", 1)[0] for w in t.writes() if w.startswith("nvml")}
      == {"nvml full", "nvml default"}, t.writes())

# -- put() itself: no other value gets through, whoever calls it
real_put = wire(load(), t.root)
refused = []
for name, value in (("pwm1", "128"), ("pwm1", "0"), ("pwm1", "254"), ("pwm1_enable", "1"), ("pwm1_enable", "0"),
                    ("fan_control_watchdog", "300"), ("fan_control_watchdog", "1"), ("pwm1_auto_point1_pwm", "255"),
                    ("temp1_max", "255"), ("fan_config", "2")):
    try:
        real_put(os.path.join(t.hwmon, name), value)
        refused.append(f"{name}={value} was written")
    except ValueError:
        pass
    except OSError:
        refused.append(f"{name}={value} was tried")
check("put() refuses every other value and file (a lower speed, manual mode, a longer lease)",
      not refused and read(t.pwm(1)) == "255" and t.modes() == [2, 2, 1, 2], refused)
try:
    real_put(os.path.join(t.hwmon, "pwm7"), "255")
    made = True
except OSError:
    made = os.path.exists(os.path.join(t.hwmon, "pwm7"))
check("put() makes no file that isn't there", not made)

# -- the safety rule: the map for a board the driver doesn't know
for label, options, why in (
        ("fan_config reads default", {"config": "default"}, "driver"),
        ("fan_config can't be read", {"config": None}, "driver"),
        ("the lease belongs to a driver this doesn't know", {"module": "other"}, "driver"),
        ("there is no fan_control_watchdog file", {"lease": False}, "no-lease")):
    t = tree(**options)
    mod, fans = fresh(t)
    fans.full()
    status = fans.status()
    fans.check()
    fans.normal()
    check(f"{label}: nothing is written to the board, before or after",
          t.board_writes() == [] and t.modes() == [2, 2, 1, 2], t.board_writes())
    check(f"{label}: it says {why}, and partial as the card's fans are up",
          status["why"] == why and status["state"] == "partial" and status["gpu"] == [2, 2] and status["board"][0] == 0,
          status)

# -- the safety rule again, while the fans are up: the driver loaded anew, with another map or under another number
def reloaded(t):
    """What a fan driver that starts anew shows: every channel on its own curve, no lease."""
    for n in (1, 2, 4):
        write(t.enable(n), 2)
    write(t.lease(), 0)


def as_default(t):
    reloaded(t)
    write(os.path.join(t.sys, "module/nct6687/parameters/fan_config"), "default")


def as_another(t):
    # (the same folder name, now a driver without the link that says which module it is)
    reloaded(t)
    os.unlink(os.path.join(t.hwmon, "device"))


def renumbered(t):
    reloaded(t)
    os.rename(t.hwmon, os.path.join(t.sys, "class/hwmon/hwmon7"))
    t.hwmon = os.path.join(t.sys, "class/hwmon/hwmon7")


for label, change, why in (
        ("the driver is loaded again with the map for an unlisted board", as_default, "driver"),
        ("the folder's number now belongs to another driver", as_another, "driver"),
        ("the driver is loaded again under another folder number", renumbered, "")):
    for at in ("look", "end"):
        t = tree()
        mod, fans = fresh(t)
        fans.full()
        change(t)
        before = len(t.board_writes())
        if at == "look":
            fans.check()
            status = fans.status()
            check(f"{label}, at the 20 s look: nothing is written, and it says so",
                  t.board_writes()[before:] == [] and status["board"][0] == 0 and status["why"] == why
                  and status["state"] == "partial", (t.board_writes()[before:], status))
            check(f"{label}, at the 20 s look: the board's channels are not written down as taken any more",
                  t.taken()["board"] == [] and len(t.taken()["gpu"]) == 2, t.taken())
        done = fans.normal()
        check(f"{label}, at the {at}: going back to normal writes nothing to the board either",
              done and t.board_writes()[before:] == [] and t.modes() == [2, 2, 1, 2]
              and t.taken() == {"v": 1, "gpu": [], "board": []}, (done, t.board_writes()[before:], t.taken()))

# -- a refused write
t = tree()
t.how({"refuse": [2]})
mod, fans = fresh(t)
fans.full()
status = fans.status()
check("a refused write: that channel gets 2 again, the others are given back, the lease is ended",
      t.modes() == [2, 2, 1, 2] and read(t.lease()) == "0" and "pwm2_enable=2" in t.writes()
      and "pwm4=255" not in t.writes(), (t.modes(), t.writes()))
check("a refused write: it says refused, the card's fans stay up",
      status["why"] == "refused" and status["board"] == [0, 3] and status["gpu"] == [2, 2]
      and status["state"] == "partial", status)
before = len(t.board_writes())
fans.check()
fans.normal()
t.how({})
mod, fans = fresh(t)
fans.full()
status = fans.status()
fans.normal()
check("a refused write: the board is not tried again, also by the next one that starts",
      len(t.board_writes()) == before and status["why"] == "refused" and t.modes() == [2, 2, 1, 2],
      t.board_writes()[before:])

# -- a channel that doesn't come back
t = tree()
mod, fans = fresh(t)
fans.full()
t.how({"stuck": [2]})
done = fans.normal()
check("a channel that doesn't come back: tried three times, the lease stays armed for the kernel",
      not done and t.writes().count("pwm2_enable=2") == 3 and read(t.lease()) == "60"
      and "fan_control_watchdog=0" not in t.writes() and t.modes() == [2, 1, 1, 2], (t.modes(), t.writes()))
check("a channel that doesn't come back: it stays written down, and \"normal\" says so (exit 1)",
      t.taken()["board"] == [2] and mod.normal() == 1, t.taken())
t.how({})
check("...and the next \"normal\" gets it back and ends the lease",
      mod.normal() == 0 and t.modes() == [2, 2, 1, 2] and read(t.lease()) == "0" and t.taken()["board"] == [])

# -- the lease can't be set
t = tree()
t.how({"no_lease": True})
mod, fans = fresh(t)
fans.full()
status = fans.status()
check("the lease can't be set: no channel is written", status["why"] == "no-lease" and t.modes() == [2, 2, 1, 2]
      and not any(w.startswith("pwm") for w in t.writes()), (status, t.writes()))
fans.normal()

# -- somebody else, meanwhile
t = tree()
mod, fans = fresh(t)
fans.full()
write(t.enable(2), 2)  # (as CoolerControl or a person would)
write(t.pwm(2), 140)
before = len(t.writes())
fans.check()
status = fans.status()
check("a channel someone else set back to automatic is let go, not written again",
      not any(w.startswith("pwm2") for w in t.writes()[before:]) and status["board"] == [2, 3]
      and status["state"] == "partial", (t.writes()[before:], status))
before = len(t.writes())
fans.normal()
check("...and going back to normal doesn't touch it either",
      not any(w.startswith("pwm2") for w in t.writes()[before:]) and read(t.pwm(2)) == "140"
      and t.modes() == [2, 2, 1, 2] and read(t.lease()) == "0", t.writes()[before:])

# -- a chip that takes its time: the driver reads back the speed reached so far, not the one that was asked for
t = tree()
mod, fans = fresh(t)
real, reached = mod.put, {"now": 120}


def slow(path, value):
    real(path, value)
    if value == "255":
        write(path, reached["now"])


mod.put = slow
fans.full()
status = fans.status()
check("a chip whose fans are still on their way up: it says full, since every write was taken",
      status["state"] == "full" and status["board"] == [3, 3] and read(t.pwm(1)) == "120", status)
seen = []
for speed in (200, 254, 254):
    for n in (1, 2, 4):
        write(t.pwm(n), speed)
    before = len(t.writes())
    fans.check()
    seen.append((t.writes()[before:], fans.status()["board"]))
check("...and the looks that follow write no speed again, also when it never reads 255",
      seen == [(["fan_control_watchdog=60"], [3, 3])] * 3, seen)
write(t.pwm(2), 100)  # (somebody set it lower)
before = len(t.writes())
fans.check()
check("...but one that reads lower than before was set by somebody, and is set to full again",
      t.writes()[before:] == ["pwm2=255", "fan_control_watchdog=60"], t.writes()[before:])
check("...and the end gives them back", fans.normal() and normal_again(t), t.modes())

t = tree()
mod, fans = fresh(t)
fans.full()
write(t.pwm(1), 100)
before = len(t.writes())
fans.check()
check("a channel that somebody set lower by hand is at full speed again after the look",
      t.writes()[before:] == ["pwm1=255", "fan_control_watchdog=60"] and read(t.pwm(1)) == "255", t.writes()[before:])
fans.normal()

t = tree()
mod, fans = fresh(t)
fans.full()
t.expire()
before = len(t.writes())
fans.check()
check("the lease ran out (after a sleep): the channels the kernel gave back are taken again, the lease first",
      t.writes()[before:] == ["fan_control_watchdog=60", "pwm1=255", "pwm2=255", "pwm4=255"]
      and fans.status()["board"] == [3, 3], t.writes()[before:])
fans.normal()

t = tree()
mod, fans = fresh(t)
fans.full()
write(t.lease(), 0)  # (somebody ended the lease; the kernel gave nothing back)
before = len(t.writes())
fans.check()
check("the lease reads 0 with the channels still at 255 by hand: they stay held, and the lease is armed again",
      t.writes()[before:] == ["fan_control_watchdog=60"] and fans.status()["board"] == [3, 3]
      and t.taken()["board"] == [1, 2, 4], (t.writes()[before:], fans.status(), t.taken()))
done = fans.normal()
check("...and the end gives every one of them back",
      done and t.modes() == [2, 2, 1, 2] and read(t.lease()) == "0" and t.taken()["board"] == [],
      (done, t.modes(), read(t.lease())))

t = tree()
mod, fans = fresh(t)
fans.full()
write(t.lease(), 0)
write(t.enable(2), 2)
before = len(t.writes())
fans.check()
check("the lease reads 0 and one channel reads automatic: that one is taken again, the others stay held",
      t.writes()[before:] == ["fan_control_watchdog=60", "pwm2=255"] and fans.status()["board"] == [3, 3],
      (t.writes()[before:], fans.status()))
check("...and the end gives all three back", fans.normal() and t.modes() == [2, 2, 1, 2] and read(t.lease()) == "0",
      t.modes())

t = tree()
mod, fans = fresh(t)
fans.full()
state = t.nvml()
state["cards"][CARD]["fans"][1] = {"policy": 0, "target": 30}  # (a driver reset, or another tool)
t.nvml(state)
before = len(t.writes())
fans.check()
check("a card's fan that something reset is set again at the next look",
      t.writes()[before:] == ["nvml full 1", "fan_control_watchdog=60"] and t.fan(1) == {"policy": 1, "target": 100}
      and fans.status()["gpu"] == [2, 2], t.writes()[before:])
fans.normal()

t = tree()
state = t.nvml()
state["cards"][CARD]["fans"][0] = {"policy": 1, "target": 55}
t.nvml(state)
mod, fans = fresh(t)
fans.full()
status = fans.status()
fans.normal()
check("a card's fan somebody set by hand is left alone, up and down",
      t.fan(0) == {"policy": 1, "target": 55} and "nvml full 0" not in t.writes()
      and "nvml default 0" not in t.writes() and status["gpu"] == [1, 2] and status["state"] == "partial",
      (t.writes(), status))

t = tree()
t.how({"sticky": True})
mod, fans = fresh(t)
fans.full()
done = fans.normal()
check("the card's policy is still manual after the default call: the second call is made",
      done and t.writes().count("nvml auto 0") == 1 and t.writes().count("nvml auto 1") == 1
      and [t.fan(i)["policy"] for i in (0, 1)] == [0, 0], t.writes())

# -- the card's maximum is its own answer: NVIDIA's library itself is stood in for here, under the helper's own class
class Library:
    """The calls of libnvidia-ml the helper's set_full makes, for one fan."""

    def __init__(self, high, target):
        self.high, self.target, self.set = high, target, []

    def nvmlDeviceGetMinMaxFanSpeed(self, handle, low, high):
        low._obj.value, high._obj.value = 0, self.high
        return 0

    def nvmlDeviceGetTargetFanSpeed(self, handle, fan, value):
        value._obj.value = self.target
        return 0

    def nvmlDeviceSetFanSpeed_v2(self, handle, fan, speed):
        self.set.append(speed.value)
        return 0


def set_full(high, target):
    """What the helper's own Nvml.set_full writes with a card that says HIGH is the maximum, its fan at TARGET."""
    real = load()
    nvml = real.Nvml.__new__(real.Nvml)
    nvml.lib, nvml.handles = Library(high, target), {CARD: 1}
    try:
        nvml.set_full(CARD, 0)
    except real.NvmlError:
        return "refused", nvml.lib.set
    return "set", nvml.lib.set


check("the card's maximum is what its fan is set to", set_full(100, 60) == ("set", [100]), set_full(100, 60))
check("a maximum the fan runs at already is set (nothing lower)", set_full(60, 60) == ("set", [60]), set_full(60, 60))
check("a card that says its maximum is 0: nothing is set", set_full(0, 60) == ("refused", []), set_full(0, 60))
check("a card that names a maximum below the fan's speed: nothing is set", set_full(20, 60) == ("refused", []),
      set_full(20, 60))

t = tree()
t.how({"card_fails": True})
mod, fans = fresh(t)
fans.full()
status = fans.status()
check("the card refuses: it says so, and the board's fans are up all the same",
      status == {"v": 1, "state": "partial", "gpu": [0, 2], "board": [3, 3], "why": "refused"}, status)
fans.normal()
check("...and they are given back", [t.fan(i)["policy"] for i in (0, 1)] == [0, 0] and t.modes() == [2, 2, 1, 2])

t = tree()
t.how({"card_half": True})
mod, fans = fresh(t)
fans.full()
status = fans.status()
check("the card's set call fails after it switched the fan to manual: the fan has its own control back at once",
      [t.fan(i) for i in (0, 1)] == [{"policy": 0, "target": 30}] * 2 and t.writes().count("nvml default 0") == 1
      and status["gpu"] == [0, 2] and status["why"] == "refused" and status["state"] == "partial",
      (t.nvml(), t.writes(), status))
for _ in range(3):
    fans.check()
status = fans.status()
check("...and it is not set again at the looks that follow, which still say why",
      [w for w in t.writes() if w.startswith("nvml full")] == ["nvml full 0", "nvml full 1"]
      and [t.fan(i)["policy"] for i in (0, 1)] == [0, 0] and status["gpu"] == [0, 2] and status["why"] == "refused",
      (t.writes(), status))
fans.normal()
t.how({})
fans.full()
check("...but at the next connection it is tried once more", fans.status()["gpu"] == [2, 2]
      and fans.status()["why"] == "" and [t.fan(i) for i in (0, 1)] == [{"policy": 1, "target": 100}] * 2,
      fans.status())
fans.normal()

t = tree()
t.how({"card_half": True, "card_stuck": True})
mod, fans = fresh(t)
fans.full()
for _ in range(2):
    fans.check()
check("the set call fails half way and the fan can't be given back either: not set again, and still written down",
      [w for w in t.writes() if w.startswith("nvml full")] == ["nvml full 0", "nvml full 1"]
      and t.taken()["gpu"] == [[CARD, 0], [CARD, 1]], (t.writes(), t.taken()))
t.how({})
fans.check()
status = fans.status()
check("...so the first look at which the card answers gives it back, with the client still there",
      [t.fan(i) for i in (0, 1)] == [{"policy": 0, "target": 30}] * 2 and t.taken()["gpu"] == []
      and status["gpu"] == [0, 2] and status["why"] == "refused", (t.nvml(), t.taken(), status))
fans.check()
check("...and it isn't set again after that", [w for w in t.writes() if w.startswith("nvml full")] == ["nvml full 0", "nvml full 1"]
      and [t.fan(i)["policy"] for i in (0, 1)] == [0, 0], t.writes())
fans.normal()

t = tree()
t.how({"card_half": True, "card_stuck": True})
mod, fans = fresh(t)
fans.full()
t.how({})
check("a fan that couldn't be given back, and no look before the end: the end gives it back", fans.normal()
      and [t.fan(i)["policy"] for i in (0, 1)] == [0, 0] and t.taken()["gpu"] == [], t.nvml())

t = tree()
t.how({"no_nvml": True})
mod, fans = fresh(t)
fans.full()
check("the card can't be asked at the connection: the board's fans are up all the same",
      fans.status()["gpu"] == [0, 0] and fans.status()["board"] == [3, 3] and t.fan(0)["policy"] == 0, fans.status())
t.how({})
fans.check()
status = fans.status()
check("...and the first look at which it answers takes its fans, written down first",
      status == {"v": 1, "state": "full", "gpu": [2, 2], "board": [3, 3], "why": ""}
      and t.taken() == {"v": 1, "gpu": [[CARD, 0], [CARD, 1]], "board": [1, 2, 4]}, (status, t.taken()))
check("...and the end gives them back", fans.normal() and normal_again(t) and t.taken()["gpu"] == [], (t.nvml(), t.taken()))

t = tree()
state = t.nvml()
state["cards"][CARD]["fans"][0] = {"policy": 1, "target": 55}
t.nvml(state)
mod, fans = fresh(t)
fans.full()
t.nvml({"cards": {CARD: {"max": 100, "fans": [{"policy": 0, "target": 30}, {"policy": 1, "target": 100}]}}})
fans.check()
check("a fan that was set by hand at the connection is taken once it is the card's again", fans.status()["gpu"] == [2, 2]
      and t.taken()["gpu"] == [[CARD, 0], [CARD, 1]], (fans.status(), t.taken()))
os.unlink(os.path.join(t.run, "taken.json"))
os.mkdir(os.path.join(t.run, "taken.json.new"))
t.nvml({"cards": {CARD: {"max": 100, "fans": [{"policy": 1, "target": 100}] * 2 + [{"policy": 0, "target": 30}]}}})
before = len(t.writes())
try:
    fans.card.check()  # (the board's writes need taken.json here)
    new = fans.card.find()
    fans.take_more(new)
except (AssertionError, AttributeError) as e:
    new = e
check("one that can't be written down isn't taken", new == {(CARD, 2)} and t.writes()[before:] == [] and t.fan(2)["policy"] == 0,
      (new, t.writes()[before:]))

t = tree(config="default", cards=0)
t.how({"no_nvml": True})
mod, fans = fresh(t)
fans.full()
status = fans.status()
fans.normal()
check("no card and a board it must not touch: failed, and nothing written",
      status["state"] == "failed" and status["gpu"] == [0, 0] and t.writes() == [], status)

t = tree()
shutil.rmtree(t.run)
mod, fans = fresh(t)
fans.full()
status = fans.status()
check("what it would take can't be written down: no fan is touched",
      t.writes() == [] and status["state"] == "failed" and t.modes() == [2, 2, 1, 2], (t.writes(), status))

# -- what an earlier run could not give back is the next run's to give back
def begin(t):
    """A helper that starts, as main() does before it serves."""
    mod = load()
    wire(mod, t.root)
    fans = mod.left_behind()
    mod.normal(fans)
    return mod, fans


t = tree()
mod, fans = fresh(t)
fans.full()
t.how({"card_stuck": True})
check("the card can't be asked at the end: its fans stay written down", not fans.normal()
      and t.taken()["gpu"] == [[CARD, 0], [CARD, 1]], t.taken())
mod, fans = begin(t)
fans.full()
status = fans.status()
check("the next run still holds them: they count as its own, and stay written down",
      status["gpu"] == [2, 2] and t.taken()["gpu"] == [[CARD, 0], [CARD, 1]], (status, t.taken()))
t.how({})
check("...and its end gives them back to the card", fans.normal()
      and [t.fan(i) for i in (0, 1)] == [{"policy": 0, "target": 30}] * 2 and t.taken()["gpu"] == [], t.nvml())

t = tree()
mod, fans = fresh(t)
fans.full()
t.how({"stuck": [2]})
fans.normal()
mod, fans = begin(t)
fans.full()
done = fans.normal()
check("a channel an earlier run could not give back: the next run's end leaves the lease armed for it",
      not done and read(t.lease()) == "60" and "fan_control_watchdog=0" not in t.writes()
      and t.modes() == [2, 1, 1, 2] and t.taken()["board"] == [2], (t.modes(), read(t.lease()), t.taken()))
t.how({})
mod, fans = begin(t)
check("...and the run after that gets it back as it starts, and ends the lease",
      t.modes() == [2, 2, 1, 2] and read(t.lease()) == "0" and t.taken()["board"] == [], (t.modes(), t.taken()))

# -- as a process: clients, their end, a kill
def start(t, what="serve", notify=None):
    env = {k: v for k, v in os.environ.items() if k != "NOTIFY_SOCKET"}
    if notify:
        env["NOTIFY_SOCKET"] = notify
    return subprocess.Popen([sys.executable, "-I", ME, REPO, what, t.root], stderr=subprocess.PIPE, text=True, env=env)


def connect(t, wait=5.0):
    end = time.monotonic() + wait
    while True:
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            sock.connect(os.path.join(t.root, "sock"))
            sock.settimeout(5)
            return sock
        except OSError:
            sock.close()
            if time.monotonic() > end:
                raise
            time.sleep(0.02)


def line(sock):
    data = b""
    while not data.endswith(b"\n"):
        got = sock.recv(4096)
        if not got:
            return None
        data += got
    return json.loads(data.splitlines()[-1])


def until(what, wait=5.0):
    end = time.monotonic() + wait
    while time.monotonic() < end:
        if what():
            return True
        time.sleep(0.02)
    return what()


def up(t):
    return t.modes() == [1, 1, 1, 1] and t.fan(0)["policy"] == 1


t = tree()
systemd = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
systemd.bind(os.path.join(t.root, "notify"))
told = []


def listen():
    while True:
        text = systemd.recv(256).decode()
        told.append(text)
        if text == "STOPPING=1":
            break


ear = threading.Thread(target=listen, daemon=True)
ear.start()
p = start(t, notify=os.path.join(t.root, "notify"))
a = connect(t)
first = line(a)
check("serve: a connection alone puts the fans up, and gets one line that says so",
      first == {"v": 1, "state": "full", "gpu": [2, 2], "board": [3, 3], "why": ""} and up(t), first)
a.send(b"anything at all: 0 30 /etc/passwd\n")
b = connect(t)
second = line(b)
check("serve: a second client gets the same line; what a client sends changes nothing",
      second == first and up(t) and set(t.board_writes()) <= ALLOWED, second)
b.send(b".")
others = [connect(t) for _ in range(3)]
got = []
for s in others:
    try:
        got.append(line(s))
    except OSError:
        got.append(None)
check("serve: the fifth client is turned away, four are served", got.count(None) == 1 and got.count(first) == 2, got)
for s in others:
    s.close()
a.close()
time.sleep(0.3)
check("serve: one client left, the fans stay up", up(t) and p.poll() is None)
for _ in range(8):  # (longer than a look: the lease is renewed meanwhile)
    b.send(b".")
    time.sleep(0.1)
check("serve: the lease is renewed while the client keeps sending",
      up(t) and t.writes().count("fan_control_watchdog=60") >= 2, t.writes())
b.close()
check("serve: the last client gone, everything is back to normal", until(lambda: normal_again(t)),
      (t.modes(), t.nvml()))
try:
    code = p.wait(5)
except subprocess.TimeoutExpired:
    code = None
    p.kill()
check("serve: it ends by itself afterwards (exit 0)", code == 0, (code, p.stderr.read()))
check("serve: over all of that, only 255, automatic and the lease were written",
      set(t.board_writes()) <= ALLOWED, t.board_writes())
ear.join(5)
check("serve: systemd hears ready first, then still alive at every turn, and stopping last",
      told[0] == "READY=1" and told[-1] == "STOPPING=1" and told.count("WATCHDOG=1") >= 20
      and set(told) == {"READY=1", "WATCHDOG=1", "STOPPING=1"}, told[:5] + told[-2:])

t = tree()
deaf = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)  # (a systemd that never reads: the loop must not wait for it)
deaf.bind(os.path.join(t.root, "notify"))
p = start(t, notify=os.path.join(t.root, "notify"))
a = connect(t)
line(a)
began = time.monotonic()
ok = until(lambda: normal_again(t), 6)
took = time.monotonic() - began
check("serve: a client that says nothing is dropped, and the fans go back (2 s here, 30 s installed)",
      ok and 1.5 < took < 5.0, took)
try:
    closed = a.recv(4096) == b""
except OSError:
    closed = True
check("serve: its connection is closed", closed)
a.close()
try:
    code = p.wait(5)
except subprocess.TimeoutExpired:
    code = None
    p.kill()
check("serve: ...also with nobody reading what it tells systemd (exit 0)", code == 0, code)
deaf.close()

t = tree()
p = start(t)
a = connect(t)
line(a)
p.send_signal(signal.SIGTERM)
try:
    code = p.wait(5)
except subprocess.TimeoutExpired:
    code = None
    p.kill()
check("serve: asked to stop (TERM) with a client connected, everything is back before it ends",
      code == 0 and normal_again(t), (code, t.modes()))
a.close()

# -- many connections at once: the loop takes some each turn, and goes on with the rest of its work between them
class Counted:
    """A listening socket that counts how many connections serve() takes in one turn of its loop."""

    def __init__(self, sock):
        self.sock, self.turn, self.most, self.taken = sock, 0, 0, 0

    def fileno(self):
        return self.sock.fileno()

    def setblocking(self, flag):
        self.sock.setblocking(flag)

    def accept(self):
        self.turn += 1
        self.most = max(self.most, self.turn)
        got = self.sock.accept()
        self.taken += 1
        return got

    def alive(self, text):  # (serve tells systemd once at each turn)
        if text == "WATCHDOG=1":
            self.turn = 0


t = tree()
mod = load()
wire(mod, t.root, fast=True)
mod.say = lambda text: None
door = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
door.bind(os.path.join(t.root, "sock"))
door.listen(128)
for _ in range(60):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(os.path.join(t.root, "sock"))
    s.close()
counted = Counted(door)
handlers = {sig: signal.getsignal(sig) for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)}
mod.serve(counted, mod.Fans(), counted.alive)  # (ends by itself: nobody stays connected)
for sig, handler in handlers.items():
    signal.signal(sig, handler)
door.close()
check("serve: 60 connections at once are all taken, but no more than 16 in one turn of the loop",
      counted.taken == 60 and counted.most <= 16, (counted.taken, counted.most))
check("serve: ...and everything is back to normal afterwards", normal_again(t), t.modes())

t = tree()
t.how({"linger": 0.3})
p = start(t)
a = connect(t)
line(a)
t.how({"card_stuck": True, "linger": 0.3})
a.close()
time.sleep(1.5)  # (it would have ended 0.3 s after the last client)
check("serve: the card can't be asked when the last client goes: it stays until the fans are the card's again",
      p.poll() is None and t.fan(0)["policy"] == 1 and t.modes() == [2, 2, 1, 2], (p.poll(), t.nvml(), t.modes()))
t.how({"linger": 0.3})
check("serve: ...which it tries at every look, and then it ends (exit 0)", until(lambda: normal_again(t))
      and until(lambda: p.poll() is not None) and p.returncode == 0 and t.taken()["gpu"] == [], (p.poll(), t.nvml()))
t = tree()
p = start(t)
a = connect(t)
line(a)
t.how({"card_stuck": True})
a.close()
time.sleep(0.5)
p.send_signal(signal.SIGTERM)
check("serve: asked to stop (TERM) while it stays for that, it ends", until(lambda: p.poll() is not None) and p.returncode == 0
      and t.taken()["gpu"] == [[CARD, 0], [CARD, 1]], (p.poll(), t.taken()))
if p.poll() is None:
    p.kill()

t = tree()
p = start(t)
a = connect(t)
line(a)
p.kill()
p.wait()
check("kill -9: the fans are still up, the lease is armed (the kernel's turn) and it is all written down",
      up(t) and read(t.lease()) == "60" and t.taken() == {"v": 1, "gpu": [[CARD, 0], [CARD, 1]], "board": [1, 2, 4]},
      (t.modes(), t.taken()))
a.close()
os.unlink(os.path.join(t.root, "sock"))
n = start(t, "normal")
code = n.wait(10)
check("kill -9, then \"normal\" (ExecStopPost): everything is back and nothing is left written down",
      code == 0 and normal_again(t) and t.taken() == {"v": 1, "gpu": [], "board": []}, (code, t.modes(), t.taken()))
before = len(t.writes())
n = start(t, "normal")
check("\"normal\" with nothing to put back writes nothing", n.wait(10) == 0 and len(t.writes()) == before)

# -- the installed command: two words, root only
def helper(*args, **more):
    return subprocess.run([sys.executable, "-I", HELPER, *args], capture_output=True, text=True, timeout=20, **more)


bad = []
for args in ([], ["full"], ["serve", "x"], ["normal", "100"], ["--help"], ["Serve"], ["serve", "normal"], ["100"],
             ["/sys/class/hwmon"]):
    r = helper(*args, env={"NOTIFY_SOCKET": "/nonexistent", "PATH": "/usr/bin"})
    if r.returncode != 2 or "Usage" not in r.stderr:
        bad.append((args, r.returncode, r.stderr))
check("the helper takes only the words serve and normal (anything else: usage, exit 2)", not bad, bad)
bad = []
for word in ("serve", "normal"):
    r = helper(word)
    if r.returncode != 1 or "only for root" not in r.stderr:
        bad.append((word, r.returncode, r.stderr))
check("the helper does nothing for an account that isn't root", os.geteuid() != 0 and not bad, bad)
with open(HELPER) as f:
    source = f.read()
check("the helper reads one thing from the environment (systemd's NOTIFY_SOCKET) and starts with -I",
      source.count("os.environ") == 1 and "getenv" not in source and source.startswith("#!/usr/bin/python3 -I\n")
      and os.access(HELPER, os.X_OK))
check("the helper runs no other program and names no card or device number",
      not any(word in source for word in ("subprocess", "os.system", "popen", "os.exec", "/dev/", "hwmon0", "hwmon1",
                                          "GPU-")))

# -- the setup tool, in a test root
# systemd and the helper's "normal" are stood in for (C4_FANS_TEST_BIN, which the tool reads in a test root only).
# The stand-in systemctl does what the tool depends on: "enable" makes the link in sockets.target.wants and the socket
# listens, "disable" undoes both. Every call is written down, with whether the stamp was there at that moment. A word in
# FAKE/fail makes that call fail; FAKE/normal-fails makes "normal" fail
FAKE = os.path.join(tmp, "fake")
os.makedirs(FAKE)
with open(os.path.join(FAKE, "systemctl"), "w") as f:
    f.write("""#!/bin/sh
fake=$(dirname "$0")
units=$C4_FANS_ROOT/etc/systemd/system
stamp=no; [ -e "$C4_FANS_ROOT/usr/local/lib/caelestia4/fans-full.stamp" ] && stamp=yes
echo "$* stamp=$stamp" >>"$fake/calls"
[ -e "$fake/fail" ] && grep -qxF -- "$1" "$fake/fail" && exit 1
case $1 in
  enable) mkdir -p "$units/sockets.target.wants" && ln -sf "$units/$3" "$units/sockets.target.wants/$3" && : >"$fake/active" ;;
  disable) rm -f "$units/sockets.target.wants/$3" "$fake/active"; rmdir "$units/sockets.target.wants" 2>/dev/null ;;
  is-active) [ -e "$fake/active" ] || exit 3 ;;
esac
exit 0
""")
with open(os.path.join(FAKE, "normal"), "w") as f:
    f.write("""#!/bin/sh
fake=$(dirname "$0")
echo "normal" >>"$fake/calls"
[ ! -e "$fake/normal-fails" ]
""")
for name in ("systemctl", "normal"):
    os.chmod(os.path.join(FAKE, name), 0o755)


def setup(root, *args, env=None):
    e = {"PATH": os.environ["PATH"], "C4_FANS_ROOT": root, "C4_FANS_TRY_SECONDS": "1.2", "C4_FANS_TEST_BIN": FAKE,
         **(env or {})}
    return subprocess.run([SETUP, *args], capture_output=True, text=True, timeout=60, env=e)


def calls(clear=True):
    """What the tool asked systemd and the helper for since the last time."""
    try:
        with open(os.path.join(FAKE, "calls")) as f:
            got = f.read().splitlines()
    except OSError:
        got = []
    if clear and got:
        os.unlink(os.path.join(FAKE, "calls"))
    return got


def fail(*words):
    with open(os.path.join(FAKE, "fail"), "w") as f:
        f.write("".join(f"{w}\n" for w in words))


def listing(root):
    return sorted(os.path.relpath(os.path.join(d, f), root) for d, _, files in os.walk(root) for f in files)


root = os.path.join(tmp, "setup")
os.makedirs(os.path.join(root, "etc"))
os.makedirs(os.path.join(root, "sys/class/hwmon/hwmon1"))
write(os.path.join(root, "sys/class/hwmon/hwmon1/fan_control_watchdog"), 0)
write(os.path.join(root, "sys/module/nct6687/parameters/fan_config"), "default")
start_files = listing(root)
check("setup: off before anything", setup(root, "status").stdout == "off\n")
r = setup(root, "try")
check("setup: try before enable says what to do", r.returncode == 1 and "enable" in r.stderr, r.stderr)
r = setup(root, "enable")
lib = os.path.join(root, "usr/local/lib/caelestia4")
units = os.path.join(root, "etc/systemd/system")
check("setup: enable says what it will do before it does it, and that this board's fans stay as they are",
      r.returncode == 0 and -1 < r.stdout.find("This will:") < r.stdout.find("Set up.")
      and "doesn't know this board" in r.stdout and "no speed below normal" in r.stdout, r.stdout + r.stderr)
with open(HELPER, "rb") as f1, open(os.path.join(lib, "fans-full"), "rb") as f2:
    same = f1.read() == f2.read()
check("setup: root's copy of the helper, executable, and a stamp everyone can read",
      same and os.stat(os.path.join(lib, "fans-full")).st_mode & 0o777 == 0o755
      and os.stat(os.path.join(lib, "fans-full.stamp")).st_mode & 0o777 == 0o644)
sock_unit = read(os.path.join(units, "caelestia4-fans.socket"))
service = read(os.path.join(units, "caelestia4-fans.service"))
me = subprocess.run(["id", "-un"], capture_output=True, text=True).stdout.strip()
check("setup: the socket is for the account alone", all(x in sock_unit.splitlines() for x in (
    "ListenStream=/run/caelestia4-fans.sock", f"SocketUser={me}", "SocketMode=0600", "WantedBy=sockets.target")),
    sock_unit)
check("setup: the service is the contract's (notify, watchdog, run folder, the fans back after any end, no network)",
      all(x in service.splitlines() for x in (
          "Type=notify", "WatchdogSec=30", "RuntimeDirectory=caelestia4-fans",
          "ExecStart=/usr/local/lib/caelestia4/fans-full serve", "ExecStopPost=/usr/local/lib/caelestia4/fans-full normal",
          "NoNewPrivileges=yes", "ProtectSystem=strict", "ProtectHome=yes", "PrivateNetwork=yes",
          "RestrictAddressFamilies=AF_UNIX", "CapabilityBoundingSet=CAP_SYS_ADMIN"))
      # (an option that brings a device list would shut the card's own device files)
      and not any(x.startswith(("PrivateDevices=", "ProtectClock=", "DeviceAllow=", "DevicePolicy="))
                  for x in service.splitlines()), service)
check("setup: on", setup(root, "status").stdout == "on\n")
check("setup: nothing half written is left", not [f for f in listing(root) if os.path.basename(f).startswith(".")],
      listing(root))
with open(os.path.join(lib, "fans-full"), "a") as f:
    f.write("# another version\n")
check("setup: outdated when the installed helper is another version", setup(root, "status").stdout == "outdated\n")
setup(root, "enable")
os.unlink(os.path.join(units, "caelestia4-fans.service"))
check("setup: outdated when a unit is missing", setup(root, "status").stdout == "outdated\n")
check("setup: enable again puts it right", setup(root, "enable").returncode == 0 and setup(root, "status").stdout == "on\n")

# "on" means the socket is on, not only that the files are there
calls()
fail("daemon-reload")
r = setup(root, "enable")
said = setup(root, "status").stdout
check("setup: an enable that systemd stops half way is not \"on\" (the socket is off by then)",
      r.returncode != 0 and not os.path.exists(os.path.join(FAKE, "active")) and said != "on\n", (r.returncode, said))
check("setup: ...as the stamp is taken away before the old socket is stopped",
      [c for c in calls() if c.startswith("disable --now")] == ["disable --now caelestia4-fans.socket stamp=no"])
fail()
setup(root, "enable")
check("setup: ...and enable once more puts it right", setup(root, "status").stdout == "on\n")
os.unlink(os.path.join(FAKE, "active"))
check("setup: a socket that gave up is not \"on\" either", setup(root, "status").stdout == "outdated\n")
fail("is-active")
check("setup: ...but where systemd can't be asked, the files decide", setup(root, "status").stdout == "on\n")
fail()
setup(root, "enable")
os.unlink(os.path.join(units, "sockets.target.wants/caelestia4-fans.socket"))
check("setup: nor is a socket that is not enabled", setup(root, "status").stdout == "outdated\n")
setup(root, "enable")
calls()
setup(root, "disable")
check("setup: disable takes the stamp away first too",
      [c for c in calls() if c.startswith("disable --now")] == ["disable --now caelestia4-fans.socket stamp=no"])
setup(root, "enable")
check("setup: on again", setup(root, "status").stdout == "on\n")

# try, against a helper serving the test root's socket
t = Tree(os.path.join(tmp, "try"))
t.how({"linger": 60})
os.makedirs(os.path.join(root, "run"))
os.symlink(os.path.join(t.root, "sock"), os.path.join(root, "run/caelestia4-fans.sock"))
p = start(t)
until(lambda: os.path.exists(os.path.join(t.root, "sock")))
r = setup(root, "try")
check("setup: try holds the fans up for its time and prints them before, meanwhile and afterwards",
      r.returncode == 0 and "Before:" in r.stdout and "Meanwhile:" in r.stdout and "Afterwards" in r.stdout
      and "It says: full; graphics card 2 of 2 fans at full speed, board 3 of 3" in r.stdout, r.stdout + r.stderr)
check("setup: after try everything is back to normal", until(lambda: normal_again(t)), t.modes())
held = [connect(t) for _ in range(4)]
for sock in held:
    line(sock)
r = setup(root, "try")
check("setup: try turned away (four clients already) says so in a sentence, without a traceback",
      r.returncode == 1 and "closed the connection" in r.stderr and "Traceback" not in r.stderr, r.stderr)
for sock in held:
    sock.close()
p.terminate()
p.wait(5)
os.unlink(os.path.join(root, "run/caelestia4-fans.sock"))
os.rmdir(os.path.join(root, "run"))

for args in (["enable", "now"], ["status", "x"], ["full"], []):
    r = setup(root, *args)
    if r.returncode != 2:
        check(f"setup: unknown arguments are refused ({args})", False, r.stderr)
        break
else:
    check("setup: unknown arguments are refused", True)

# A socket that systemd holds as failed (a helper that couldn't start) would fail again at the first connection
calls()
setup(root, "enable")
asked = [c.split(" stamp=")[0] for c in calls()]
forget = "reset-failed caelestia4-fans.socket caelestia4-fans.service"
check("setup: enable has systemd forget an earlier failure of the units, after it read them and before the socket starts",
      forget in asked and "daemon-reload" in asked
      and asked.index("daemon-reload") < asked.index(forget) < asked.index("enable --now caelestia4-fans.socket"), asked)
fail("reset-failed")  # (as for units it has never seen)
r = setup(root, "enable")
fail()
check("setup: ...and nothing to forget is no error", r.returncode == 0 and setup(root, "status").stdout == "on\n",
      r.stderr)

# CoolerControl
cooler = os.path.join(root, "etc/coolercontrol/config.toml")
unmanaged = """[devices]
abc = "Made-up card"
def = "made-up board"

[device-settings]

[device-settings.abc]
fan1 = { profile_uid = "0" }
fan2 = { profile_uid = "0" }
logo = { lighting = { mode = "fixed", colors = [[0, 255, 255]] } }

[[profiles]]
uid = "0"
name = "Default"
"""
write(cooler, unmanaged)
setup(root, "disable")
r = setup(root, "enable")
check("setup: CoolerControl that manages no fan doesn't stand in the way", r.returncode == 0, r.stderr)
setup(root, "disable")
write(cooler, unmanaged + '\n[device-settings.def]\nfan4 = { profile_uid = "98d5-made-up" }\npump = { speed_fixed = 30 }\n')
r = setup(root, "enable")
check("setup: refused while CoolerControl steers a fan, and the fan is named",
      r.returncode == 1 and "made-up board: fan4" in r.stderr and "made-up board: pump" in r.stderr
      and "Made-up card" not in r.stderr and "Nothing changed" in r.stderr
      and setup(root, "status").stdout == "off\n" and not os.path.exists(lib), r.stderr)
write(cooler, "[device-settings\nfan1 = ")
r = setup(root, "enable")
check("setup: refused when CoolerControl's settings can't be understood",
      r.returncode == 1 and "can't be read" in r.stderr and setup(root, "status").stdout == "off\n", r.stderr)
os.unlink(cooler)
os.rmdir(os.path.dirname(cooler))

# A fan that can't be put back: disable must not delete the only record of it and say all is well
setup(root, "enable")
os.makedirs(os.path.join(root, "run/caelestia4-fans"))
write(os.path.join(root, "run/caelestia4-fans/taken.json"), "{}")
write(os.path.join(FAKE, "normal-fails"), "")
calls()
r = setup(root, "disable")
check("setup: disable with a fan that can't be put back says it isn't finished (exit 1), and not that it is off",
      r.returncode == 1 and "Not finished" in r.stderr and "Off:" not in r.stdout and "normal" in calls(),
      (r.returncode, r.stdout, r.stderr))
check("setup: ...and keeps the helper and what it wrote down, with the socket off",
      os.path.exists(os.path.join(lib, "fans-full")) and os.path.exists(os.path.join(root, "run/caelestia4-fans/taken.json"))
      and not os.path.exists(os.path.join(FAKE, "active")) and setup(root, "status").stdout == "off\n", listing(root))
r = setup(root, "disable")
check("setup: ...and says the same when it is run again while the fan still can't be put back",
      r.returncode == 1 and os.path.exists(os.path.join(lib, "fans-full")), (r.returncode, r.stderr))
os.unlink(os.path.join(FAKE, "normal-fails"))
r = setup(root, "disable")
check("setup: ...and finishes once the fan goes back", r.returncode == 0 and "Off:" in r.stdout
      and listing(root) == start_files, (r.returncode, r.stdout, listing(root)))

setup(root, "enable")
os.makedirs(os.path.join(root, "run/caelestia4-fans"))
write(os.path.join(root, "run/caelestia4-fans/taken.json"), "{}")
r = setup(root, "disable")
check("setup: disable leaves nothing behind", r.returncode == 0 and listing(root) == start_files
      and not os.path.exists(os.path.join(root, "usr/local/lib/caelestia4"))
      and setup(root, "status").stdout == "off\n", listing(root))

# As root: nothing of the caller's PATH may run, from the first line on, and a test root is refused. "Root" here is
# the only one in a user namespace of this test's own (unshare -r), with nothing more to act on than the test has; the
# command is status, which only reads. Where no such namespace can be made, the text alone is checked
stub = os.path.join(tmp, "bin")
os.makedirs(stub)
ran = os.path.join(tmp, "ran")
for name in ("bash", "env", "dirname", "readlink", "id", "cat", "sha256sum", "cut", "cmp", "systemctl"):
    with open(os.path.join(stub, name), "w") as f:
        f.write(f"#!/bin/sh\necho {name} >>{ran}\nexec /usr/bin/{name} \"$@\"\n")  # (the PATH stays as it came)
    os.chmod(os.path.join(stub, name), 0o755)
as_root = ["/usr/bin/unshare", "-r"]
try:
    namespace = subprocess.run([*as_root, "/usr/bin/id", "-u"], capture_output=True, text=True, timeout=20).stdout == "0\n"
except (OSError, subprocess.SubprocessError):
    namespace = False
if namespace:
    r = subprocess.run([*as_root, SETUP, "status"], capture_output=True, text=True, timeout=60,
                       env={"PATH": f"{stub}:/usr/bin:/bin"})
    looked_up = read(ran).split() if os.path.exists(ran) else []
    check("setup: as root nothing is looked up in the caller's PATH, the shell itself and \"id\" included",
          r.returncode == 0 and r.stdout in ("off\n", "outdated\n", "on\n") and looked_up == [],
          (r.returncode, r.stdout, r.stderr, looked_up))
    r = subprocess.run([*as_root, SETUP, "status"], capture_output=True, text=True, timeout=60,
                       env={"PATH": f"{stub}:/usr/bin:/bin", "C4_FANS_ROOT": root})
    check("setup: a test root is refused as root", r.returncode == 1 and "never as root" in r.stderr and r.stdout == "",
          (r.returncode, r.stdout, r.stderr))
else:
    print("(no user namespace here: the setup tool is not run as root, only its text is checked)")
with open(SETUP) as f:
    text = f.read()
code = [ln for ln in text.splitlines()[1:] if ln.strip() and not ln.startswith("#")]
check("setup: its first line names the shell by its place, its first command fixes root's PATH, and it is executable",
      text.startswith("#!/usr/bin/bash\n") and code[0] == "if ((EUID == 0)); then export PATH=/usr/bin:/bin; fi"
      and "$(id -u)" not in text and "C4_FANS_ROOT is for the tests, never as root." in text
      and os.access(SETUP, os.X_OK), code[0])

shutil.rmtree(tmp, ignore_errors=True)
print(f"fans-full tests: {str(fails) + ' FAILED' if fails else 'OK'} ({checks} checks)")
sys.exit(1 if fails else 0)
