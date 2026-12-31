#!/usr/bin/env python3
"""caelestia4: looks for the known ways this desktop goes wrong, for Nexus > System check. Without --repair it only looks:
it writes nothing, starts and stops nothing. It never uses the network or sudo.

  system-check.py            one JSON object:
                             {"version": 1, "checked": ISO time, "results": [{"id", "state", "items", "values"}, ...]}
  system-check.py --text     the same as plain English lines, also for a text console while the shell is down
  system-check.py --repair ID KEY
                             repairs one thing a check found: ID is the check, KEY the item's. The check runs again first,
                             and only what it still finds is touched. Only these can be repaired here (REPAIRS):
                               user-units    clears the unit's failure, starts it again and watches whether it stays up:
                                             the shell's own units and the portals, no other program's
                               shell-copies  ends that process (TERM), never the unit's own shell
                               shell-units   runs the clone's tools/uwsm-setup.sh

state is "ok", "notice" (worth a look), "problem", "unknown" (it couldn't be told) or "skipped" (doesn't apply here).
items is [{"key", "detail"}, ...], what exactly was found; values holds numbers for the page's text. The page
(modules/caelestia/nexus/pages/SystemCheckPage.qml) has the sentences, by id: every id here needs one there
(tools/tests/system-check compares them).

Each check is one function. They run side by side, each command with argv, a time limit and a cap on its output; one that
fails or takes too long gives "unknown" and never stops the others. When in doubt a check says "skipped" or "notice": a
page that always shows something isn't read any more. Text from other programs goes through redact.py.

Test hooks: C4_CHECK_ROOT goes in front of the /etc, /sys, /proc, /usr paths read here (commands come from PATH),
C4_CRASH_TIMEOUT shortens the commands' limit of 10 seconds (crash-report.py, whose way to run commands this uses), and
C4_CHECK_STAYS is how many seconds a unit is watched after it was started again (3).
Exit codes: 0 printed, whatever was found, or repaired; 1 the repair failed or isn't allowed (one line on stderr says
why); 2 wrong usage; 3 there is nothing to repair any more.
"""
import concurrent.futures
import datetime
import glob
import importlib.util
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time

sys.dont_write_bytecode = True  # (the two scripts loaded below would leave a __pycache__ in the shell's folder)
HERE = os.path.dirname(os.path.realpath(__file__))
HOME = os.environ.get("HOME") or os.path.expanduser("~")
CONFIG = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
ROOT = os.environ.get("C4_CHECK_ROOT", "").rstrip("/")
GUARD = os.path.join(HOME, ".local/lib/caelestia4/shell-guard.sh")
SHELL_UNIT = "caelestia4-shell.service"
WORKERS = 6
MAX_ITEMS = 20
STAYS = float(os.environ.get("C4_CHECK_STAYS", 3))
GIB = 1024 ** 3
# What tools/install-main.sh asks for before it copies anything (the test compares the two lists)
PACKAGES = ("hyprland", "caelestia4-quickshell", "caelestia4-qtengine", "caelestia4-wormhole", "qt6-m3shapes-git",
            "illogical-impulse-kde", "illogical-impulse-widgets", "illogical-impulse-caelestia4")
# What tools/uwsm-setup.sh enables: always, and when the program is there (the test compares these too)
UNITS = ("caelestia4-sni-watcher.service", "caelestia4-shell.service", "caelestia4-cliphist@text.service",
         "caelestia4-cliphist@image.service", "caelestia4-geoclue-agent.service")
OPTIONAL_UNITS = {"wl-clip-persist": ("caelestia4-clip-persist.service",), "fcitx5": ("caelestia4-fcitx5.service",),
                  "easyeffects": ("caelestia4-easyeffects.service",),
                  "kdeconnectd": ("caelestia4-kdeconnectd.service", "caelestia4-kdeconnect-indicator.service")}
FONTS = ("google-sans-flex", "caveat", "pacifico")  # tools/fonts-install.sh
# One heavy app at a time (Nexus > Power & idle): the unit the shell starts while its switch is on, and what
# tools/fans-full-setup.sh leaves when the fans' root part is set up
WATCHER = "caelestia4-gpu-turn.service"
FANS_STAMP = "/usr/local/lib/caelestia4/fans-full.stamp"
HELPERS = {"aur": "aur-update-service.sh", "shutdown": "update-at-shutdown-service.sh", "sudo": "passwordless-sudo-setup.sh"}


