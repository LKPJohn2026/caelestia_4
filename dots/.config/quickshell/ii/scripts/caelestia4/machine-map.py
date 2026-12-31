#!/usr/bin/env python3
"""caelestia4: the map of this machine's desktop, for a coding agent (or a person) about to change it.

Prints, from what is on the machine right now: the versions, the session, the screens, which file belongs to which
part of the desktop (who owns it, how a change is applied, how to look at it), the caelestia4-* user units, the
shell's IPC targets, where the settings command is and a short list of things not to do. Nothing is cached and
nothing is written: every run asks again. Read-only: it never dispatches, restarts or reloads anything.

Usage:
  machine-map.py            Markdown on stdout
  machine-map.py --json     the same facts as one JSON object (keys: versions, session, monitors, subsystems, units,
                            ipc, settings, do_not)
  machine-map.py --help

Each command it asks (git, qs, hyprctl, uwsm, systemctl, pacman, qtpaths6, settings.py) gets 2 seconds and 1 MB of
output; one that is missing, slow, failing or printing more shows as "unavailable" and the rest is still printed. The
home folder is printed as "~" and a /home/NAME folder of this account as "/home/<user>"; in free text (version
strings) the account name is "<user>". Names (packages, units, IPC targets, screens) are printed as they are.
Screens come from `hyprctl -j monitors`: name, size, scale, refresh rate and focus only.

Exit codes: 0 printed (also when parts are unavailable), 1 could not write the output, 2 wrong usage.
"""
import argparse
import json
import math
import os
import pwd
import re
import select
import signal
import stat
import subprocess
import sys
import time

UNAVAILABLE = "unavailable"
SECTIONS = ["versions", "session", "monitors", "subsystems", "units", "ipc", "settings", "do_not"]
TITLES = {
    "versions": "Versions",
    "session": "Session",
    "monitors": "Monitors",
    "subsystems": "Subsystems",
    "units": "User units (caelestia4-*)",
    "ipc": "IPC targets",
    "settings": "Settings",
    "do_not": "Do not",
}
UNKNOWN = "unknown"
SHELL_UNIT = "caelestia4-shell.service"
# The most one command may print, and the most that is read of one file
OUTPUT_CAP = 1024 * 1024
# The packages a bug report names (the same list ./diagnose asks pacman for)
PACKAGES = [
    "hyprland", "uwsm", "hypridle", "hyprlock", "xdg-desktop-portal-hyprland", "qt6-base", "matugen", "greetd",
    "greetd-regreet", "gnome-keyring", "kitty", "fuzzel", "caelestia4-quickshell", "caelestia4-cli",
    "caelestia4-qtengine", "caelestia4-wormhole", "caelestia4-atlas",
]

HOME = os.environ.get("HOME") or os.path.expanduser("~")


def xdg_dir(name, default):
    # The XDG rule: a value that is not an absolute path is ignored
    value = os.environ.get(name) or ""
    return value if value.startswith("/") else os.path.join(HOME, default)


CONFIG = xdg_dir("XDG_CONFIG_HOME", ".config")
STATE = xdg_dir("XDG_STATE_HOME", ".local/state")
DATA = xdg_dir("XDG_DATA_HOME", ".local/share")
HERE = os.path.dirname(os.path.abspath(__file__))


def timeout_seconds():
    # C4_MAP_TIMEOUT only shortens the wait (the test uses it); 2 seconds is the most a command ever gets
    try:
        return min(2.0, max(0.05, float(os.environ.get("C4_MAP_TIMEOUT", "2"))))
    except ValueError:
        return 2.0


def user_names():
    names = {os.environ.get("USER"), os.environ.get("LOGNAME"), os.path.basename(HOME.rstrip("/"))}
    try:
        names.add(pwd.getpwuid(os.getuid()).pw_name)
    except (KeyError, OSError):
        pass
    # One letter would match far too much; such an account still has its home folder replaced below
    return sorted((n for n in names if n and len(n) > 1), key=len, reverse=True)


