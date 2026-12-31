#!/usr/bin/python3 -I
"""caelestia4: root's part of "Fans at full speed meanwhile" (Nexus > Power & idle). tools/fans-full-setup.sh installs a
copy as /usr/local/lib/caelestia4/fans-full; systemd starts it, nobody else does.

  fans-full serve    for caelestia4-fans.service: the socket /run/caelestia4-fans.sock comes from systemd as file 3
  fans-full normal   every fan this took back to normal (the service's ExecStopPost, after any end of serve)

There are no commands. AN OPEN CONNECTION MEANS FULL SPEED, a closed one means normal. A client sends one byte every 10 s
and what the bytes say is ignored, so a caller can pass no number, no path and no word. This reads nothing from its
arguments but those two words, and nothing from the environment but systemd's own NOTIFY_SOCKET (where "ready" and "still
alive" go: Type=notify, WatchdogSec). The worst another program of the account can do with the socket is noise.

What it can write, and nothing else (put() and the three card calls below refuse the rest, so no lower speed exists here):
  - the graphics card (every NVIDIA card NVML lists): a fan's maximum, and "back to the card's own control";
  - the board: 255 to pwmN, 2 (automatic) to pwmN_enable, and the driver's lease time to fan_control_watchdog.

The fans can only be left lower than normal by a write that goes half way, so the board is touched only when all of this
holds, and each of them is a safety rule:
  - the hwmon folder has fan_control_watchdog: the driver's own timer, which puts every channel back by itself when
    nobody renews it. It is armed BEFORE the first write, so a crash, a kill -9 or a hang of this program is covered;
  - the driver is nct6687 and its fan_config reads something other than "default". "default" is the map for a board it
    doesn't know: there a write is refused after the manual bit is set, which holds the fan near half speed;
  - the channel reads automatic (2). One that is in manual mode already is someone else's;
  - no write was refused since the computer started. After one, the channel gets 2 again, the others are given back and
    the board is left alone until the next start (board-refused in the run folder).
The first two are looked at again before every write, at each look and at the end too: the driver can be loaded again
while the fans are up.
The card's fans are taken only while their policy is automatic, and a fan somebody set by hand is left alone. The
maximum is the card's own answer, and is not set when it is 0 or below the speed the fan runs at. A fan whose set call
fails gets the card's own control back at once and is left alone until the next connection. When that fails too it is
tried again every 20 s, also after the last client has gone: the card has no timer of its own that would do it.

Before the first write, what is about to be taken is saved in /run/caelestia4-fans/taken.json. "normal" reads it, so it
can put back what a killed "serve" left, and the next "serve" holds what even that could not put back. The lease is
set to 0 only when every channel reads automatic again; until then it stays armed and the kernel keeps trying.

serve: at most 4 clients; one that was silent for 30 s is dropped (the monotonic clock, which stands still in suspend,
so a sleeping computer drops nobody). At connect and at each change every client gets one JSON line:
  {"v":1,"state":"full"|"partial"|"failed","gpu":[full,all],"board":[full,all],"why":""|"driver"|"no-lease"|"none"|"refused"}
Every 20 s it looks again: the lease is renewed, a card that something reset is set again, and a card's fan that could
not be taken at the connection, since the card didn't answer, is taken now. When the last client has
gone the fans go back to normal, and 5 s later this ends (later when a card's fan can't be given back yet); systemd
starts it again at the next connection.
Exit: 0, or 1 when something could not be put back (normal), 2 wrong usage.
"""
import ctypes
import json
import os
import re
import select
import signal
import socket
import sys
import time

SYS = "/sys"
RUN = "/run/caelestia4-fans"
NVML_LIB = "libnvidia-ml.so.1"
MODULE = "nct6687"
LEASE_FILE = "fan_control_watchdog"