def load(name, *path):
    # python3 -I leaves this folder off the import path, so a sibling is loaded by its path
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, *path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CRASH = load("c4crash", "crash-report.py")
run, run_json, clean, redact = CRASH.run, CRASH.run_json, CRASH.clean, CRASH.REDACT.redact


class Unknown(Exception):
    """A check that can't tell"""


def have(command):
    return shutil.which(command) is not None


def output(*argv, codes=(0,)):
    """A command's output; Unknown when it is missing, too slow or ends with another code"""
    res = run(*argv)
    if res is None or (codes is not None and res[0] not in codes):
        raise Unknown
    return res[1]


def item(key, detail=""):
    # (the @ of a template unit isn't an e-mail address: "caelestia4-cliphist@text.service")
    key = str(key)
    if CRASH.UNIT_NAME.match(key):
        key = redact(key.replace("@", "\0")).replace("\0", "@")
    else:
        key = redact(key)
    return {"key": clean(key, 200), "detail": clean(redact(str(detail)), 200)}


def found(items, state="notice", **values):
    return (state if items else "ok"), items, values


def clone():
    """The caelestia_4 clone this was installed from, "" when it isn't known"""
    try:
        with open(os.path.join(CONFIG, "caelestia4/repo"), encoding="utf-8") as f:
            path = f.read().strip()
    except OSError:
        return ""
    return path if path.startswith("/") and os.path.isfile(os.path.join(path, "tools/uwsm-setup.sh")) else ""


def same_file(a, b):
    try:
        with open(a, "rb") as f, open(b, "rb") as g:
            return f.read() == g.read()
    except OSError:
        return False


# ---- the checks: each returns (state, items, values)

def failed_units(*scope):
    rows = run_json("systemctl", *scope, "list-units", "--state=failed", "-o", "json", "--no-pager")
    if not isinstance(rows, list):
        raise Unknown
    names = [r.get("unit") for r in rows if isinstance(r, dict)]
    return [n for n in names if isinstance(n, str) and CRASH.UNIT_NAME.match(n)]


def user_units():
    units = failed_units("--user")
    return found([item(u) for u in units], "problem" if any(u.startswith("caelestia4-") for u in units) else "notice")


def system_units():
    return found([item(u) for u in failed_units()])


def rebuild():
    """The parts that use Qt's private API, as Nexus > Plugins reads them"""
    system = load("c4system", "../../modules/caelestia/utils/scripts/system.py")
    system.run = lambda cmd, **_: run(*cmd) or (124, "")
    qt = system.qt_installed()
    if not qt:
        raise Unknown
    items = []
    for info in (system.quickshell_info(qt), system.plugin_info(qt), system.native_info(qt)):
        if info.get("installed") is False:
            items.append(item(info["name"], "missing"))
        elif info["needsRebuild"]:
            items.append(item(info["name"], "rebuild"))
    return found(items, "problem")


def shell_units():
    """The units of the shell are there, on, and the clone's. Only these files are compared with the clone: the shell's
    own may well come from another branch"""
    units = list(UNITS)
    for program, names in OPTIONAL_UNITS.items():
        if have(program):
            units += names
    # (it ends with 1 when one of them is off)
    states = output("systemctl", "--user", "is-enabled", *units, codes=(0, 1, 4)).split()
    if len(states) != len(units):
        raise Unknown
    repo, items = clone(), []
    for unit, state in zip(units, states):
        name = re.sub(r"@.*\.", "@.", unit)
        installed = os.path.join(CONFIG, "systemd/user", name)
        if state == "not-found" or not os.path.exists(installed):
            items.append(item(unit, "missing"))
        elif state in ("disabled", "masked", "masked-runtime"):
            items.append(item(unit, "off"))
        elif repo and not same_file(installed, os.path.join(repo, "dots/.config/systemd/user", name)):
            items.append(item(unit, "old"))
    source = os.path.join(repo, "dots/.config/quickshell/ii/scripts/caelestia4/shell-guard.sh")
    if repo and os.path.isfile(source) and not same_file(GUARD, source):
        items.append(item("shell-guard.sh", "old" if os.path.exists(GUARD) else "missing"))
    return found(items)