USERS = user_names()


def scrub_path(text):
    """A path, or a name that may hold one: the home folder as ~, this account's /home folder as /home/<user>."""
    text = str(text)
    home = HOME.rstrip("/")
    if home:
        text = re.sub(re.escape(home) + r"(?=/|$|[^\w.-])", "~", text)
    for name in USERS:
        text = re.sub(r"/home/" + re.escape(name) + r"(?=/|$|[^\w.-])", "/home/<user>", text)
    return text


def scrub_text(text):
    """Free text (a version string): as scrub_path, and the account name as a whole word becomes <user>.

    Only for values. A package, a unit or a config folder may be called what the account is called, so names and
    keys never go through this, and output is parsed before anything in it is replaced."""
    text = scrub_path(text)
    for name in USERS:
        text = re.sub(r"(?<![\w])" + re.escape(name) + r"(?![\w])", "<user>", text)
    return text


def printable(value):
    """The same data with every string made encodable: a byte that was not UTF-8 (an environment value) reads "?"."""
    if isinstance(value, str):
        return value.encode("utf-8", "replace").decode("utf-8")
    if isinstance(value, list):
        return [printable(v) for v in value]
    if isinstance(value, dict):
        return {printable(k): printable(v) for k, v in value.items()}
    return value


def stop(proc):
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except OSError:
        pass


def run(*argv):
    """(exit code, stdout) of a command, or None when it is missing, too slow, too loud or cannot be started."""
    env = dict(os.environ, LC_ALL="C")
    try:
        # Its own session, so that a child it left behind is stopped with it and cannot hold the pipe open
        proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                env=env, start_new_session=True)
    except OSError:
        return None
    deadline = time.monotonic() + timeout_seconds()
    chunks, size, done = [], 0, False
    try:
        fd = proc.stdout.fileno()
        # Read by hand: communicate() keeps all a command prints, and one that never stops would fill the memory
        while size <= OUTPUT_CAP:
            left = deadline - time.monotonic()
            if left <= 0 or not select.select([fd], [], [], left)[0]:
                break
            chunk = os.read(fd, 65536)
            if not chunk:
                done = True
                break
            size += len(chunk)
            chunks.append(chunk)
        if done:
            proc.wait(timeout=max(0.05, deadline - time.monotonic()))
    except (OSError, ValueError, subprocess.TimeoutExpired):
        done = False
    if not done:
        stop(proc)
    try:
        proc.stdout.close()
        proc.wait(timeout=1)
    except (OSError, subprocess.TimeoutExpired):
        pass
    if not done or size > OUTPUT_CAP:
        return None
    return proc.returncode, b"".join(chunks).decode("utf-8", "replace")


def ok_output(*argv):
    """The trimmed stdout of a command that succeeded and said something, else None."""
    res = run(*argv)
    if res is None or res[0] != 0 or not res[1].strip():
        return None
    return res[1].strip()


def run_json(*argv):
    text = ok_output(*argv)
    if text is None:
        return None
    try:
        return json.loads(text)
    except (ValueError, RecursionError):
        # RecursionError: brackets nested too deep for the parser
        return None


def read_text(path):
    try:
        # stat first: opening a FIFO that somebody left at the path would wait for ever
        if not stat.S_ISREG(os.stat(path).st_mode):
            return None
        with open(path, "rb") as f:
            return f.read(OUTPUT_CAP).decode("utf-8", "replace")
    except OSError:
        return None


# --- versions

def clone_version():
    repo = (read_text(os.path.join(CONFIG, "caelestia4/repo")) or "").strip()
    if not repo or not os.path.isdir(os.path.join(repo, ".git")):
        return UNAVAILABLE
    # describe only reads; no --dirty, which may refresh the index (as nexus-diagnostics.sh)
    os.environ["GIT_OPTIONAL_LOCKS"] = "0"
    out = ok_output("git", "-C", repo, "describe", "--tags", "--always")
    return scrub_text(out.splitlines()[0]) if out else UNAVAILABLE


