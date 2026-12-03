#!/usr/bin/env python3
"""caelestia4: tell coding agents (Claude Code, Codex, anything that reads ~/.agents) about this desktop. Opt-in.

Nothing here runs unless you run it. `enable` does two things, both inside your home folder:
  1. links the caelestia4 skill (a folder of instructions, installed with the shell) into the agents' skill folders:
       ~/.agents/skills/caelestia4   (always; ~/.agents and ~/.agents/skills are created)
       ~/.claude/skills/caelestia4   (only when ~/.claude exists)
     A path that is already there and is not this tool's own link is never replaced.
  2. adds one short block of text, between two marker lines, to the agents' instruction files:
       ~/.agents/AGENTS.md   (created when missing)
       ~/.claude/CLAUDE.md   (only when ~/.claude exists)
       ~/.codex/AGENTS.md    (only when ~/.codex exists)
     The block says: this desktop is caelestia_4; read the skill first; run machine-map.py for the facts of this
     machine; change shell settings with settings.py; never edit generated files. Everything outside the block
     stays byte for byte. Two of these files that are really one file (a symlink) are edited once, through the link.
     A file with a damaged block (a begin line with no end line, or two blocks) is refused and left untouched.
`disable` takes all of it away again: the block and the blank line added before it, a file that this leaves empty,
the links (only this tool's), and ~/.agents/skills, ~/.claude/skills and ~/.agents, each only when this run took
something out of it, it is a real folder (not a symlink or the target of one) and it is left empty.
A file you cannot write (read-only) is refused, not replaced.
`status` shows each item as on, off, outdated (the block or link differs from what enable would write) or blocked
(something else is in the way), and one overall line: on, partly or off.

Before an existing file is changed, a copy goes to ~/.local/state/caelestia4/backup-<time>/ (same relative path).
Honours HOME, XDG_CONFIG_HOME and XDG_STATE_HOME (a value that is not an absolute path is ignored). Needs only
what the installer put in ~/.config/quickshell/ii.

Usage: agent-setup.py status  [--only agents,claude,codex]
       agent-setup.py enable  [--dry-run] [--only agents,claude,codex]
       agent-setup.py disable [--dry-run] [--only agents,claude,codex]
  --dry-run   print what would change and change nothing
  --only      limit to these groups: agents (~/.agents), claude (~/.claude), codex (~/.codex)

Exit codes: 0 done (status: always 0), 1 something was refused or failed (the rest was still done), 2 usage.
"""
import argparse
import os
import re
import shutil
import stat
import sys
import tempfile
import time

GROUPS = ("agents", "claude", "codex")
SKILL_TAIL = "quickshell/ii/agents/skills/caelestia4"
BEGIN = b"<!-- caelestia4:begin (added by caelestia_4's agent-setup.py; remove with: agent-setup.py disable) -->"
END = b"<!-- caelestia4:end -->"
# An older or hand-edited begin line still counts as a begin line, so its block is found and replaced.
BEGIN_RE = re.compile(rb"<!-- caelestia4:begin\b[^\r\n]*?-->")
END_RE = re.compile(re.escape(END))

HOME = os.path.abspath(os.environ.get("HOME") or os.path.expanduser("~"))
REAL_HOME = os.path.realpath(HOME)


def xdg(name, default):
    """A relative value is ignored (XDG base directory spec): the result must not depend on the current folder"""
    value = os.environ.get(name) or ""
    return os.path.normpath(value) if os.path.isabs(value) else os.path.join(HOME, default)


CONFIG = xdg("XDG_CONFIG_HOME", ".config")
STATE = xdg("XDG_STATE_HOME", ".local/state")
II = os.path.join(CONFIG, "quickshell/ii")
SKILL = os.path.join(II, "agents/skills/caelestia4")
SCRIPTS = os.path.join(II, "scripts/caelestia4")