def shell_pid():
    text = output("systemctl", "--user", "show", "-p", "MainPID", "--value", SHELL_UNIT).strip()
    if not text.isdigit():
        raise Unknown
    return int(text)


def shell_instances():
    """The process ids of the running shells (config ii), as Quickshell lists them"""
    text = output("qs", "list", "--all", "--json").strip()
    if not text.startswith("["):  # it says "No running instances."
        return []
    try:
        rows = json.loads(text)
        config = os.path.realpath(os.path.join(CONFIG, "quickshell/ii/shell.qml"))
        return [int(r["pid"]) for r in rows if os.path.realpath(r["config_path"]) == config]
    except (ValueError, KeyError, TypeError):
        raise Unknown from None


def shell_copies():
    if not have("qs"):
        return "skipped", [], {}
    main, pids = shell_pid(), shell_instances()
    # Without the unit's own there is nothing to be the second of: one that somebody started by hand is the shell then
    if main not in pids and len(pids) < 2:
        return "ok", [], {}
    return found([item(p) for p in pids if p != main], "problem")


def packages():
    if not have("pacman"):
        return "skipped", [], {}
    installed = {l.split()[0] for l in output("pacman", "-Q").splitlines() if l.strip()}
    return found([item(p) for p in PACKAGES if p not in installed], "problem")


def mounted():
    """Mount points that are really there: asking for the space of one that systemd mounts on demand would mount it"""
    points = {}
    try:
        with open(ROOT + "/proc/self/mountinfo", encoding="utf-8") as f:
            for line in f:
                left, _, right = line.partition(" - ")
                points[left.split()[4]] = right.split()[0]  # (a later mount covers an earlier one)
    except (OSError, IndexError):
        raise Unknown from None
    return {p for p, kind in points.items() if kind != "autofs"}


def disk():
    points, items, state, values = mounted(), [], "ok", {}
    # (the home folder counts by itself when it is a file system of its own)
    home = next((p for p in (HOME, os.path.dirname(HOME)) if p != "/" and p in points), None)
    wanted = [("/", 10 * GIB, 2 * GIB)] + ([(home, 10 * GIB, 2 * GIB)] if home else [])
    wanted += [(p, 100 * 1024 ** 2, 0) for p in ("/boot", "/efi", "/boot/efi") if p in points]
    for point, low, very_low in wanted:
        rows = output("df", "-B1", "--output=avail", "--", point).split()
        if len(rows) != 2 or not rows[1].isdigit():
            raise Unknown
        free = int(rows[1])
        if point == "/":
            values["free"] = round(free / GIB, 1)
        if free < low:
            items.append(item(point, round(free / GIB, 1)))
            state = "problem" if free < very_low or state == "problem" else "notice"
    return state, items, values


def disk_errors():
    """What btrfs has counted, by kind: the disks' names and ids aren't said"""
    files = glob.glob(ROOT + "/sys/fs/btrfs/*/devinfo/*/error_stats")
    if not files:
        return "skipped", [], {}
    counts = {}
    for path in files:
        try:
            with open(path, encoding="ascii") as f:
                for line in f:
                    kind, _, n = line.partition(" ")
                    counts[kind] = counts.get(kind, 0) + int(n)
        except (OSError, ValueError):
            raise Unknown from None
    return found([item(k, n) for k, n in counts.items() if n > 0], "problem")


def kernel():
    modules = ROOT + "/usr/lib/modules"
    if not os.path.isdir(modules):
        return "skipped", [], {}
    release = output("uname", "-r").strip()
    return found([] if os.path.isdir(os.path.join(modules, release)) else [item(release)])


def pacnew():
    if not have("pacdiff"):
        return "skipped", [], {}
    files = output("pacdiff", "-o", "--nocolor", codes=None).split("\n")
    # Not the mirror lists: they change all the time, and the old one goes on working
    files = [f for f in files if f.startswith("/") and not f.endswith("mirrorlist.pacnew")]
    return found([item(f) for f in files])


def helpers():
    repo = clone()
    if not repo:
        return "skipped", [], {}
    items = []
    for name, script in HELPERS.items():
        path = os.path.join(repo, "tools", script)
        if os.path.isfile(path) and output("bash", path, "status", codes=None).strip() == "outdated":
            items.append(item(name))
    return found(items)