def hyprland_version():
    v = run_json("hyprctl", "-j", "version")
    if not isinstance(v, dict):
        return UNAVAILABLE
    name = v.get("tag") or v.get("version") or "?"
    return scrub_text(f"{name} ({str(v.get('commit') or '')[:9]}, {v.get('branch') or '?'})")


def qt_version():
    for cmd in ("qtpaths6", "/usr/lib/qt6/bin/qtpaths6"):
        out = ok_output(cmd, "--qt-version")
        if out:
            return scrub_text(out.splitlines()[0])
    out = ok_output("pacman", "-Q", "qt6-base")
    return scrub_text(out.split()[-1]) if out else UNAVAILABLE


def distro():
    text = read_text("/etc/os-release") or ""
    fields = dict(re.findall(r'^(PRETTY_NAME|NAME)="?([^"\n]*)"?$', text, re.M))
    return scrub_text(fields.get("PRETTY_NAME") or fields.get("NAME") or UNAVAILABLE)


def packages():
    # pacman exits 1 when one of them is not installed and still lists the others
    res = run("pacman", "-Q", *PACKAGES)
    if res is None:
        return UNAVAILABLE
    found = {}
    for line in res[1].splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[0] in PACKAGES:
            # The name is matched as pacman printed it; only the version is free text
            found[parts[0]] = scrub_text(parts[1])
    return found


def versions():
    qs = ok_output("qs", "--version")
    return {
        "caelestia4": clone_version(),
        "quickshell": scrub_text(qs.splitlines()[0]) if qs else UNAVAILABLE,
        "hyprland": hyprland_version(),
        "qt": qt_version(),
        "kernel": scrub_text(os.uname().release),
        "distro": distro(),
        "packages": packages(),
    }


# --- session

def session():
    res = run("uwsm", "check", "is-active")
    uwsm = UNAVAILABLE if res is None else ("active" if res[0] == 0 else "not active")
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        compositor = "Hyprland"
    else:
        compositor = scrub_path(os.environ.get("XDG_CURRENT_DESKTOP") or UNAVAILABLE)
    # is-active prints the state and exits non-zero for anything but "active"
    res = run("systemctl", "--user", "is-active", SHELL_UNIT)
    state = scrub_path(res[1].strip().splitlines()[0]) if res and res[1].strip() else UNAVAILABLE
    return {
        "uwsm": uwsm,
        "compositor": compositor,
        "session_type": scrub_path(os.environ.get("XDG_SESSION_TYPE") or UNAVAILABLE),
        "shell_unit": SHELL_UNIT,
        "shell_unit_state": state,
    }


# --- monitors

def number(value):
    # Python's parser takes NaN and Infinity, which are not JSON: such a value is no number here
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        return None
    return value


def monitors():
    data = run_json("hyprctl", "-j", "monitors")
    if not isinstance(data, list):
        return {"status": UNAVAILABLE, "count": 0, "screens": []}
    screens = []
    for m in data:
        if not isinstance(m, dict):
            continue
        refresh = number(m.get("refreshRate"))
        # Only these fields: the description, make, model and serial stay on the machine
        screens.append({
            "name": scrub_path(m.get("name") or "?"),
            "width": number(m.get("width")),
            "height": number(m.get("height")),
            "scale": number(m.get("scale")),
            "refresh": round(refresh, 2) if refresh is not None else None,
            "focused": m.get("focused") is True,
        })
    return {"status": "ok", "count": len(screens), "screens": screens}


# --- subsystems