LEASE = 60        # s: how long the driver waits for a renewal before it puts the channels back
CHECK = 20        # s: between two looks while the fans are up
SILENT = 30       # s: a client that sent nothing for this long is gone
LINGER = 5        # s: from the last client's end to this program's
TICK = 1.0        # s: the longest wait in the loop (the watchdog gets its sign each time)
MAX_CLIENTS = 4
ACCEPTS = 16      # connections taken in one turn of the loop: the rest wait for the next
TRIES = 3         # back to automatic: write, read back

AUTO, MANUAL = 0, 1  # NVML's fan policies: the card's own curve, a speed set by hand


def say(text):
    print(f"fans-full: {text}", file=sys.stderr, flush=True)


# ---- files

def get(path):
    """What a file reads, stripped; None when it can't be read."""
    try:
        with open(path, encoding="ascii", errors="replace") as f:
            return f.read(64).strip()
    except OSError:
        return None


def put(path, value):
    """The only write to /sys in this file. Whatever calls it, only these values reach a fan."""
    name = os.path.basename(path)
    if not (re.fullmatch(r"pwm[0-9]+", name) and value == "255"
            or re.fullmatch(r"pwm[0-9]+_enable", name) and value == "2"
            or name == LEASE_FILE and value in ("0", str(LEASE))):
        raise ValueError(f"not a value this may write: {name}={value}")
    # (Never makes a file: a channel that is gone is an error, not a new file)
    fd = os.open(path, os.O_WRONLY | os.O_TRUNC | os.O_CLOEXEC)
    try:
        os.write(fd, value.encode() + b"\n")
    finally:
        os.close(fd)


def save(path, data):
    """Whole or not at all: written beside it, then renamed."""
    new = f"{path}.new"
    with open(new, "w", encoding="ascii") as f:
        json.dump(data, f)
        f.flush()
        os.fsync(f.fileno())
    os.replace(new, path)


def load_taken():
    """{"gpu": {(card, fan)}, "board": {channel}} from taken.json; both empty when there is none, or it isn't ours."""
    gpu, board = set(), set()
    try:
        with open(os.path.join(RUN, "taken.json"), encoding="ascii") as f:
            data = json.load(f)
        if data.get("v") == 1:
            for entry in data.get("gpu", []):
                card, fan = entry
                if isinstance(card, str) and type(fan) is int and 0 <= fan < 64:
                    gpu.add((card, fan))
            for n in data.get("board", []):
                if type(n) is int and 0 < n < 64:
                    board.add(n)
    except (OSError, ValueError, TypeError, AttributeError):
        pass
    return {"gpu": gpu, "board": board}


def save_taken(gpu, board):
    save(os.path.join(RUN, "taken.json"),
         {"v": 1, "gpu": sorted([card, fan] for card, fan in gpu), "board": sorted(board)})


# ---- the graphics card

class NvmlError(Exception):
    pass