SETTINGS = {"shell.json": "caelestia/shell.json", "config.json": "illogical-impulse/config.json"}


def settings_files():
    items = []
    for name, path in SETTINGS.items():
        try:
            with open(os.path.join(CONFIG, path), encoding="utf-8") as f:
                if not isinstance(json.load(f), dict):
                    items.append(item(name))
        except FileNotFoundError:
            pass  # (all defaults)
        except json.JSONDecodeError as e:
            items.append(item(name, e.lineno))
        except (OSError, ValueError):
            items.append(item(name))
    return found(items, "problem")


def heavy_app():
    """One heavy app at a time: with its switch on, the watcher runs; with the fans' switch on too, their root part is set
    up and of this version. The switches are read as the watcher reads them: a file that can't be read means off"""
    try:
        with open(os.path.join(CONFIG, SETTINGS["config.json"]), encoding="utf-8") as f:
            games = json.load(f)["caelestia"]["games"]
        one, fans = games.get("oneHeavyApp") is True, games.get("fansFull") is True
    except (OSError, ValueError, KeyError, TypeError, AttributeError, RecursionError):
        one = fans = False
    if not one:
        return "skipped", [], {}
    items, state = [], "notice"
    # (a unit that systemd doesn't know, as in an older install, is "inactive" too)
    lines = output("systemctl", "--user", "show", "-p", "ActiveState,SubState", WATCHER).splitlines()
    said = dict(line.split("=", 1) for line in lines if "=" in line)
    unit, sub = said.get("ActiveState"), said.get("SubState", "")
    # A watcher that ends by an error at every start never gets to "failed": its unit waits 5 s between two starts, which
    # is too slow for systemd's limit. It is "activating" for good then, in the substate that waits for the next try
    if unit in ("inactive", "failed", "deactivating") or sub.startswith("auto-restart"):
        # Only gpu-turn's own runs take turns then: nothing else is noticed, and the fans stay as they are
        items.append(item("watcher", "stopped"))
        state = "problem"
    elif unit not in ("active", "activating", "reloading", "refreshing"):
        raise Unknown
    if fans:
        repo = clone()
        script = os.path.join(repo, "tools/fans-full-setup.sh")
        if not os.path.isfile(ROOT + FANS_STAMP):
            items.append(item("fans", "missing"))
        # (only the clone knows its own version; without it the stamp is all there is to see)
        elif repo and os.path.isfile(script) and output("bash", script, "status", codes=None).strip() == "outdated":
            items.append(item("fans", "old"))
    return found(items, state)


def hyprland():
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") or not have("hyprctl"):
        return "skipped", [], {}
    # (Without an error it is a list with one empty text)
    errors = run_json("hyprctl", "-j", "configerrors")
    if not isinstance(errors, list) or not all(isinstance(e, str) for e in errors):
        raise Unknown
    return found([item(e) for e in errors if e.strip()], "problem")


def portals():
    """The keyring, and who answers "open a file" and the like for the apps"""
    items = []
    res = run("systemctl", "--user", "is-enabled", "gnome-keyring-daemon.socket")
    if res is None:
        raise Unknown
    if res[1].strip() == "masked":
        items.append(item("gnome-keyring-daemon.socket", "masked"))
    try:
        with open(os.path.join(CONFIG, "xdg-desktop-portal/hyprland-portals.conf"), encoding="utf-8") as f:
            lines = [l.split("=", 1) for l in f.read().splitlines() if "=" in l and not l.lstrip().startswith("#")]
    except OSError:
        lines = []
        items.append(item("hyprland-portals.conf", "missing"))
    there = {os.path.basename(p)[:-len(".portal")] for folder in (ROOT + "/usr/share", os.path.join(HOME, ".local/share"))
             for p in glob.glob(folder + "/xdg-desktop-portal/portals/*.portal")}
    for key, value in lines:
        names = [n.strip() for n in value.split(";") if n.strip()]
        # (The first one that is installed answers, so one of them is enough)
        if names and not there.intersection(names) and not {"none", "*"}.intersection(names):
            items.append(item(key.strip().rpartition(".")[2], "backend"))
    if (run("systemctl", "--user", "is-failed", "xdg-desktop-portal.service") or (1, ""))[1].strip() == "failed":
        items.append(item("xdg-desktop-portal.service", "failed"))
    return found(items)