def pictures_dir():
    """The Pictures folder as Qt finds it (the shell's default wallpaper folder is under it), or None."""
    text = read_text(os.path.join(CONFIG, "user-dirs.dirs")) or ""
    found = re.findall(r'^[ \t]*XDG_PICTURES_DIR="([^"\n]*)"', text, re.M)
    if not found:
        return os.path.join(HOME, "Pictures")
    value = found[-1]
    if value == "$HOME" or value.startswith("$HOME/"):
        value = HOME + value[5:]
    return value if value.startswith("/") else None


def wallpaper_dir():
    """The folder the shell lists wallpapers from, or None when it cannot be told from here."""
    # shell.json is sparse: the key is only there when the folder was changed
    try:
        value = json.loads(read_text(os.path.join(CONFIG, "caelestia/shell.json")) or "")["paths"]["wallpaperDir"]
    except (ValueError, RecursionError, KeyError, TypeError):
        value = None
    if isinstance(value, str) and value:
        if value == "~" or value.startswith("~/"):
            value = HOME + value[1:]
        # A relative value is resolved by the shell against a folder of its own, not against this command's
        return value if value.startswith("/") else None
    pictures = pictures_dir()
    return os.path.join(pictures, "Wallpapers") if pictures else None


def default_terminal():
    for line in (read_text(os.path.join(CONFIG, "xdg-terminals.list")) or "").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            # It is put into the table's text: only what a desktop entry's id or path is made of
            return scrub_path(line) if re.fullmatch(r"[\w.+:@/~-]+", line) else None
    return None


def path_entry(path):
    if path is None:
        return {"path": UNKNOWN, "state": UNKNOWN}
    return {"path": scrub_path(path), "state": "exists" if os.path.exists(path) else "missing"}


