#!/usr/bin/env python3
"""caelestia4: checks that docs/install.md > "One heavy app at a time" tells the user what works and what the code does.

  python3 -I tools/tests/gpu-turn-docs/run.py [--root REPO]

That section is the only place where the user learns what to type into Steam, Lutris and Heroic. A wrong entry there
doesn't make a game wait: it keeps the game from starting at all, and no test of the command itself sees that. So:
1. Every row of the launchers' table is entered the way its launcher takes it, and a stand-in for a game is started
   through the result, with the real ~/.local/bin/gpu-turn in a made-up home: with the switch off, with it on and the
   card free, and with the shell's script missing. The game has to start each time, with its own arguments unchanged.
   How each launcher makes a command of what was typed (read in their code, 2026-12):
   - Steam: the launch options are a line for the shell, with the game's command in place of %command%.
   - Lutris: "Command prefix" is one text, split as a shell splits words, in front of the game's command. The field is
     only shown with Advanced on, so the row has to say that.
   - Heroic: "Wrapper command" is a table with two fields. "Wrapper" is taken as one word, whatever is in it, and only
     "Arguments" is split. Its game is then started through Legendary's --wrapper, which gets the words joined to one
     text and splits them again. A whole command in "Wrapper" is a program with spaces in its name, which isn't there.
2. The limits the code has are said there: from how much card memory a job counts as an AI job (the watcher's
   AI_BYTES), that only a user service ollama.service is paused (the watcher only ever asks `systemctl --user`), that
   a waiting game's notice has no popup with Do not disturb on or a sidebar open (Notifs.qml, and the notice isn't
   sent as urgent), and that a download of a model stands still with a paused Ollama.
3. docs/uwsm.md, which lists the session's units, names the watcher's unit and says what the unit file says: that it has
   no [Install] part, so that only the shell starts it.
Starts nothing but /usr/bin/python3, sh and the repo's own launcher (with --root, another copy of the repo: the
break-checks use that).
"""
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

REPO = Path(__file__).resolve().parents[3]
if len(sys.argv) == 3 and sys.argv[1] == "--root":
    REPO = Path(sys.argv[2]).resolve()
elif len(sys.argv) != 1:
    print("usage: run.py [--root REPO]")
    sys.exit(2)
II = REPO / "dots/.config/quickshell/ii"
SCRIPTS = II / "scripts/caelestia4"
LAUNCHER = REPO / "dots-extra/gpu-turn/gpu-turn"
YOU = "/home/YOU"  # how the docs write the reader's home folder
# What the game is started with: a word with a space, one with a quote and one that a shell would expand
GAME_ARGS = ["--save", "My Games/slot 1", "it's", "$HOME", "*"]

failures = []


def check(cond, what, more=""):
    if cond:
        print(f"ok: {what}")
    else:
        failures.append(what)
        print(f"FAIL: {what}" + (f" ({more})" if more != "" else ""))


def read(path):
    try:
        return Path(path).read_text(encoding="utf-8")
    except OSError:
        return ""