def fonts():
    folder = ROOT + "/usr/local/share/fonts/caelestia4"
    return found([item(f) for f in FONTS if not glob.glob(f"{folder}/{f}/*")])


def last_good():
    """shell-guard.sh went back to an earlier version by itself, and that one is still what runs"""
    if not os.path.isfile(GUARD):
        return "skipped", [], {}
    fields = dict(f.split("=", 1) for f in output("bash", GUARD, "status").split() if "=" in f)
    if "back" not in fields:
        raise Unknown
    return found([item(fields.get("returned", ""))] if fields["back"] == "yes" else [])


def crashes():
    """The shell's crashes in the last 7 days: how many and when the last one was. Never what is in them"""
    report = run_json(sys.executable, "-I", os.path.join(HERE, "crash-report.py"),
                      "--since", str(int(time.time()) - 7 * 24 * 3600), "--scope", "shell", "--journal-lines", "0")
    if not isinstance(report, dict) or not isinstance(report.get("events"), list):
        raise Unknown
    # One crash leaves a folder of Quickshell's, and a core dump within the same minute
    own = [e["at"] for e in report["events"] if e.get("kind") == "qs-crash"]
    times = own + [e["at"] for e in report["events"]
                   if e.get("kind") == "coredump" and not any(abs(e["at"] - t) < 60 for t in own)]
    if not times:
        return "ok", [], {}
    return "notice", [], {"count": len(times), "last": max(times)}


# In the order the page shows them. The English title is for --text only
CHECKS = {
    "user-units": (user_units, "Background services of yours that failed"),
    "system-units": (system_units, "System services that failed"),
    "rebuild": (rebuild, "The shell's parts fit the installed Qt version"),
    "shell-units": (shell_units, "The shell's own services"),
    "shell-copies": (shell_copies, "Only one copy of the shell is running"),
    "packages": (packages, "The packages the shell needs"),
    "disk": (disk, "Free disk space"),
    "disk-errors": (disk_errors, "Errors the disk reported (btrfs)"),
    "kernel": (kernel, "The running kernel is the installed one"),
    "pacnew": (pacnew, "Settings files from updates that wait to be merged"),
    "helpers": (helpers, "The password-free helpers are of this version"),
    "settings-files": (settings_files, "The shell's settings files can be read"),
    "heavy-app": (heavy_app, "One heavy app at a time: its watcher runs, and the fans are set up"),
    "hyprland": (hyprland, "Hyprland's settings have no errors"),
    "portals": (portals, "The keyring and the file dialogs"),
    "fonts": (fonts, "The shell's fonts"),
    "last-good": (last_good, "The shell didn't have to go back to an earlier version"),
    "crashes": (crashes, "Crashes of the shell in the last 7 days"),
}


def check(name):
    try:
        state, items, values = CHECKS[name][0]()
    except Exception:  # whatever it was: the others go on, and the page says it couldn't be told
        state, items, values = "unknown", [], {}
    return {"id": name, "state": state, "items": items[:MAX_ITEMS], "values": dict(values, total=len(items))}


def check_all():
    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
        return list(pool.map(check, CHECKS))


# ---- repairs. Each gets a KEY that its check has just found again

class Refused(Exception):
    """Why something wasn't repaired, in one line"""


def do(*argv, limit=60):
    """A command that changes something: Refused with its last line when it fails"""
    try:
        p = subprocess.run(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=limit)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise Refused(f"{argv[0]}: {'it took too long' if isinstance(e, subprocess.TimeoutExpired) else e.strerror}") from None
    if p.returncode:
        lines = p.stderr.decode("utf-8", "replace").strip().splitlines()
        raise Refused(lines[-1] if lines else f"{argv[0]} ended with {p.returncode}")


def restart_unit(unit):
    if not re.match(r"(caelestia4-|xdg-desktop-portal)[^/]*\.service$", unit):
        raise Refused(f"{unit} isn't one of the shell's services")
    do("systemctl", "--user", "reset-failed", "--", unit)
    do("systemctl", "--user", "restart", "--", unit)
    stays_up(unit)