def subsystems():
    c, s = CONFIG, STATE
    ii = os.path.join(c, "quickshell/ii")
    hypr = os.path.join(c, "hypr")
    generated = os.path.join(s, "quickshell/user/generated")
    term = default_terminal()
    rows = [
        ("shell", [ii],
         f"user unit {SHELL_UNIT} (qs -c ii)",
         "The folder is replaced on every install or update: change the clone and install, or use a setting. "
         f"No hot reload: `systemctl --user restart {SHELL_UNIT}` (not while a window is fullscreen or the screen "
         "is locked).",
         f"`systemctl --user status {SHELL_UNIT}`; `journalctl --user -u {SHELL_UNIT} -b`"),
        ("shell settings (Caelestia, c: ids)", [os.path.join(c, "caelestia/shell.json")],
         "the shell, which watches the file; only changed keys are in it",
         "`settings.py set c:<key> <value>`; applies at once unless `settings.py describe` says otherwise.",
         "`settings.py list --changed`; `settings.py get c:<key>`"),
        ("shell settings (end-4, e4: ids)", [os.path.join(c, "illogical-impulse/config.json")],
         "the shell, which watches the file and rewrites all of it from memory",
         "`settings.py set e4:<key> <value>`; do not edit the file by hand while the shell runs.",
         "`settings.py list --changed`; `settings.py get e4:<key>`"),
        ("Hyprland config", [os.path.join(hypr, "hyprland.lua"), os.path.join(hypr, "hyprland")],
         "Hyprland (Lua config); replaced on every install or update",
         "Do not edit: put your own lines in the Hyprland user files, then `hyprctl reload`.",
         "`hyprctl -j version`; `hyprctl -j binds`; log: $XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/"
         "hyprland.log"),
        ("Hyprland user files",
         [os.path.join(hypr, "custom"), os.path.join(hypr, "custom/keybinds.lua"),
          os.path.join(hypr, "custom/nexus-keybinds.lua"), os.path.join(hypr, "monitors.lua"),
          os.path.join(hypr, "workspaces.lua")],
         "you: custom/ and workspaces.lua. Generated: custom/nexus-keybinds.lua (Nexus > Keybinds) and monitors.lua "
         "(Nexus > Display)",
         "Edit the files in custom/ (variables.lua overrides the defaults), then `hyprctl reload`. Environment "
         "changes need a new login. Leave the two generated files to Nexus.",
         "`hyprctl -j binds`; `hyprctl -j monitors`"),
        ("shell overrides", [os.path.join(hypr, "hyprland/shellOverrides/main.lua")],
         "the shell (Nexus writes it; loaded last by Hyprland)",
         "Never edit: change the option in Nexus or with settings.py.",
         "read the file"),
        ("hyprlock",
         [os.path.join(hypr, "hyprlock.conf"), os.path.join(hypr, "hyprlock")],
         "hyprlock, started by the shell's lock screen when the setting e4:lock.useHyprlock is on (else the shell "
         "locks itself); hyprlock.conf and hyprlock/ are replaced on every install; strings.conf, layout.conf, "
         "colors.conf and lockwall.conf in it are generated",
         "Lock settings are protected: change them in Nexus. A change shows at the next lock. Never dispatch a "
         "lock to test.",
         "`journalctl -t hyprlock -t hyprlock-guard`"),
        ("hypridle",
         [os.path.join(hypr, "hypridle.conf"), os.path.join(hypr, "hypridle-timeouts.conf")],
         "user unit hypridle.service; hypridle.conf is replaced on every install, hypridle-timeouts.conf is "
         "written by Nexus",
         "Change the idle times in Nexus (it writes the file and restarts hypridle.service).",
         "`systemctl --user status hypridle.service`"),
        ("colours and theme",
         [os.path.join(s, "caelestia/scheme.json"), os.path.join(generated, "colors.json"),
          os.path.join(hypr, "hyprland/colors.lua"), os.path.join(hypr, "hyprlock/colors.conf"),
          os.path.join(c, "matugen/config.toml")],
         "caelestia-cli owns scheme.json; its hook (scheme.py bridge) regenerates the other files",
         "Never edit the generated files. Nexus > Wallpaper & style, or "
         "`~/.config/quickshell/ii/modules/caelestia/utils/scripts/scheme.py set ...` (usage at the top of that "
         "file).",
         "`~/.config/quickshell/ii/modules/caelestia/utils/scripts/scheme.py get`"),
        ("wallpaper", [wallpaper_dir(), os.path.join(generated, "wallpaper/path.txt")],
         "the shell (folder: the setting c:paths.wallpaperDir; unset, it is Wallpapers in the Pictures folder)",
         "`qs -c ii ipc call wallpaper set <file>`; it also makes the colours again.",
         "`qs -c ii ipc call wallpaper get`; `qs -c ii ipc call wallpaper list`"),
        ("notifications", [],
         "the shell is the notification server (no mako or dunst)",
         "Settings (settings.py list notif); do not start another notification daemon.",
         "`qs -c ii ipc call notifs isDndEnabled`"),
        ("terminal",
         [os.path.join(c, "xdg-terminals.list"), os.path.join(c, "kitty/kitty.conf"),
          os.path.join(c, "foot/foot.ini"), os.path.join(generated, "terminal/kitty-theme.conf")],
         "you (created when missing, then never replaced); kitty-theme.conf is generated"
         + (f"; default terminal entry: {term}" if term else ""),
         "The default terminal is the first line of xdg-terminals.list. Edit kitty.conf or foot.ini freely, not "
         "the generated theme.",
         "read the files"),
        ("updater",
         [os.path.join(ii, "scripts/caelestia4/system-update.sh"), os.path.join(s, "caelestia4/update.log")],
         "started by the user from Nexus > Updates, in a terminal",
         "Do not run it for the user, and do not run the sudo tools in the clone (tools/update-sudo-rule.sh "
         "enable/disable, tools/aur-update-service.sh, tools/passwordless-sudo-setup.sh enable/disable, "
         "tools/fans-full-setup.sh enable/try/disable): tell the user the command.",
         # No path for the sudoers rule: its folder is root's, so "missing" would be a guess
         "read update.log; whether updates need no password: `tools/update-sudo-rule.sh status` in the clone (no "
         "sudo). While passwordless sudo is on (`qs -c ii ipc call passwordlessSudo isActive`) sudo asks no "
         "password: that is for the user, not a reason to run sudo."),
        ("greetd (login screen)",
         ["/etc/greetd/config.toml", "/etc/greetd/hyprland.lua", "/etc/greetd/regreet.toml"],
         "system unit greetd.service; the files are written by tools/greetd-setup.sh in the clone (asks for sudo)",
         "Do not edit or run it: tell the user to run tools/greetd-setup.sh in the clone.",
         "`systemctl status greetd.service`"),
        ("keyring", [os.path.join(DATA, "keyrings")],
         "gnome-keyring (it serves org.freedesktop.secrets)",
         "Never read, copy or change it. Switching is the user's job: tools/keyring-switch.sh set, prepare or "
         "finish in the clone.",
         "`tools/keyring-switch.sh status` in the clone (prints no values)"),
    ]
    return [
        {
            "name": name,
            "paths": [path_entry(p) for p in paths],
            "owner": owner,
            "apply": apply,
            "inspect": inspect,
        }
        for name, paths, owner, apply, inspect in rows
    ]