def section(text, title):
    """The text under `## title`, up to the next heading of that level"""
    found = re.search(rf"^## {re.escape(title)}\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    return found.group(1) if found else ""


def table(text, first):
    """The rows of the table whose header starts with `first`, each a list of cells (\\| is a bar inside a cell)"""
    rows, inside = [], False
    for line in text.splitlines():
        if not line.startswith("|"):
            inside = False
            continue
        cells = [c.strip().replace("\\|", "|") for c in re.split(r"(?<!\\)\|", line.strip().strip("|"))]
        if cells[0] == first:
            inside = True
        elif inside and not set(line) <= set("|-: "):
            rows.append(cells)
    return rows


def spans(cell):
    return re.findall(r"`([^`]+)`", cell)


# ---- how each launcher makes the game's command of what the docs say to enter. None: the row can't be entered

def steam(cell, game):
    entered = spans(cell)
    if len(entered) != 1 or "%command%" not in entered[0]:
        return None
    return ["sh", "-c", entered[0].replace("%command%", shlex.join(game))]


def lutris(cell, game):
    entered = spans(cell)
    return [*shlex.split(entered[0]), *game] if len(entered) == 1 else None


def heroic(cell, game):
    # One field given: all of it is the "Wrapper", and "Arguments" is empty
    entered = spans(cell)
    if len(entered) not in (1, 2):
        return None
    wrappers = [entered[0].strip(), *shlex.split(entered[1].strip() if len(entered) == 2 else "")]
    return [*shlex.split(shlex.join(wrappers)), *game]


LAUNCHERS = {"Steam": steam, "Lutris": lutris, "Heroic": heroic}


class Home:
    """A made-up home with the launcher where the docs say it is, and a game that writes down how it was started"""

    def __init__(self, name, script=True, switch=None, state=False):
        self.name = name
        self.dir = Path(tempfile.mkdtemp(prefix="gpu-turn-docs."))
        self.home, self.run = self.dir / "home", self.dir / "run"
        (self.home / ".local/bin").mkdir(parents=True)
        self.run.mkdir(mode=0o700)
        shutil.copy(LAUNCHER, self.home / ".local/bin/gpu-turn")
        (self.home / ".local/bin/gpu-turn").chmod(0o755)
        if script:
            scripts = self.home / ".config/quickshell/ii/scripts/caelestia4"
            scripts.mkdir(parents=True)
            for f in ("gpu-turn.py", "tr.py"):
                shutil.copy(SCRIPTS / f, scripts)
        if switch is not None:
            folder = self.home / ".config/illogical-impulse"
            folder.mkdir(parents=True)
            (folder / "config.json").write_text(json.dumps({"caelestia": {"games": {"oneHeavyApp": switch}}}))
        if state:
            # The watcher's last look, a moment ago: nothing heavy runs
            folder = self.run / "caelestia4/gpu-turn"
            folder.mkdir(parents=True, mode=0o700)
            (folder / "state.json").write_text(json.dumps({
                "v": 1, "at": time.time(), "holder": None, "heavy": [], "waiting": [], "ollama": "open",
                "fans": {"state": "off", "gpu": [0, 0], "board": [0, 0], "why": ""}}))
        self.game = self.dir / "game"
        self.game.write_text('#!/usr/bin/python3 -I\nimport json, os, sys\n'
                             'json.dump(sys.argv[1:], open(os.environ["GAME_SAYS"], "w"))\n')
        self.game.chmod(0o755)
        self.says = self.dir / "says.json"

    def start(self, command):
        """What the game was started with, or a text that says why it wasn't"""
        self.says.unlink(missing_ok=True)
        command = [word.replace(YOU, str(self.home)) for word in command]
        env = {"HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.run), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8",
               "GAME_SAYS": str(self.says)}
        try:
            done = subprocess.run(command, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, text=True, timeout=60)
        except (OSError, subprocess.TimeoutExpired) as e:
            return f"not started: {e}"
        try:
            return json.loads(self.says.read_text())
        except (OSError, ValueError):
            return f"exit {done.returncode}, the game didn't run: {done.stdout.strip()[-300:]}"

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)


install = read(REPO / "docs/install.md")
part = section(install, "One heavy app at a time")
check(part != "", 'docs/install.md has the section "One heavy app at a time"')

# ---- 1. the launchers' table
rows = table(part, "Launcher")
names = [row[0].split(",")[0] for row in rows]
check(all(len(row) == 3 for row in rows) and set(LAUNCHERS) <= set(names),
      "the table has a row for Steam, Lutris and Heroic, each with where and what to enter", names)
homes = [Home("the switch off", switch=False), Home("the switch on and the card free", switch=True, state=True),
         Home("the switch never set"), Home("the shell's script missing", script=False)]
try:
    for row in rows:
        if len(row) != 3 or row[0].split(",")[0] not in LAUNCHERS:
            check(False, f"the row '{row[0]}' is one this test knows how to enter")
            continue
        launcher = row[0].split(",")[0]
        for home in homes:
            command = LAUNCHERS[launcher]([*row][2], [str(home.game), *GAME_ARGS])
            got = home.start(command) if command else "the row can't be entered as it is written"
            check(got == GAME_ARGS, f"{row[0]}: what the docs say to enter starts the game ({home.name})", got)
        check(all(f"{YOU}/.local/bin/gpu-turn" in e for e in spans(row[2])[:1]) and spans(row[2]) != [],
              f"{row[0]}: the command is given with its full path (a launcher's PATH may not have ~/.local/bin)")