def tilde(path):
    """The path as it is printed and written into the block: the home folder is ~, so no user name shows"""
    path = str(path)
    if path == HOME:
        return "~"
    return "~" + path[len(HOME):] if path.startswith(HOME + os.sep) else path


def block_text(nl=b"\n"):
    lines = [
        BEGIN,
        b"## caelestia_4 desktop",
        b"",
        b"This desktop is caelestia_4 (Hyprland with a Quickshell shell). Before changing any desktop config:",
        # fsencode: a path that is not UTF-8 is written as its own bytes.
        b"- Read the skill first: " + os.fsencode(tilde(os.path.join(SKILL, "SKILL.md"))),
        b"- Run `" + os.fsencode(tilde(os.path.join(SCRIPTS, "machine-map.py")))
        + b"` for the facts of this machine (paths, versions, units, what applies a change).",
        b"- Change shell settings with `" + os.fsencode(tilde(os.path.join(SCRIPTS, "settings.py")))
        + b"` (`--help` explains it), not by editing the JSON files.",
        b"- Never edit generated files; the skill says which ones they are.",
        END,
    ]
    return nl.join(lines)


class Item:
    """One thing enable makes: a skill link or a block in a file"""

    def __init__(self, kind, group, path):
        self.kind, self.group, self.path = kind, group, path
        # The folder that has to exist for enable to touch this item (None: enable creates what is missing).
        self.needs = None if group == "agents" else os.path.join(HOME, "." + group)

    @property
    def name(self):
        return ("skill link " if self.kind == "link" else "pointer block in ") + tilde(self.path)

    def real(self):
        """Where a write really lands: links in the way are followed, so the same file is seen as the same"""
        if self.kind == "link":
            return os.path.join(os.path.realpath(os.path.dirname(self.path)), os.path.basename(self.path))
        return os.path.realpath(self.path)

    def skipped(self):
        return self.needs is not None and not os.path.isdir(self.needs)


def items(only):
    all_items = [
        Item("link", "agents", os.path.join(HOME, ".agents/skills/caelestia4")),
        Item("link", "claude", os.path.join(HOME, ".claude/skills/caelestia4")),
        Item("block", "agents", os.path.join(HOME, ".agents/AGENTS.md")),
        Item("block", "claude", os.path.join(HOME, ".claude/CLAUDE.md")),
        Item("block", "codex", os.path.join(HOME, ".codex/AGENTS.md")),
    ]
    return [i for i in all_items if i.group in only]


# ---- reading the present state ----

def link_is_ours(path):
    """This tool's link: a symlink into .../quickshell/ii/agents/skills/caelestia4, wherever the config folder is"""
    if not os.path.islink(path):
        return False
    return os.path.normpath(os.readlink(path)).replace(os.sep, "/").endswith("/" + SKILL_TAIL)


def link_state(item):
    """(state, note) of a skill link"""
    path = item.real()
    if not os.path.lexists(path):
        return "off", ""
    if not link_is_ours(path):
        what = "a symlink to somewhere else" if os.path.islink(path) else "not a symlink made by this tool"
        return "blocked", f"{tilde(item.path)} exists and is {what}"
    if os.readlink(path) != SKILL:
        return "outdated", f"points to {tilde(os.readlink(path))}"
    return "on", "" if os.path.isdir(SKILL) else "the skill folder it points to is missing"


def find_block(data):
    """(start, end) of the one block in data, None when there is none, or a str saying what is wrong"""
    begins = [m for m in BEGIN_RE.finditer(data)]
    ends = [m for m in END_RE.finditer(data)]
    if not begins and not ends:
        return None
    if len(begins) > 1 or len(ends) > 1:
        return "has more than one caelestia4 block"
    if not ends:
        return "has a caelestia4 begin line with no end line"
    if not begins:
        return "has a caelestia4 end line with no begin line"
    if ends[0].start() < begins[0].end():
        return "has the caelestia4 end line before the begin line"
    return begins[0].start(), ends[0].end()