class Nvml:
    """NVIDIA's library, the few calls this needs. A card is named by its UUID, which stays the same in "normal"."""

    def __init__(self):
        try:
            self.lib = ctypes.CDLL(NVML_LIB)
        except OSError as e:
            raise NvmlError(str(e)) from e
        self.call("nvmlInit_v2")
        self.handles = {}
        count = ctypes.c_uint()
        self.call("nvmlDeviceGetCount_v2", ctypes.byref(count))
        for i in range(count.value):
            handle = ctypes.c_void_p()
            name = ctypes.create_string_buffer(96)
            try:
                self.call("nvmlDeviceGetHandleByIndex_v2", ctypes.c_uint(i), ctypes.byref(handle))
                self.call("nvmlDeviceGetUUID", handle, name, ctypes.c_uint(len(name)))
            except NvmlError:
                continue  # (a card that fell off the bus is still counted by the library)
            self.handles[name.value.decode("ascii", "replace")] = handle

    def call(self, name, *args):
        try:
            code = getattr(self.lib, name)(*args)
        except AttributeError as e:  # (a driver too old to have the call)
            raise NvmlError(f"{name}: not in this driver") from e
        if code != 0:
            raise NvmlError(f"{name}: error {code}")

    def number(self, name, card, *before):
        value = ctypes.c_uint()
        self.call(name, self.handle(card), *before, ctypes.byref(value))
        return value.value

    def handle(self, card):
        if card not in self.handles:
            raise NvmlError("no such card")
        return self.handles[card]

    def cards(self):
        return sorted(self.handles)

    def fans(self, card):
        return self.number("nvmlDeviceGetNumFans", card)

    def policy(self, card, fan):
        return self.number("nvmlDeviceGetFanControlPolicy_v2", card, ctypes.c_uint(fan))

    def target(self, card, fan):
        return self.number("nvmlDeviceGetTargetFanSpeed", card, ctypes.c_uint(fan))

    def maximum(self, card):
        low, high = ctypes.c_uint(), ctypes.c_uint()
        self.call("nvmlDeviceGetMinMaxFanSpeed", self.handle(card), ctypes.byref(low), ctypes.byref(high))
        return high.value

    # The three calls that change something. None takes a speed from its caller
    def set_full(self, card, fan):
        # No speed below normal, for the card too: the number is the driver's own answer, so one that names no maximum,
        # or one below what the fan's own curve asks for right now, is not written at all
        high = self.maximum(card)
        if high == 0 or high < self.target(card, fan):
            raise NvmlError(f"the card says its fans' maximum is {high}, below what they run at: not set")
        self.call("nvmlDeviceSetFanSpeed_v2", self.handle(card), ctypes.c_uint(fan), ctypes.c_uint(high))

    def set_default(self, card, fan):
        self.call("nvmlDeviceSetDefaultFanSpeed_v2", self.handle(card), ctypes.c_uint(fan))

    def set_auto(self, card, fan):
        self.call("nvmlDeviceSetFanControlPolicy", self.handle(card), ctypes.c_uint(fan), ctypes.c_uint(AUTO))

    def close(self):
        try:
            self.call("nvmlShutdown")
        except NvmlError:
            pass


class Card:
    """The graphics cards' fans. held: the ones this set, by (card, fan). left: the held ones whose set call failed and
    that couldn't be given back yet. failed: every fan whose set call failed. Those are not set again before the next
    connection. told: what was said already."""

    def __init__(self, held=()):
        self.nvml = None
        self.held = set(held)
        self.left = set()
        self.failed = set()
        self.told = set()
        self.all = 0
        self.full = 0
        self.refused = False

    def say(self, text):
        """Once for each connection: what goes wrong is tried again every 20 s, maybe for hours"""
        if text not in self.told:
            self.told.add(text)
            say(text)

    def open(self):
        if self.nvml is None:
            try:
                self.nvml = Nvml()
            except NvmlError as e:
                self.say(f"the graphics card can't be asked: {e}")
        return self.nvml

    def close(self):
        if self.nvml is not None:
            self.nvml.close()
            self.nvml = None

    def look(self):
        """find() at a new connection: what went wrong in the one before doesn't count any more"""
        self.all = 0
        self.refused = False
        for old in (self.left, self.failed, self.told):
            old.clear()
        return self.find()

    def find(self):
        """The fans to take now: every one whose policy is automatic. Changes nothing."""
        found = set()
        if not self.held:
            self.close()  # (asked anew: a card that didn't answer when the library was opened isn't in its list)
        nvml = self.open()
        if nvml is None:
            return found
        count = 0
        for card in nvml.cards():
            try:
                for fan in range(nvml.fans(card)):
                    count += 1
                    # (One set by hand is someone else's, unless it is ours from before)
                    if (card, fan) not in self.held | self.failed and nvml.policy(card, fan) == AUTO:
                        found.add((card, fan))
            except NvmlError as e:
                self.say(f"a card's fans can't be read: {e}")
        self.all = max(self.all, count)  # (a look at which a card doesn't answer doesn't make its fans fewer)
        return found

    def take(self, found):
        self.held |= found
        self.check()

    def check(self):
        """Every held fan at its maximum; one that something reset is set again."""
        self.full = 0
        nvml = self.open() if self.held else None
        if nvml is None:
            return
        # First those that stand at a speed that is neither full nor their own curve's
        for card, fan in sorted(self.held & self.left):
            self.give_back(nvml, card, fan)
        for card, fan in sorted(self.held - self.left):
            try:
                if nvml.policy(card, fan) != MANUAL or nvml.target(card, fan) != nvml.maximum(card):
                    nvml.set_full(card, fan)
                self.full += 1
            except NvmlError as e:
                self.refused = True
                self.failed.add((card, fan))
                say(f"a card's fan couldn't be set, so it goes back to the card's own control: {e}")
                # The set call switches the fan to manual. Had it done that before it failed, the fan would stand at the
                # speed it had then, however hot the card gets, and the same call again every 20 s would keep it there.
                # So it gets its own curve back now, and is not set again before the next connection
                if not self.give_back(nvml, card, fan):
                    self.left.add((card, fan))  # (still held: every look tries again, and the end)

    def give_back(self, nvml, card, fan):
        """back(), and it is not this program's any more. False when it didn't work"""
        try:
            if self.back(nvml, card, fan):
                self.held.discard((card, fan))
                self.left.discard((card, fan))
                return True
            self.say("a card's fan couldn't be given back: it stays in manual mode")
        except NvmlError as e:
            self.say(f"a card's fan couldn't be given back: {e}")
        return False

    @staticmethod
    def back(nvml, card, fan):
        """One fan back to the card's own control. True when its policy reads automatic again."""
        nvml.set_default(card, fan)
        # (Some drivers put the speed back and leave the policy manual: then the curve stays off)
        if nvml.policy(card, fan) != AUTO:
            nvml.set_auto(card, fan)
        return nvml.policy(card, fan) == AUTO

    def release(self):
        """Back to the card's own control. What can't be given back stays in held, for the next try."""
        self.full = 0
        nvml = self.open() if self.held else None
        if nvml is None:
            return not self.held
        for card, fan in sorted(self.held):
            self.give_back(nvml, card, fan)
        return not self.held