finally:
    for home in homes:
        home.close()
by_name = {row[0].split(",")[0]: row for row in rows if len(row) == 3}
heroic_row, lutris_row = by_name.get("Heroic", ["", "", ""]), by_name.get("Lutris", ["", "", ""])
check(len(spans(heroic_row[2])) == 2 and "Wrapper" in heroic_row[2] and "Arguments" in heroic_row[2]
      and " " not in spans(heroic_row[2])[0],
      "Heroic: the row gives its two fields, Wrapper (one word) and Arguments", heroic_row[2])
check("Advanced" in lutris_row[1], "Lutris: the row says that the field is only there with Advanced on", lutris_row[1])

# ---- 2. the limits
watch = read(SCRIPTS / "gpu-turn-watch.py")
turn = read(SCRIPTS / "gpu-turn.py")
notifs = read(II / "modules/caelestia/adapters/Notifs.qml")
plain = re.sub(r"\s+", " ", part)

found = re.search(r"^AI_BYTES = (\d+) \* GIB\b", watch, re.M)
check(found is not None, "the watcher has AI_BYTES, in whole GiB")
if found:
    check(re.search(rf"\b{found.group(1)} GiB\b", plain) is not None,
          f"the docs say that an AI job counts from {found.group(1)} GiB of the card's memory")

unit = re.search(r'^UNIT = "([^"]+)"', watch, re.M)
calls = re.findall(r'\["systemctl"[^\]]*', watch)
check(unit is not None and calls != [] and all(c.startswith('["systemctl", "--user"') for c in calls),
      "the watcher only ever asks systemctl --user, about one unit", calls)
if unit:
    check(f"`{unit.group(1)}`" in part and "user service" in plain and "system service" in plain,
          f"the docs say that only a user service {unit.group(1)} is paused, not a system service")

popup = re.search(r"function shouldShowPopup\(urgent: bool\): bool \{(.*?)\n    \}", notifs, re.S)
check(popup is not None and "props.dnd" in popup.group(1) and "anySidebarOpen()" in popup.group(1),
      "the shell shows no popup with Do not disturb on or a sidebar open")
check('"notify-send"' in turn and not re.search(r'"(-u|--urgency)', turn),
      "the waiting game's notice isn't sent as urgent, so that holds for it")
check("Do not disturb" in plain and "sidebar" in plain and "notification list" in plain,
      "the docs say that the waiting game's notice has no popup then, and where it is instead")

check("`ollama pull`" in part and "keeps a connection to Ollama open" in plain and "self.connected()" in watch,
      "the docs say that an Ollama somebody is connected to isn't paused, a download (ollama pull) for one")
address = re.search(r'^OLLAMA = \("([\d.]+)", (\d+)\)$', turn, re.M)
check(address is not None and f"`{address[1]}:{address[2]}`" in part, "the docs name the one address that Free the model asks", address)

# ---- 3. the list of the session's units
unit_file = read(REPO / "dots/.config/systemd/user/caelestia4-gpu-turn.service")
uwsm = re.sub(r"\s+", " ", read(REPO / "docs/uwsm.md"))
check(unit_file != "" and "[Install]" not in re.sub(r"^#.*$", "", unit_file, flags=re.M)
      and "ConditionEnvironment=CAELESTIA4_UWSM=1" in unit_file,
      "the watcher's unit has the session's condition and no [Install] part")
check(any("`caelestia4-gpu-turn`" in row[-1] and "switch" in row[-1] for row in table(read(REPO / "docs/uwsm.md"), ""))
      and "`caelestia4-gpu-turn` has the condition but no `[Install]` part" in uwsm,
      "docs/uwsm.md lists the unit, started only while the switch is on, and says that it has no [Install] part")

if failures:
    print(f"gpu-turn-docs tests: {len(failures)} FAILED")
    sys.exit(1)
print("gpu-turn-docs tests: OK")