# --- units, IPC, settings

def units():
    # Asked at run time: some caelestia4-* units of a machine have no file in the clone
    common = ("caelestia4-*", "--no-legend", "--plain", "--no-pager")
    res = run("systemctl", "--user", "list-units", "--all", *common)
    if res is None or res[0] != 0:
        return {"status": UNAVAILABLE, "list": []}
    found = []
    for line in res[1].splitlines():
        parts = line.split(None, 4)
        if len(parts) >= 4 and parts[0].startswith("caelestia4-"):
            found.append({"unit": parts[0], "active": parts[2], "sub": parts[3], "file": None})
    # list-units leaves out a unit whose file is installed and not loaded (disabled, or never started)
    res = run("systemctl", "--user", "list-unit-files", *common)
    loaded = {u["unit"]: u for u in found}
    for line in (res[1].splitlines() if res and res[0] == 0 else []):
        parts = line.split()
        if len(parts) < 2 or not parts[0].startswith("caelestia4-"):
            continue
        name, state = parts[0], parts[1]
        if name in loaded:
            loaded[name]["file"] = state
        # A template's file (name@.type) is loaded as its instances, which are in the list already
        elif not ("@." in name and any(u.startswith(name.split("@.")[0] + "@") for u in loaded)):
            found.append({"unit": name, "active": "not loaded", "sub": "", "file": state})
    return {"status": "ok", "list": found}


def ipc():
    out = ok_output("qs", "-c", "ii", "ipc", "show")
    names = re.findall(r"^target\s+(\S+)", out or "", re.M)
    if not names:
        return {"status": UNAVAILABLE, "targets": []}
    return {"status": "ok", "targets": names}


def settings():
    path = os.path.join(HERE, "settings.py")
    info = {"command": scrub_path(path), "state": "exists" if os.path.isfile(path) else "missing",
            "changed": UNAVAILABLE}
    if info["state"] == "exists":
        data = run_json(sys.executable, path, "list", "--changed", "--json")
        if isinstance(data, dict):
            # Whatever the list is called, it is the one list in the object
            lists = [v for v in data.values() if isinstance(v, list)]
            data = lists[0] if len(lists) == 1 else None
        if isinstance(data, list):
            info["changed"] = len(data)
    return info