def stays_up(unit):
    """Refused when the unit ends again. `restart` says yes as soon as the program runs, and systemd starts one that ends at
    once several times more before it calls it failed: until then a new check would find nothing. So this waits for that"""
    until, ended = time.monotonic() + STAYS, False
    while True:
        res = run("systemctl", "--user", "show", "-p", "ActiveState,SubState,NRestarts", "--", unit)
        now = dict(l.split("=", 1) for l in res[1].splitlines() if "=" in l) if res and res[0] == 0 else {}
        if "ActiveState" not in now:
            raise Refused("it can't be told whether it runs now")
        failed = now["ActiveState"] == "failed"
        # (reset-failed has set the count to 0)
        if not ended and (now.get("SubState", "").startswith("auto-restart") or now.get("NRestarts", "0") != "0"):
            ended, until = True, time.monotonic() + 4 * STAYS
        if failed or time.monotonic() >= until:
            break
        time.sleep(0.2)
    if failed or ended:
        raise Refused("it ended again right after its start")


def parent_of(pid):
    with open(f"{ROOT}/proc/{pid}/stat", encoding="utf-8", errors="replace") as f:
        return int(f.read().rsplit(")", 1)[1].split()[1])


def end_copy(key):
    pid = int(key)
    try:
        # Held from here on: the signal reaches this very process, not another that got its number meanwhile
        handle = os.pidfd_open(pid)
    except OSError:
        return
    try:
        proc = f"{ROOT}/proc/{pid}"
        exe = os.path.basename(os.readlink(proc + "/exe").removesuffix(" (deleted)"))
        if os.stat(proc).st_uid != os.getuid() or exe not in CRASH.SHELL_EXES:
            raise Refused(f"process {pid} isn't a shell of yours")
        main, up = shell_pid(), pid
        while up > 1:
            if up == main:
                raise Refused(f"process {pid} belongs to {SHELL_UNIT}")
            up = parent_of(up)
        if pid not in shell_instances():
            raise Refused(f"process {pid} isn't a copy of the shell")
        signal.pidfd_send_signal(handle, signal.SIGTERM)
    except (OSError, ValueError, IndexError, Unknown):
        raise Refused(f"process {pid} couldn't be looked at") from None
    finally:
        os.close(handle)


def set_up_units(_key):
    repo = clone()
    if not repo:
        raise Refused("the caelestia_4 folder wasn't found")
    do("bash", os.path.join(repo, "tools/uwsm-setup.sh"), limit=120)


REPAIRS = {"user-units": restart_unit, "shell-copies": end_copy, "shell-units": set_up_units}


def repair(name, key):
    if name not in REPAIRS:
        print(f"system-check: {name} can't be repaired here", file=sys.stderr)
        return 1
    result = check(name)
    if result["state"] == "unknown":
        print("system-check: it can't be told whether that is still so", file=sys.stderr)
        return 1
    if key not in [i["key"] for i in result["items"]]:
        return 3
    try:
        REPAIRS[name](key)
    except Refused as e:
        print(f"system-check: {clean(redact(str(e)), 300)}", file=sys.stderr)
        return 1
    return 0


def as_text(results):
    words = {"ok": "fine", "notice": "look", "problem": "PROBLEM", "unknown": "can't tell", "skipped": "skipped"}
    lines = []
    for r in results:
        lines.append(f"{words[r['state']]:<11}{CHECKS[r['id']][1]}")
        lines += [f"{'':<13}{i['key']}" + (f" ({i['detail']})" if i["detail"] else "") for i in r["items"]]
        if "count" in r["values"]:
            last = datetime.datetime.fromtimestamp(r["values"]["last"]).strftime("%Y-%m-%d %H:%M")
            lines.append(f"{'':<13}{r['values']['count']} (the last one {last})")
    return "\n".join(lines)


def main(argv):
    if len(argv) == 3 and argv[0] == "--repair":
        return repair(*argv[1:])
    if argv not in ([], ["--text"]):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    results = check_all()
    if argv:
        print(as_text(results))
    else:
        checked = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
        print(json.dumps({"version": 1, "checked": checked, "results": results}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except BrokenPipeError:
        sys.exit(0)