def read_file(path):
    """(bytes or None when missing, problem or None). Only a plain file is ever read."""
    try:
        st = os.stat(path)
    except FileNotFoundError:
        return None, None
    except OSError as e:
        return None, f"cannot be read ({e.strerror})"
    if not stat.S_ISREG(st.st_mode):
        return None, "is not a plain file"
    try:
        with open(path, "rb") as f:
            return f.read(), None
    except OSError as e:
        return None, f"cannot be read ({e.strerror})"


def newline_of(data):
    """The file's own line ending, so a file with Windows line endings keeps them in the block too"""
    crlf = data.count(b"\r\n")
    return b"\r\n" if crlf > data.count(b"\n") - crlf else b"\n"


def block_state(item):
    """(state, note) of the block in a file"""
    data, problem = read_file(item.real())
    if problem:
        return "blocked", f"{tilde(item.path)} {problem}"
    if data is None:
        return "off", ""
    found = find_block(data)
    if found is None:
        return "off", ""
    if isinstance(found, str):
        return "blocked", f"{tilde(item.path)} {found}"
    old = data[found[0]:found[1]]
    return ("on", "") if old.replace(b"\r\n", b"\n") == block_text() else ("outdated", "the block text differs")


def state_of(item):
    return link_state(item) if item.kind == "link" else block_state(item)


# ---- the text edits (pure: bytes in, bytes out) ----

def with_block(data):
    """data with the block added or replaced; data is b"" for a new file"""
    found = find_block(data)
    if isinstance(found, tuple):
        old = data[found[0]:found[1]]
        return data[:found[0]] + block_text(b"\r\n" if b"\r\n" in old else b"\n") + data[found[1]:]
    if not data:
        return block_text() + b"\n"
    nl = newline_of(data)
    if data.endswith(b"\n"):
        return data + nl + block_text(nl) + nl
    # A file with no final newline gets none after the block either: that is how disable knows to give the
    # file back without one.
    return data + nl + nl + block_text(nl)


def without_block(data):
    """data with the block gone, and with it the blank line and line end that with_block added"""
    start, end = find_block(data)
    nl = b"\r\n" if b"\r\n" in data[start:end] else b"\n"
    pre, post = data[:start], data[end:]
    if not post:
        # The block is the end of the file: the file had no final newline before (see with_block).
        for _ in range(2):
            if pre.endswith(nl):
                pre = pre[:-len(nl)]
        return pre
    if post.startswith(nl):
        post = post[len(nl):]
    elif post.startswith(b"\n"):
        post = post[1:]
    if pre.endswith(nl) and (len(pre) == len(nl) or pre[:-len(nl)].endswith(b"\n")):
        pre = pre[:-len(nl)]
    return pre + post


# ---- writing ----

class Backup:
    """Copies of files as they were before this run's first change, in one folder per run (made on first use)"""

    def __init__(self):
        self.dir = None  # set once the folder exists
        self.done = set()

    def keep(self, path):
        if path in self.done or not os.path.isfile(path):
            return
        if self.dir is None:
            base = os.path.join(STATE, "caelestia4", "backup-" + time.strftime("%Y%m%d-%H%M%S"))
            folder, n = base, 1
            # enable and disable within one second must not write over each other's copies.
            while True:
                try:
                    os.makedirs(folder)
                    break
                except FileExistsError:
                    n += 1
                    folder = f"{base}-{n}"
            self.dir = folder
        # path is a real path; HOME itself may be reached through a symlink.
        rel = path.lstrip(os.sep)
        for base in (HOME, REAL_HOME):
            if path.startswith(base + os.sep):
                rel = os.path.relpath(path, base)
                break
        dest = os.path.join(self.dir, rel)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        shutil.copy2(path, dest)
        self.done.add(path)