# ---- the board

def board_folder():
    """(folder, why): the hwmon folder with the driver's lease, and why it must not be written to ("" = it may)."""
    top = os.path.join(SYS, "class/hwmon")
    try:
        names = sorted(os.listdir(top))
    except OSError:
        names = []
    for name in names:
        folder = os.path.join(top, name)
        if not os.path.isfile(os.path.join(folder, LEASE_FILE)):
            continue
        # THE SAFETY RULE: only the driver whose map is checked here, and never with the map for an unlisted board
        module = os.path.basename(os.path.realpath(os.path.join(folder, "device/driver/module")))
        config = get(os.path.join(SYS, "module", MODULE, "parameters/fan_config"))
        if module != MODULE or not config or config == "default":
            return folder, "driver"
        return folder, ""
    return None, "no-lease"


def channels(folder):
    """The numbers N of the folder's pwmN files that have a pwmN_enable."""
    found = []
    try:
        names = os.listdir(folder)
    except OSError:
        return found
    for name in names:
        m = re.fullmatch(r"pwm([0-9]+)", name)
        if m and os.path.isfile(os.path.join(folder, f"{name}_enable")):
            found.append(int(m.group(1)))
    return sorted(found)


class Board:
    """The board's fans. held: the channels this set to 255. reached: the highest speed each of them read since."""

    def __init__(self, held=()):
        self.folder = None
        self.held = set(held)
        self.reached = {}
        self.all = 0
        self.why = ""

    def file(self, n, enable=False):
        return os.path.join(self.folder, f"pwm{n}_enable" if enable else f"pwm{n}")

    def speed(self, n):
        """What the channel's speed reads, 0 to 255; -1 when that can't be read. After a write of 255 it is the speed
        the chip has reached, not the one it was asked for: one that takes its time reads less for a while, and one that
        rounds may never read 255"""
        try:
            return int(get(self.file(n)) or "")
        except ValueError:
            return -1

    def lease(self):
        return os.path.join(self.folder, LEASE_FILE)

    def moved(self):
        """True when the folder this wrote to is not the board's any more, or its driver must not be written to now.
        THE SAFETY RULE again: what was true at the connection is not taken for true 20 s later. The fan driver can be
        loaded again meanwhile, with another map or under another folder number (and the old number can then be
        another driver's). Then nothing is written, also not to go back, and no channel is held: a driver that
        starts anew has the board's fans as it found them, and the lease that nobody renews ends by itself."""
        folder, why = board_folder()
        if folder == self.folder and not why:
            return False
        if self.held:
            say("the board's fan driver changed while its fans were up: nothing more is written to it")
        self.held.clear()
        self.folder, self.why = folder, why
        return True

    def look(self):
        """The channels to take now: every one that reads automatic. Changes nothing."""
        if self.held and self.folder is not None:
            self.moved()
        self.folder, self.why = board_folder()
        if self.folder is None:
            self.all = 0
            return set()
        found = {n for n in channels(self.folder) if get(self.file(n, True)) == "2"} - self.held
        self.all = len(found) + len(self.held)
        if not self.why and os.path.exists(os.path.join(RUN, "board-refused")):
            self.why = "refused"
        return set() if self.why else found

    def take(self, found):
        if not found:
            return
        try:
            put(self.lease(), str(LEASE))  # first: from here on the kernel puts back whatever follows
        except OSError as e:
            say(f"the driver's lease can't be set, so the board's fans stay as they are: {e}")
            self.why = "no-lease"
            return
        for n in sorted(found):
            self.held.add(n)
            try:
                put(self.file(n), "255")
            except OSError as e:
                self.refuse(n, e)
                return
            self.reached[n] = self.speed(n)

    def refuse(self, n, error):
        """A write was refused: 2 back on that channel, the others given back, and no more tries until the next start."""
        say(f"the board refused a write to fan {n} ({error}): its fans are left alone from now on")
        try:
            with open(os.path.join(RUN, "board-refused"), "w", encoding="ascii"):
                pass
        except OSError:
            pass
        self.release()
        self.why = "refused"

    def check(self):
        """The lease renewed. A channel someone else set back to automatic is theirs again."""
        if not self.held or self.why == "refused" or self.moved():
            return
        if get(self.lease()) == "0":
            # The lease ran out (the computer slept, or this was held up): the kernel gave every channel back, nobody
            # else did. The ones that read automatic are taken again
            again = {n for n in self.held if get(self.file(n, True)) == "2"}
            if again:
                self.take(again)
                return
            # None reads automatic, so the kernel gave nothing back: somebody ended the lease. The channels are still
            # at 255 by this program's hand, so they stay held (the end gives them back) and the lease is armed again
            try:
                put(self.lease(), str(LEASE))
            except OSError as e:
                self.refuse(min(self.held), e)
            return
        for n in sorted(self.held):
            try:
                if get(self.file(n, True)) == "2":
                    self.held.discard(n)
                    continue
                # Lower than it was: somebody set it. Anything else is the chip on its way up, or as far as it goes, and
                # another write would only keep it busy (each is a whole exchange with it, under the driver's lock)
                speed = self.speed(n)
                if speed < self.reached.get(n, 0):
                    put(self.file(n), "255")
                    speed = self.speed(n)
                self.reached[n] = speed
            except OSError as e:
                self.refuse(n, e)
                return
        try:
            put(self.lease(), str(LEASE) if self.held else "0")
        except OSError as e:
            self.refuse(min(self.held, default=0), e)

    def full(self):
        """How many channels are at full speed or on their way there: the write was taken (after one that was refused
        nothing is held) and nobody put the channel back"""
        if self.folder is None:
            return 0
        return sum(1 for n in self.held if self.speed(n) >= 0 and get(self.file(n, True)) not in (None, "2"))

    def release(self):
        """2 to every held channel, read back, three tries. The lease goes to 0 only when all of them are back."""
        if not self.held:
            return True
        if self.folder is None:
            self.folder, why = board_folder()
            if self.folder is None or why:
                # (Never written with the unlisted-board map, also not to go back: nothing of ours can be there)
                return False
        elif self.moved():
            return True
        for n in sorted(self.held):
            for _ in range(TRIES):
                try:
                    put(self.file(n, True), "2")
                except OSError as e:
                    say(f"fan {n} of the board couldn't be given back: {e}")
                if get(self.file(n, True)) == "2":
                    self.held.discard(n)
                    break
        if self.held:
            say(f"{len(self.held)} of the board's fans didn't go back: the driver's lease stays on and does it")
            return False
        try:
            put(self.lease(), "0")
        except OSError as e:
            say(f"the driver's lease couldn't be ended (it ends by itself): {e}")
        return True