DO_NOT = [
    "Do not run the clone's install.sh or tools/install-main.sh, a tool that asks for sudo (update-sudo-rule.sh "
    "enable/disable, aur-update-service.sh, passwordless-sudo-setup.sh enable/disable, fans-full-setup.sh "
    "enable/try/disable, greetd-setup.sh, fonts-install.sh) or tools/keyring-switch.sh set/prepare/finish: give the user the command. "
    "`status` of update-sudo-rule.sh, of passwordless-sudo-setup.sh, of fans-full-setup.sh and of keyring-switch.sh "
    "only reads.",
    "Do not run `gpu-turn free` and do not press a button in a notice of a waiting game: whose turn it is on the "
    "graphics card is the user's choice. Do not open /run/caelestia4-fans.sock: it turns every fan up.",
    "Do not turn on passwordless sudo and do not start its helper (/usr/local/lib/caelestia4/passwordless-sudo): "
    "only the user does, in the shell. While it is on, still run nothing as root unless the user asked for that "
    "command.",
    "Do not edit ~/.config/quickshell/ii, ~/.config/hypr/hyprland.lua, ~/.config/hypr/hyprland/ or the hyprlock and "
    "hypridle files: the next install or update replaces them. Your lines go in ~/.config/hypr/custom/.",
    "Do not edit generated files (colours, shellOverrides/main.lua, custom/nexus-keybinds.lua, monitors.lua, "
    "hypridle-timeouts.conf, hyprlock/*.conf): change the setting that makes them.",
    "Do not dispatch lock, suspend, logout or power actions, and do not call the lock IPC target, to test "
    "something.",
    f"Do not restart {SHELL_UNIT} or reload Hyprland while a window is fullscreen or the screen is locked; ask "
    "first in any case.",
    "Do not edit the settings files by hand when settings.py can set the option; an option it refuses is "
    "protected, and the user changes it in Nexus (Super+I).",
    "Do not read or print secrets: the keyring, API keys in the settings, ~/.config/caelestia4/push-denylist.",
    "Do not write a screen's name, model or mode into any file: read them when needed (hyprctl -j monitors).",
    "Do not run ./diagnose in the clone unattended (it asks about uploading); "
    "~/.config/quickshell/ii/scripts/caelestia4/nexus-diagnostics.sh is the read-only one.",
]


def collect():
    return printable({
        "versions": versions(),
        "session": session(),
        "monitors": monitors(),
        "subsystems": subsystems(),
        "units": units(),
        "ipc": ipc(),
        "settings": settings(),
        "do_not": list(DO_NOT),
    })


# --- Markdown

def cell(text):
    return str(text).replace("|", "\\|").replace("\n", " ")


def plain(text):
    """A value from the machine as table or list text: it cannot start a code span or an HTML tag."""
    return re.sub(r"<(?!user>)", "&lt;", cell(text).replace("`", "'"))


def code(text):
    """A value from the machine inside a code span: a backtick in it would end the span early."""
    return "`" + cell(text).replace("`", "'") + "`"


def show(value):
    return UNAVAILABLE if value is None else f"{value:g}" if isinstance(value, float) else str(value)