def write_file(path, data):
    """Temp file and rename in the same folder, so a reader never sees half a file; an existing file's mode stays"""
    folder = os.path.dirname(path)
    try:
        mode = stat.S_IMODE(os.stat(path).st_mode)
    except FileNotFoundError:
        mode = None
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".caelestia4-", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        if mode is None:
            # mkstemp makes 0600; a new instructions file is an ordinary file under the user's umask.
            umask = os.umask(0)
            os.umask(umask)
            mode = 0o666 & ~umask
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def dir_problem(path):
    """Why the folder at path cannot be made: the nearest thing that exists on the way to it is not a folder.
    Asked by the plan and by the real run alike, so that --dry-run and the real run agree."""
    while not os.path.lexists(path):
        parent = os.path.dirname(path)
        if parent == path:
            return None
        path = parent
    return None if os.path.isdir(path) else f"{tilde(path)} exists and is not a folder"


def make_dirs(path):
    """The folder at path, made when missing. A str comes back when it cannot be."""
    problem = dir_problem(path)
    if problem:
        return problem
    try:
        os.makedirs(path, exist_ok=True)  # another run may make it at the same moment
    except OSError as e:
        return f"{tilde(path)} cannot be created ({e.strerror})"
    return None


def tidy(gone, only, dry):
    """disable: removes (or, for a dry run, names) the folders this run emptied. gone holds the real paths this run
    removed, or would remove. A folder goes only when something in gone was inside it, it is a real folder, no
    symlink on the way to an item leads to it, and nothing else is in it: the user's own folders and links stay."""
    targets = set()
    for item in items(GROUPS):
        path = item.path
        while path.startswith(HOME + os.sep):
            if os.path.islink(path):
                targets.add(os.path.realpath(path))
            path = os.path.dirname(path)
    lines = []
    for group, rel in (("agents", ".agents/skills"), ("claude", ".claude/skills"), ("agents", ".agents")):
        folder = os.path.join(HOME, rel)
        real = os.path.realpath(folder)
        if group not in only or os.path.islink(folder) or not os.path.isdir(folder) or real in targets:
            continue
        if not any(os.path.dirname(g) == real for g in gone):
            continue
        try:
            if any(os.path.join(real, n) not in gone for n in os.listdir(folder)):
                continue
            if not dry:
                os.rmdir(folder)
        except OSError:
            continue
        gone.add(real)
        lines.append(f"  {'remove' if dry else 'removed'} the empty folder {tilde(folder)}")
    return lines


def why(e):
    """An OSError as one line, with the path it is about"""
    text = e.strerror or str(e)
    return f"{text}: {tilde(os.fsdecode(e.filename))}" if e.filename else text


# ---- the plan: what a run would do, worked out before anything is touched ----