# ---- both

class Fans:
    def __init__(self, card=None, board=None):
        self.card = card or Card()
        self.board = board or Board()

    def full(self):
        gpu, board = self.card.look(), self.board.look()
        # Before the first write: what "normal" has to put back if this is killed from here on
        try:
            save_taken(self.card.held | gpu, self.board.held | board)
        except OSError as e:
            say(f"{RUN} can't be written, so no fan is touched: {e}")
            return
        self.card.take(gpu)
        self.board.take(board)

    def take_more(self, gpu):
        """The card's fans that a look finds while the others are up: the card may not have answered at the connection.
        Written down before they are set, as in full()"""
        if gpu:
            try:
                save_taken(self.card.held | gpu, self.board.held)
            except OSError as e:
                self.card.say(f"{RUN} can't be written, so no more of the card's fans are taken: {e}")
                return
            self.card.held |= gpu

    def check(self):
        self.take_more(self.card.find())
        before = (set(self.card.held), set(self.board.held))
        self.card.check()
        self.board.check()
        if (self.card.held, self.board.held) != before:
            # (Only ever fewer here: what was let go is not this program's to give back any more, also after a kill)
            try:
                save_taken(self.card.held, self.board.held)
            except OSError:
                pass

    def normal(self):
        """Everything back. True when nothing is left; what is left stays in taken.json."""
        done = self.card.release()
        done = self.board.release() and done
        self.card.close()
        try:
            save_taken(self.card.held, self.board.held)
        except OSError:
            pass  # (the folder is gone with the service: then nothing reads it either)
        return done

    def status(self):
        gpu = [self.card.full, self.card.all]
        board = [self.board.full(), self.board.all]
        why = self.board.why
        if not why and self.card.refused:
            why = "refused"
        if not why and gpu[1] + board[1] == 0:
            why = "none"
        if gpu[0] + board[0] == 0:
            state = "failed"
        elif why or gpu[0] < gpu[1] or board[0] < board[1]:
            state = "partial"
        else:
            state = "full"
        return {"v": 1, "state": state, "gpu": gpu, "board": board, "why": why}