def markdown(data):
    out = ["# Machine map (caelestia_4)", "",
           "Read from this machine when the command ran. `settings.py` and `machine-map.py` are in "
           "`~/.config/quickshell/ii/scripts/caelestia4/`; \"the clone\" is the folder named in "
           "`~/.config/caelestia4/repo`.", ""]

    def head(key):
        out.extend([f"## {TITLES[key]}", ""])

    v = data["versions"]
    head("versions")
    for label, key in (("caelestia4 (clone)", "caelestia4"), ("Quickshell", "quickshell"), ("Hyprland", "hyprland"),
                       ("Qt", "qt"), ("Kernel", "kernel"), ("Distro", "distro")):
        out.append(f"- {label}: {plain(v[key])}")
    pk = v["packages"]
    if isinstance(pk, dict):
        out.append("- Packages: " + (", ".join(f"{n} {plain(pk[n])}" for n in sorted(pk)) or "none of the known ones"))
    else:
        out.append(f"- Packages: {pk}")
    out.append("")

    s = data["session"]
    head("session")
    out.extend([f"- uwsm session: {s['uwsm']}", f"- Compositor: {plain(s['compositor'])}",
                f"- Session type: {plain(s['session_type'])}",
                f"- Shell unit: {s['shell_unit']}, {plain(s['shell_unit_state'])}", ""])

    m = data["monitors"]
    head("monitors")
    if m["status"] != "ok":
        out.append(f"{UNAVAILABLE} (`hyprctl -j monitors` did not answer)")
    else:
        out.extend([f"Count: {m['count']}", "", "| Name | Size | Scale | Refresh (Hz) | Focused |",
                    "|---|---|---|---|---|"])
        for scr in m["screens"]:
            size = f"{show(scr['width'])} x {show(scr['height'])}"
            out.append(f"| {plain(scr['name'])} | {size} | {show(scr['scale'])} | {show(scr['refresh'])} | "
                       f"{'yes' if scr['focused'] else 'no'} |")
    out.append("")

    head("subsystems")
    out.extend(["| Part | Paths | Owner | To apply a change | To inspect |", "|---|---|---|---|---|"])
    for row in data["subsystems"]:
        paths = "<br>".join("unknown (not an absolute path)" if p["state"] == UNKNOWN
                            else f"{code(p['path'])} ({p['state']})" for p in row["paths"]) or "(no file)"
        out.append(f"| {cell(row['name'])} | {paths} | {cell(row['owner'])} | {cell(row['apply'])} | "
                   f"{cell(row['inspect'])} |")
    out.append("")

    u = data["units"]
    head("units")
    if u["status"] != "ok":
        out.append(f"{UNAVAILABLE} (`systemctl --user list-units 'caelestia4-*'` did not answer)")
    elif not u["list"]:
        out.append("none")
    else:
        for x in u["list"]:
            detail = [plain(d) for d in (x["sub"], f"file {x['file']}" if x["file"] else "") if d]
            out.append(f"- {plain(x['unit'])}: {plain(x['active'])}" + (f" ({', '.join(detail)})" if detail else ""))
    out.append("")

    i = data["ipc"]
    head("ipc")
    if i["status"] != "ok":
        out.append(f"{UNAVAILABLE} (`qs -c ii ipc show` did not answer: is the shell running?)")
    else:
        out.extend([", ".join(plain(t) for t in i["targets"]), "",
                    "Functions of each: `qs -c ii ipc show`. Call: `qs -c ii ipc call <target> <function> [args]`."])
    out.append("")

    st = data["settings"]
    head("settings")
    out.extend([f"- Command: {code(st['command'])} ({st['state']}); start with `settings.py --help`",
                f"- Options changed from their default: {st['changed']}", ""])

    head("do_not")
    out.extend(f"- {line}" for line in data["do_not"])
    return "\n".join(out) + "\n"


def main():
    parser = argparse.ArgumentParser(
        prog="machine-map.py",
        description="Print the map of this machine's caelestia_4 desktop: versions, session, screens, which file "
                    "belongs to which part (owner, how to apply a change, how to inspect), the caelestia4-* user "
                    "units, the shell's IPC targets, the settings command and a do-not list. Read at run time, "
                    "read-only, nothing cached or written.",
        epilog="Sections, in this order (the keys of the --json object): " + ", ".join(SECTIONS) + ". A part that "
               "cannot be read (command missing, no answer in 2 seconds, more than 1 MB of output) is "
               "\"unavailable\"; the rest is still printed. The home folder is shown as ~. Exit codes: 0 printed, "
               "1 could not write the output, "
               "2 wrong usage.")
    parser.add_argument("--json", action="store_true", help="one JSON object instead of Markdown")
    args = parser.parse_args()
    data = collect()
    # allow_nan=False: a NaN that got this far must fail here, not be printed as a word no JSON parser takes
    text = json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False) + "\n" if args.json else markdown(data)
    try:
        sys.stdout.write(text)
        sys.stdout.flush()
    except (OSError, AttributeError, ValueError):
        # The reader went away (a closed pipe), or stdout was closed before the start (then it is None): nothing
        # more to say, and no traceback at exit
        try:
            os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        except (OSError, AttributeError, ValueError):
            pass
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