def plan(action, only):
    """A list of steps: dicts with item, do (what to do), say (the line to print) and, for blocks, old and new (the
    bytes the plan was made from and the bytes to write).
    do is one of: none, skip, same, refuse, link, relink, unlink, write, delete."""
    steps, seen = [], {}
    for item in items(only):
        step = {"item": item, "do": "none", "say": ""}
        steps.append(step)
        real = item.real()
        if action == "enable" and item.skipped():
            step.update(do="skip", say=f"skipped: {tilde(item.needs)} does not exist")
            continue
        if real in seen:
            step.update(do="same", say=f"the same file as {tilde(seen[real].path)}: changed once")
            continue
        seen[real] = item
        state, note = state_of(item)
        if action == "disable" and state not in ("off", "blocked"):
            # --only must not reach into a group that was not named.
            other = next((o for o in items(GROUPS) if o.group not in only and o.real() == real), None)
            if other:
                step.update(say=f"left: also used by {tilde(other.path)}")
                continue
        if item.kind == "link":
            if action == "enable":
                problem = dir_problem(os.path.dirname(item.path)) if state == "off" else None
                if state == "blocked":
                    step.update(do="refuse", say=f"refused: {note}; it is left alone")
                elif problem:
                    step.update(do="refuse", say=f"refused: {problem}")
                elif state == "off":
                    step.update(do="link", say=f"link it to {tilde(SKILL)}")
                elif state == "outdated":
                    step.update(do="relink", say=f"point it to {tilde(SKILL)} (now {note})")
                else:
                    step.update(say="already on")
            else:
                if state == "blocked":
                    step.update(say=f"left alone: {note}")
                elif state == "off":
                    step.update(say="already off")
                else:
                    step.update(do="unlink", say="remove the link")
            continue
        if state == "blocked":
            step.update(do="refuse", say=f"refused: {note}; it is left untouched")
            continue
        data, _ = read_file(real)
        step["old"] = data
        if state == "on" if action == "enable" else state == "off":
            step.update(say=f"already {state}")
            continue
        # The write is a rename, which would go through all the same: a read-only file is the user saying hands off.
        if data is not None and not os.access(real, os.W_OK):
            step.update(do="refuse", say=f"refused: {tilde(item.path)} is read-only (you cannot write it); "
                                         "it is left untouched")
            continue
        if action == "enable":
            folder = os.path.dirname(real)
            problem = dir_problem(folder)
            if problem:
                step.update(do="refuse", say=f"refused: {problem}")
                continue
            if not os.path.isdir(folder) and os.path.islink(item.path):
                step.update(do="refuse", say=f"refused: the folder {tilde(folder)} for it is missing")
                continue
            say = {"off": "add the block" if data is not None else "create the file with the block",
                   "outdated": "replace the block (its text differs)"}[state]
            step.update(do="write", say=say, new=with_block(data or b""))
        else:
            new = without_block(data)
            # A file reached through a symlink is emptied, not deleted: deleting it would leave the link dangling.
            linked = any(os.path.islink(i.path) for i in items(GROUPS) if i.kind == "block" and i.real() == real)
            if new or linked:
                step.update(do="write", say="remove the block" + (" (the file is left empty)" if not new else ""),
                            new=new)
            else:
                step.update(do="delete", say="remove the block; the file is then empty and is deleted", new=None)
    return steps


def apply(step, backup):
    """Carries out one step; returns the line to print, or raises OSError"""
    item, do, real = step["item"], step["do"], step["item"].real()
    if do in ("link", "relink"):
        problem = make_dirs(os.path.dirname(item.path))
        if problem:
            raise OSError(0, problem)
        if do == "link":
            try:
                os.symlink(SKILL, real)
            except FileExistsError:
                # Another run made it at the same moment: fine when it is the same link.
                if link_state(item)[0] != "on":
                    raise
        else:
            tmp = real + ".caelestia4-tmp"
            if os.path.lexists(tmp):
                os.unlink(tmp)
            os.symlink(SKILL, tmp)
            os.replace(tmp, real)
        return f"linked to {tilde(SKILL)}"
    if do == "unlink":
        os.unlink(real)
        return "link removed"
    if do in ("write", "delete"):
        # The plan is minutes or moments old; what another program wrote since must not be lost.
        now, problem = read_file(real)
        if problem or now != step["old"]:
            if not problem and now == step["new"]:
                return "already done (by another run)"
            raise OSError(0, "the file changed while this ran; run it again")
    if do == "write":
        problem = make_dirs(os.path.dirname(real))
        if problem:
            raise OSError(0, problem)
        backup.keep(real)
        write_file(real, step["new"])
        return step["say"].replace("add ", "added ").replace("create ", "created ").replace(
            "replace ", "replaced ").replace("remove ", "removed ")
    if do == "delete":
        backup.keep(real)
        os.unlink(real)
        return "block removed; the file was then empty and was deleted"
    return step["say"]