def left_behind():
    """The fans a "serve" that is gone left behind, from taken.json, held as if this had set them."""
    taken = load_taken()
    return Fans(Card(taken["gpu"]), Board(taken["board"]))


def normal(fans=None):
    """What a "serve" that is gone left behind goes back to normal. 0 when nothing is left."""
    fans = fans or left_behind()
    if not fans.card.held and not fans.board.held:
        return 0
    return 0 if fans.normal() else 1


# ---- serve

def notifier():
    """systemd's "ready" and "still alive". Without NOTIFY_SOCKET (not under systemd) it does nothing."""
    address = os.environ.get("NOTIFY_SOCKET", "")
    if not address or address[0] not in "/@":
        return lambda text: None
    if address[0] == "@":
        address = "\0" + address[1:]
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM | socket.SOCK_CLOEXEC)
    sock.setblocking(False)  # (a systemd that doesn't listen must not hold the fans' loop up: the sign is lost instead)

    def notify(text):
        try:
            sock.sendto(text.encode(), address)
        except OSError:
            pass
    return notify


def serve(listener, fans, notify=lambda text: None):
    """Full speed while a client is connected. Returns when the last one has been gone for LINGER seconds, or on TERM."""
    stop = []
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, lambda *_: stop.append(1))
    listener.setblocking(False)
    clients = {}  # socket: when it was last heard, by the clock that stands still in suspend
    up = False
    looked = idle = time.monotonic()
    said = line = None

    def drop(sock):
        del clients[sock]
        sock.close()

    def tell(sock, line):
        try:
            sock.send(line)
        except OSError:  # (gone, or it never reads)
            drop(sock)

    notify("READY=1")
    try:
        while not stop:
            notify("WATCHDOG=1")
            ready = select.select([listener, *clients], [], [], TICK)[0]
            now = time.monotonic()
            new = []
            for sock in ready:
                if sock is listener:
                    # (Not "until none waits": a program that connects without a pause would keep the loop in here,
                    # and the signs of life, the silent clients and the lease would come late)
                    for _ in range(ACCEPTS):
                        try:
                            client = listener.accept()[0]
                        except OSError:
                            break
                        if len(clients) >= MAX_CLIENTS:
                            client.close()
                            continue
                        client.setblocking(False)
                        clients[client] = now
                        new.append(client)
                elif sock in clients:
                    try:
                        data = sock.recv(4096)  # what it says doesn't matter
                    except BlockingIOError:
                        continue
                    except OSError:
                        data = b""
                    if data:
                        clients[sock] = now
                    else:
                        drop(sock)
            for sock, heard in list(clients.items()):
                if now - heard > SILENT:
                    drop(sock)
            if clients:
                # (The fans are read at a look only, not at every turn: each read asks the board's chip)
                if not up:
                    up = True
                    fans.full()
                    looked, line = now, None
                elif now - looked >= CHECK:
                    fans.check()
                    looked, line = now, None
                if line is None:
                    line = json.dumps(fans.status(), separators=(",", ":")).encode() + b"\n"
                for sock in list(clients) if line != said else [s for s in new if s in clients]:
                    tell(sock, line)
                said = line
            else:
                if up:
                    up = False
                    fans.normal()
                    looked = idle = now
                    said = None
                # A card's fan that couldn't be given back stands at full speed, or at an old one when its set call
                # failed half way, and nothing but this would try again. (The board's have the driver's lease)
                elif fans.card.held and now - looked >= CHECK:
                    looked = now
                    fans.normal()
                # (A connection that comes now is not taken any more: systemd sees it waiting and starts this again)
                if now - idle >= LINGER and not fans.card.held:
                    break
    finally:
        if up:
            fans.normal()
        notify("STOPPING=1")
    return 0


def main(argv):
    if len(argv) != 2 or argv[1] not in ("serve", "normal"):
        print("Usage: fans-full serve|normal (systemd starts it: see tools/fans-full-setup.sh)", file=sys.stderr)
        return 2
    if os.geteuid() != 0:
        say("only for root, started by systemd (caelestia4-fans.service)")
        return 1
    os.umask(0o077)
    if argv[1] == "normal":
        return normal()
    # The socket is systemd's, with the owner and mode its unit gives it: this never makes one of its own
    try:
        listener = socket.socket(fileno=3)
        if (listener.family != socket.AF_UNIX or listener.type != socket.SOCK_STREAM
                or not listener.getsockopt(socket.SOL_SOCKET, socket.SO_ACCEPTCONN)):
            raise OSError("file 3 is not a listening local socket")
    except OSError as e:
        say(f"no socket from systemd ({e}): start caelestia4-fans.socket instead")
        return 1
    # What an earlier one left that its ExecStopPost couldn't put back is tried once more. What still doesn't go back
    # stays held by this one and written down: forgotten, a card's fan would count as set by somebody else and stay at
    # its maximum, and this one's end would set the lease to 0 while a channel of the board is still in manual mode
    fans = left_behind()
    normal(fans)
    return serve(listener, fans, notifier())


if __name__ == "__main__":
    sys.exit(main(sys.argv))