def run(action, only, dry):
    undo = f"{tilde(os.path.join(SCRIPTS, 'agent-setup.py'))} disable"
    if action == "enable" and not os.path.isfile(os.path.join(SKILL, "SKILL.md")):
        print(f"Refused: the skill is not installed at {tilde(SKILL)}. Update caelestia_4 first, then run this again.")
        return 1
    steps = plan(action, only)
    changing = [s for s in steps if s["do"] not in ("none", "skip", "same", "refuse")]
    refused = [s for s in steps if s["do"] == "refuse"]
    print(f"agent-setup {action}: what will change" + (" (dry run: nothing is changed)" if dry else ""))
    for s in steps:
        print(f"  {s['item'].name}: {s['say']}")
    if not changing:
        print("  nothing to change")
    if action == "disable" and dry:
        for line in tidy({s["item"].real() for s in changing if s["do"] in ("unlink", "delete")}, only, True):
            print(line)
    failed = len(refused)
    if dry:
        if action == "enable":
            print(f"Undo (after a real run): {undo}")
        return 1 if failed else 0
    backup = Backup()
    if changing:
        print("Done:")
    gone = set()
    for s in changing:
        real = s["item"].real()
        try:
            print(f"  {s['item'].name}: {apply(s, backup)}")
            if s["do"] in ("unlink", "delete"):
                gone.add(real)
        except OSError as e:
            failed += 1
            print(f"  {s['item'].name}: FAILED: {why(e)}")
    if action == "disable":
        for line in tidy(gone, only, False):
            print(line)
    if backup.done:
        print(f"Copies of the files as they were: {tilde(backup.dir)}")
    if failed:
        print(f"{failed} item(s) refused or failed; the others were handled.")
    if action == "enable":
        print(f"Undo: {undo}")
    return 1 if failed else 0


def status(only):
    states, seen = [], {}
    print("agent-setup status:")
    for item in items(only):
        state, note = state_of(item)
        real = item.real()
        if real in seen:
            note = f"the same file as {tilde(seen[real].path)}" + (f"; {note}" if note else "")
        seen.setdefault(real, item)
        if item.skipped() and state == "off":
            # Not counted: enable leaves this one out too.
            print(f"  off       {item.name} ({tilde(item.needs)} does not exist: enable skips it)")
            continue
        states.append(state)
        print(f"  {state:<9} {item.name}" + (f" ({note})" if note else ""))
    if states and all(s == "on" for s in states):
        overall = "on"
    elif any(s in ("on", "outdated") for s in states):
        overall = "partly"
    else:
        overall = "off"
    print(f"overall: {overall}")
    script = tilde(os.path.join(SCRIPTS, "agent-setup.py"))
    if overall != "on":
        print(f"Turn on: {script} enable   (add --dry-run to see the changes first)")
    if overall != "off":
        print(f"Turn off: {script} disable")
    return 0


def only_arg(text):
    names = [n.strip() for n in text.split(",") if n.strip()]
    bad = [n for n in names if n not in GROUPS]
    if bad or not names:
        raise argparse.ArgumentTypeError(f"unknown group {', '.join(bad) or '(none)'}; choose from {', '.join(GROUPS)}")
    return tuple(g for g in GROUPS if g in names)


def main():
    doc = __doc__.split("\n\n")
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--only", type=only_arg, default=GROUPS, metavar="GROUPS",
                        help="comma-separated groups to limit this to: agents (~/.agents/skills/caelestia4 and "
                             "~/.agents/AGENTS.md), claude (~/.claude/skills/caelestia4 and ~/.claude/CLAUDE.md), "
                             "codex (~/.codex/AGENTS.md). Default: all three.")
    common.add_argument("--dry-run", action="store_true", help="print what would change and change nothing")
    raw = argparse.RawDescriptionHelpFormatter
    codes = "Exit codes: 0 done, 1 something was refused or failed (the rest was still done), 2 usage."
    ap = argparse.ArgumentParser(prog="agent-setup.py", formatter_class=raw, description="\n\n".join(doc[:-1]),
                                 epilog=codes + "\nEach command has its own --help.")
    sub = ap.add_subparsers(dest="command", metavar="status|enable|disable", required=True)
    sub.add_parser("status", parents=[common], formatter_class=raw, help="show what is on (changes nothing)",
                   description="Shows each item as on, off, outdated (the block text or the link target differs from "
                               "what enable\nwould write now; run enable to refresh it) or blocked (something that is "
                               "not this tool's is in the way,\nor the file has a damaged block), then one line "
                               "`overall: on|partly|off`.\nItems under a folder that does not exist (~/.claude, "
                               "~/.codex) are shown as off and not counted.\nChanges nothing; --dry-run is accepted "
                               "and means nothing here.",
                   epilog="Exit codes: always 0 (2 for a usage error).")
    sub.add_parser("enable", parents=[common], formatter_class=raw, help="link the skill and add the pointer block",
                   description="Links the installed skill folder (~/.config/quickshell/ii/agents/skills/caelestia4) "
                               "as\n~/.agents/skills/caelestia4 and, when ~/.claude exists, "
                               "~/.claude/skills/caelestia4; and adds or refreshes the\npointer block (between "
                               "`<!-- caelestia4:begin ... -->` and `<!-- caelestia4:end -->`) in "
                               "~/.agents/AGENTS.md\n(created when missing), ~/.claude/CLAUDE.md (when ~/.claude "
                               "exists) and ~/.codex/AGENTS.md (when ~/.codex exists).\nPrints what it will change "
                               "first, then does it, then prints the undo command. Running it again changes "
                               "nothing.\nNever replaces a path or folder it did not make; never touches a file with "
                               "a damaged block\nor a file you cannot write (read-only): such an item is refused, "
                               "the others are still done, and the\nexit code is 1 (under --dry-run too). Existing "
                               "files are copied to ~/.local/state/caelestia4/backup-<time>/\nbefore their first "
                               "change.",
                   epilog=codes + "\nUndo: agent-setup.py disable")
    sub.add_parser("disable", parents=[common], formatter_class=raw, help="take all of it away again",
                   description="Removes the pointer block (and the blank line added before it) from the files enable "
                               "edits, so each file is\nbyte for byte what it was; deletes a file that this leaves "
                               "empty; removes the skill links, only when they are\nthis tool's (they point into "
                               ".../quickshell/ii/agents/skills/caelestia4). Anything else is left alone.\n"
                               "Files are copied to ~/.local/state/caelestia4/backup-<time>/ first.\n\n"
                               "Two cases where the result is not exactly what was there before enable:\n"
                               "  - a file that enable created through a symlink (CLAUDE.md -> some other file) is "
                               "left empty, not deleted,\n    so the link does not dangle;\n"
                               "  - a file that was already there but empty before enable is deleted, not given back "
                               "empty.\n\n"
                               "Folders: ~/.agents/skills, ~/.claude/skills and ~/.agents are removed only when this "
                               "run took something out\nof them, they are real folders (not a symlink, not the target "
                               "of one) and they are left empty. A run that\nchanges nothing removes nothing.\n"
                               "With --only: a file or link that a group not named also uses (two paths, one real "
                               "file) is left alone,\nwith `left: also used by <the other path>`.\n"
                               "A file with a damaged block, or one you cannot write (read-only), is refused (exit 1, "
                               "under --dry-run\ntoo) and left untouched.",
                   epilog=codes)
    args = ap.parse_args()
    # A path that is not UTF-8 is printed as its own bytes instead of ending in a traceback.
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(errors="surrogateescape")
    try:
        if args.command == "status":
            return status(args.only)
        return run(args.command, args.only, args.dry_run)
    except (OSError, UnicodeError) as e:
        print(f"Refused: {why(e) if isinstance(e, OSError) else e}. Nothing more was changed.")
        return 1


if __name__ == "__main__":
    sys.exit(main())
