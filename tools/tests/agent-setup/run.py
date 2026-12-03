#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/agent-setup.py (the opt-in that links the caelestia4 skill and adds
a pointer block to the agents' instruction files).

  python3 -I tools/tests/agent-setup/run.py

Every case gets a fresh fake HOME in a temporary directory, with a stand-in skill folder where the installer would put
the real one. Checked: enable twice is byte-identical, disable gives back the original bytes (with and without a final
newline, CRLF, the user's own text around the block), a foreign skill folder is left alone, a CLAUDE.md that is a
symlink to AGENTS.md is edited once, a damaged block is refused, the backup, --dry-run, --only, the exit codes;
disable removes only folders it emptied itself (never the user's own or a symlink's target), a dry run and the real
run agree, a read-only file and a file shared with a group outside --only are left alone, a file that changes
between the plan and the write is not overwritten, a HOME behind a symlink, a path that is not UTF-8.
Nothing outside the temporary directory is read or written.
"""
import importlib.util
import os
import random
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
TOOL = REPO / "dots/.config/quickshell/ii/scripts/caelestia4/agent-setup.py"
BEGIN = b"<!-- caelestia4:begin (added by caelestia_4's agent-setup.py; remove with: agent-setup.py disable) -->"
END = b"<!-- caelestia4:end -->"
failures = []


def check(ok, what):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what)


def new_home(root, claude=False, codex=False, skill=True, config=".config"):
    home = Path(tempfile.mkdtemp(dir=root)) / "home"
    home.mkdir()
    if skill:
        folder = home / config / "quickshell/ii/agents/skills/caelestia4"
        folder.mkdir(parents=True)
        (folder / "SKILL.md").write_text("---\nname: caelestia4\ndescription: stand-in\n---\n")
    if claude:
        (home / ".claude").mkdir()
    if codex:
        (home / ".codex").mkdir()
    return home


def tool(home, *args, env_extra=None, cwd=None):
    """agent-setup.py with the fake HOME; returns (exit code, output)"""
    env = {"PATH": "/usr/bin:/bin", "HOME": str(home), "LC_ALL": "C", **(env_extra or {})}
    p = subprocess.run([sys.executable, "-I", str(TOOL), *args], env=env, capture_output=True, cwd=cwd)
    return p.returncode, (p.stdout + p.stderr).decode(errors="surrogateescape")


def load_tool(home):
    """The tool as a module that sees the fake HOME (it reads HOME once, when it is loaded)"""
    saved = {k: os.environ.get(k) for k in ("HOME", "XDG_CONFIG_HOME", "XDG_STATE_HOME")}
    os.environ["HOME"] = str(home)
    os.environ.pop("XDG_CONFIG_HOME", None)
    os.environ.pop("XDG_STATE_HOME", None)
    sys.dont_write_bytecode = True  # no __pycache__ beside the tool
    try:
        spec = importlib.util.spec_from_file_location("agent_setup", TOOL)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod
    finally:
        for k, v in saved.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v


def plan_lines(out):
    """The plan part of a run's output: from the heading up to 'Done:' or the end"""
    lines = out.splitlines()
    end = lines.index("Done:") if "Done:" in lines else len(lines)
    return [ln for ln in lines[1:end] if ln.startswith("  ")]


def folders_named(out, word):
    return sorted(ln.split("folder ", 1)[1] for ln in out.splitlines() if ln.startswith(f"  {word} the empty folder "))


def snapshot(home):
    """Everything under the fake HOME: kind, bytes or link target, mode. Two equal snapshots: nothing changed."""
    snap = {}
    for folder, dirs, files in os.walk(home):
        for name in dirs + files:
            p = Path(folder) / name
            st = p.lstat()
            rel = str(p.relative_to(home))
            if stat.S_ISLNK(st.st_mode):
                snap[rel] = ("link", os.readlink(p))
            elif stat.S_ISDIR(st.st_mode):
                snap[rel] = ("dir",)
            else:
                snap[rel] = ("file", p.read_bytes(), stat.S_IMODE(st.st_mode))
    return snap


def without_state(snap):
    """A snapshot with the backup copies left out (they are meant to appear)"""
    return {k: v for k, v in snap.items() if not k.startswith(".local")}


def backups(home, rel):
    """The bytes of every backup copy of the file at rel, oldest first"""
    return [p.read_bytes() for p in sorted((home / ".local/state/caelestia4").glob(f"backup-*/{rel}"),
                                           key=lambda p: p.stat().st_mtime_ns)]


root = Path(tempfile.mkdtemp(prefix="agent-setup-test-"))
try:
    print("== a home with no agent folders")
    home = new_home(root)
    skill = home / ".config/quickshell/ii/agents/skills/caelestia4"
    before = snapshot(home)
    code, out = tool(home, "status")
    check(code == 0 and "overall: off" in out, "status: off, exit 0")
    code, out = tool(home, "enable", "--dry-run")
    check(code == 0 and snapshot(home) == before, "enable --dry-run changes nothing")
    check("~/.agents/skills/caelestia4" in out and "~/.agents/AGENTS.md" in out, "the dry run names what it would change")
    code, out = tool(home, "enable")
    link, agents_md = home / ".agents/skills/caelestia4", home / ".agents/AGENTS.md"
    check(code == 0 and link.is_symlink() and os.readlink(link) == str(skill), "enable links the skill")
    data = agents_md.read_bytes() if agents_md.exists() else b""
    check(data.startswith(BEGIN + b"\n") and data.endswith(b"\n" + END + b"\n"), "a new AGENTS.md is just the block")
    check(all(s in data.decode() for s in ("caelestia_4", "~/.config/quickshell/ii/agents/skills/caelestia4/SKILL.md",
                                           "machine-map.py", "settings.py", "generated files")),
          "the block names the skill, machine-map.py, settings.py and the generated files")
    check(str(home) not in out and str(home) not in data.decode(), "the home path is printed and written as ~")
    last = out.strip().splitlines()[-1]
    check(last.startswith("Undo: ") and last.endswith("agent-setup.py disable"), "enable ends with the undo command")
    check(out.index("what will change") < out.index("Done:"), "enable says what it will change before it does it")
    check(not (home / ".claude").exists() and not (home / ".codex").exists(), "~/.claude and ~/.codex are not created")
    check(not (home / ".local/state/caelestia4").exists(), "no backup when no file existed before")
    code, out = tool(home, "status")
    check(code == 0 and "overall: on" in out, "status: on")
    once = snapshot(home)
    code, out = tool(home, "enable")
    check(code == 0 and snapshot(home) == once and "nothing to change" in out, "enable twice: byte-identical")
    code, out = tool(home, "disable", "--dry-run")
    check(code == 0 and snapshot(home) == once and "~/.agents" in out, "disable --dry-run changes nothing")
    code, out = tool(home, "disable")
    check(code == 0 and without_state(snapshot(home)) == before, "disable: the home is as it was (~/.agents gone)")
    code, out = tool(home, "disable")
    check(code == 0 and without_state(snapshot(home)) == before, "disable twice: nothing more happens")

    print("== existing files come back byte for byte")
    samples = {
        "final newline": b"# Mine\n\nMy own rules.\n",
        "no final newline": b"# Mine\n\nMy own rules.",
        "CRLF": b"# Mine\r\n\r\nMy own rules.\r\n",
        "CRLF, no final newline": b"# Mine\r\n\r\nMy own rules.",
        "blank lines at the end": b"text\n\n\n",
        "only a newline": b"\n",
        "not UTF-8, lone CR": b"caf\xe9\rtext \t",
    }
    for name, orig in samples.items():
        home = new_home(root, claude=True, codex=True)
        files = [home / ".agents/AGENTS.md", home / ".claude/CLAUDE.md", home / ".codex/AGENTS.md"]
        (home / ".agents").mkdir()
        for f in files:
            f.write_bytes(orig)
            f.chmod(0o600)
        before = snapshot(home)
        code, out = tool(home, "enable")
        nl = b"\r\n" if b"\r\n" in orig else b"\n"
        good = code == 0
        for f in files:
            data = f.read_bytes()
            blank = nl if orig.endswith(b"\n") else nl + nl
            good = good and data.startswith(orig + blank + BEGIN + nl) and data.count(BEGIN) == 1
            good = good and data[len(orig):].replace(b"\r\n", b"").count(b"\n") == (0 if nl == b"\r\n" else
                                                                                   data[len(orig):].count(b"\n"))
            good = good and stat.S_IMODE(f.stat().st_mode) == 0o600
        check(good, f"{name}: the block is appended after one blank line, in the file's line endings, mode kept")
        check((home / ".claude/skills/caelestia4").is_symlink(), f"{name}: ~/.claude gets the skill link too")
        check(all(backups(home, str(f.relative_to(home))) == [orig] for f in files), f"{name}: a backup of each file")
        once = snapshot(home)
        code2, out = tool(home, "enable")
        check(code2 == 0 and snapshot(home) == once, f"{name}: enable twice is byte-identical, no second backup")
        code, out = tool(home, "status")
        check("overall: on" in out, f"{name}: status on")
        code, out = tool(home, "disable")
        after = without_state(snapshot(home))
        want = dict(before)
        want.pop(".agents/skills", None)
        check(code == 0 and after == want, f"{name}: disable restores the original bytes and modes")

    print("== the user's own text around the block")
    home = new_home(root, claude=True)
    md = home / ".claude/CLAUDE.md"
    orig = b"# Mine\n\n- rule one\n"
    md.write_bytes(orig)
    tool(home, "enable")
    md.write_bytes(md.read_bytes() + b"\n## Added later\n- rule two\n")
    code, out = tool(home, "status")
    check("overall: on" in out, "text after the block: still on")
    code, out = tool(home, "enable")
    check(code == 0 and md.read_bytes().endswith(b"- rule two\n"), "text after the block: enable leaves it")
    code, out = tool(home, "disable")
    check(code == 0 and md.read_bytes() == orig + b"\n## Added later\n- rule two\n",
          "text after the block: disable removes only the block and its blank line")

    print("== an outdated block is replaced in place")
    home = new_home(root, codex=True)
    md = home / ".codex/AGENTS.md"
    md.write_bytes(b"top\r\n\r\n<!-- caelestia4:begin (an older wording) -->\r\nold text\r\n" + END + b"\r\nbottom")
    code, out = tool(home, "status", "--only", "codex")
    check(code == 0 and "outdated" in out and "overall: partly" in out, "status: outdated, partly")
    code, out = tool(home, "enable", "--only", "codex")
    data = md.read_bytes()
    check(code == 0 and data.startswith(b"top\r\n\r\n" + BEGIN + b"\r\n") and data.endswith(END + b"\r\nbottom")
          and b"old text" not in data and data.count(b"\n") == data.count(b"\r\n"),
          "the block is replaced where it stood, the rest and the line endings stay")
    check(not (home / ".agents").exists(), "--only codex leaves ~/.agents alone")
    code, out = tool(home, "disable", "--only", "codex")
    check(code == 0 and md.read_bytes() == b"top\r\nbottom", "disable removes it from the middle of a file")

    print("== a foreign skill folder")
    home = new_home(root, claude=True)
    foreign = home / ".agents/skills/caelestia4"
    foreign.mkdir(parents=True)
    (foreign / "SKILL.md").write_text("someone else's\n")
    elsewhere = home / "elsewhere"
    elsewhere.mkdir()
    (home / ".claude/skills").mkdir()
    os.symlink(elsewhere, home / ".claude/skills/caelestia4")
    code, out = tool(home, "enable")
    check(code == 1 and out.count("refused:") == 2, "enable refuses both and exits 1")
    check(foreign.is_dir() and not foreign.is_symlink() and (foreign / "SKILL.md").read_text() == "someone else's\n"
          and os.readlink(home / ".claude/skills/caelestia4") == str(elsewhere), "the folder and the link are untouched")
    check(BEGIN in (home / ".agents/AGENTS.md").read_bytes() and BEGIN in (home / ".claude/CLAUDE.md").read_bytes(),
          "the other items are still done")
    code, out = tool(home, "status")
    check(code == 0 and out.count("blocked") == 2 and "overall: partly" in out, "status: blocked, partly")
    code, out = tool(home, "disable")
    check(code == 0 and (foreign / "SKILL.md").exists() and (home / ".claude/skills/caelestia4").is_symlink()
          and not (home / ".agents/AGENTS.md").exists() and not (home / ".claude/CLAUDE.md").exists(),
          "disable leaves them alone and removes the rest")

    print("== CLAUDE.md is a symlink to AGENTS.md")
    home = new_home(root, claude=True)
    (home / ".agents").mkdir()
    orig = b"shared rules\n"
    (home / ".agents/AGENTS.md").write_bytes(orig)
    os.symlink("../.agents/AGENTS.md", home / ".claude/CLAUDE.md")
    code, out = tool(home, "enable")
    data = (home / ".agents/AGENTS.md").read_bytes()
    check(code == 0 and data.count(BEGIN) == 1 and data.count(END) == 1, "the shared file gets one block")
    check(os.readlink(home / ".claude/CLAUDE.md") == "../.agents/AGENTS.md", "the link is still the same link")
    check(len(backups(home, ".agents/AGENTS.md")) == 1 and not backups(home, ".claude/CLAUDE.md"), "one backup")
    code, out = tool(home, "status")
    check("overall: on" in out, "status: on")
    code, out = tool(home, "disable")
    check(code == 0 and (home / ".agents/AGENTS.md").read_bytes() == orig
          and os.readlink(home / ".claude/CLAUDE.md") == "../.agents/AGENTS.md", "disable: original bytes, link kept")
    # Only the link is edited (--only claude): the write goes through it and the target is what is replaced.
    code, out = tool(home, "enable", "--only", "claude")
    check(code == 0 and BEGIN in (home / ".agents/AGENTS.md").read_bytes()
          and (home / ".claude/CLAUDE.md").is_symlink(), "edited through the link: the target changes, the link stays")
    with_blk = (home / ".agents/AGENTS.md").read_bytes()
    code, out = tool(home, "disable", "--only", "claude")
    check(code == 0 and (home / ".agents/AGENTS.md").read_bytes() == with_blk
          and "left: also used by ~/.agents/AGENTS.md" in out,
          "disable --only claude leaves the shared file alone: the agents group uses it too")
    code, out = tool(home, "disable", "--only", "agents,claude")
    check(code == 0 and (home / ".agents/AGENTS.md").read_bytes() == orig, "with both groups named it is removed")
    (home / ".agents/AGENTS.md").write_bytes(b"")
    tool(home, "enable")
    code, out = tool(home, "disable")
    check(code == 0 and (home / ".agents/AGENTS.md").read_bytes() == b"" and (home / ".claude/CLAUDE.md").is_symlink(),
          "a file reached through a link is left empty, not deleted (no dangling link)")

    print("== a damaged block is refused")
    for name, text in {
        "begin with no end": b"mine\n\n" + BEGIN + b"\nhalf a block\n",
        "two blocks": BEGIN + b"\na\n" + END + b"\n" + BEGIN + b"\nb\n" + END + b"\n",
        "end before begin": END + b"\n" + BEGIN + b"\n",
    }.items():
        home = new_home(root, codex=True)
        (home / ".codex/AGENTS.md").write_bytes(text)
        code, out = tool(home, "enable")
        check(code == 1 and (home / ".codex/AGENTS.md").read_bytes() == text and "refused" in out,
              f"{name}: enable refuses, file untouched, exit 1")
        check((home / ".agents/skills/caelestia4").is_symlink() and (home / ".agents/AGENTS.md").exists(),
              f"{name}: the other items are still done")
        code, out = tool(home, "status")
        check(code == 0 and "blocked" in out and "overall: partly" in out, f"{name}: status blocked")
        code, out = tool(home, "disable")
        check(code == 1 and (home / ".codex/AGENTS.md").read_bytes() == text and not (home / ".agents").exists(),
              f"{name}: disable refuses it too and removes the rest")
        check(not backups(home, ".codex/AGENTS.md"), f"{name}: no backup of a file that was not changed")

    print("== --only, usage, a missing skill")
    home = new_home(root, claude=True, codex=True)
    code, out = tool(home, "enable", "--only", "claude,codex")
    check(code == 0 and not (home / ".agents").exists() and (home / ".claude/skills/caelestia4").is_symlink()
          and (home / ".claude/CLAUDE.md").exists() and (home / ".codex/AGENTS.md").exists(), "--only claude,codex")
    code, out = tool(home, "status", "--only", "claude")
    check(code == 0 and "overall: on" in out and ".codex" not in out, "status --only claude")
    code, out = tool(home, "status")
    check(code == 0 and "overall: partly" in out, "status of everything: partly")
    code, out = tool(home, "disable", "--only", "codex")
    check(code == 0 and not (home / ".codex/AGENTS.md").exists() and (home / ".codex").is_dir()
          and (home / ".claude/CLAUDE.md").exists(), "disable --only codex: only that file, ~/.codex stays")
    code, out = tool(home, "disable")
    check(code == 0 and sorted(p.name for p in (home / ".claude").iterdir()) == [], "disable: ~/.claude is empty again")
    before = snapshot(home)
    for args in (["enable", "--only", "gemini"], [], ["remove"], ["enable", "extra"]):
        code, out = tool(home, *args)
        check(code == 2 and snapshot(home) == before, f"usage error exits 2: {' '.join(args) or '(no command)'}")
    for args in (["--help"], ["status", "--help"], ["enable", "--help"], ["disable", "--help"]):
        code, out = tool(home, *args)
        check(code == 0 and "--only" in out and "Exit codes" in out, f"{' '.join(args)} is complete")
    home = new_home(root, skill=False)
    before = snapshot(home)
    code, out = tool(home, "enable")
    check(code == 1 and snapshot(home) == before and "not installed" in out, "no installed skill: refused, exit 1")

    print("== XDG_CONFIG_HOME and XDG_STATE_HOME")
    home = new_home(root, config="cfg")
    (home / ".agents").mkdir()
    (home / ".agents/AGENTS.md").write_bytes(b"x\n")
    xdg = {"XDG_CONFIG_HOME": str(home / "cfg"), "XDG_STATE_HOME": str(home / "st")}
    code, out = tool(home, "enable", env_extra=xdg)
    check(code == 0 and os.readlink(home / ".agents/skills/caelestia4") == str(
        home / "cfg/quickshell/ii/agents/skills/caelestia4"), "the link goes to the skill under XDG_CONFIG_HOME")
    check(b"~/cfg/quickshell/ii/agents/skills/caelestia4/SKILL.md" in (home / ".agents/AGENTS.md").read_bytes(),
          "the block names that path")
    check([p.read_bytes() for p in (home / "st/caelestia4").glob("backup-*/.agents/AGENTS.md")] == [b"x\n"]
          and not (home / ".local").exists(), "the backup is under XDG_STATE_HOME")
    # Without the variables the link is still this tool's (it points into .../quickshell/ii/agents/skills/caelestia4),
    # but its target is not where the skill would be: outdated, and disable removes it.
    code, out = tool(home, "status")
    check(code == 0 and "outdated" in out, "a link of ours to another place: outdated")
    code, out = tool(home, "disable")
    check(code == 0 and not os.path.lexists(home / ".agents/skills") and (home / ".agents/AGENTS.md").read_bytes()
          == b"x\n", "disable removes a link of ours wherever it points")

    print("== disable removes only the folders it emptied itself")
    home = new_home(root, claude=True)
    (home / ".claude/skills").mkdir()
    (home / ".agents").mkdir()
    before = snapshot(home)
    code, out = tool(home, "disable", "--dry-run")
    check(code == 0 and "empty folder" not in out, "never enabled: the dry run names no folder")
    code, out = tool(home, "disable")
    check(code == 0 and snapshot(home) == before and "empty folder" not in out,
          "never enabled: the user's own empty ~/.claude/skills and ~/.agents stay")

    home = new_home(root, claude=True)
    (home / ".claude/skills").mkdir()
    (home / ".agents").mkdir()
    os.symlink("../.claude/skills", home / ".agents/skills")
    before = snapshot(home)
    code, out = tool(home, "enable")
    check(code == 0 and (home / ".claude/skills/caelestia4").is_symlink()
          and "overall: on" in tool(home, "status")[1],
          "~/.agents/skills is the user's link to ~/.claude/skills: one skill link, status on")
    code, dry = tool(home, "disable", "--dry-run")
    code, out = tool(home, "disable")
    check(code == 0 and without_state(snapshot(home)) == before and (home / ".agents/skills").is_dir(),
          "disable keeps the folder the user's link points to (no dangling link)")
    check(folders_named(dry, "remove") == folders_named(out, "removed") == [], "and the dry run said the same")
    tool(home, "enable")
    code, out = tool(home, "disable", "--only", "agents")
    check(code == 0 and (home / ".claude/skills/caelestia4").is_symlink()
          and "left: also used by ~/.claude/skills/caelestia4" in out and not (home / ".agents/AGENTS.md").exists(),
          "disable --only agents leaves the skill link that the claude group uses too")

    home = new_home(root, claude=True)
    (home / ".claude/skills/other").mkdir(parents=True)
    (home / ".agents").mkdir()
    (home / ".agents/notes.txt").write_text("mine\n")
    before = snapshot(home)
    tool(home, "enable")
    code, dry = tool(home, "disable", "--dry-run")
    code, out = tool(home, "disable")
    check(code == 0 and without_state(snapshot(home)) == before,
          "folders with the user's own things in them: the home is as it was")
    check(folders_named(dry, "remove") == folders_named(out, "removed") == ["~/.agents/skills"],
          "only ~/.agents/skills goes, and the dry run named exactly that")

    home = new_home(root, claude=True)
    tool(home, "enable")
    code, dry = tool(home, "disable", "--dry-run")
    code, out = tool(home, "disable")
    check(folders_named(dry, "remove") == folders_named(out, "removed")
          == ["~/.agents", "~/.agents/skills", "~/.claude/skills"],
          "a home where enable made every folder: the dry run and the real run name the same three")

    print("== something that is not a folder where a folder has to be")
    for name, make in {
        "~/.agents/skills is a file": lambda h: ((h / ".agents").mkdir(), (h / ".agents/skills").write_text("hi\n")),
        "~/.agents is a file": lambda h: (h / ".agents").write_text("hi\n"),
        "~/.agents/skills is a dangling link": lambda h: ((h / ".agents").mkdir(),
                                                           os.symlink("nowhere", h / ".agents/skills")),
    }.items():
        home = new_home(root)
        make(home)
        before = snapshot(home)
        code_dry, dry = tool(home, "enable", "--dry-run")
        check(code_dry == 1 and "refused:" in dry and "is not a folder" in dry and snapshot(home) == before,
              f"{name}: the dry run refuses it, exit 1")
        code, out = tool(home, "enable")
        check(code == 1 and plan_lines(out) == plan_lines(dry) and "FAILED" not in out,
              f"{name}: the real run has the same plan and exit code")
        check({k: v for k, v in snapshot(home).items() if k in before} == before, f"{name}: it is left as it was")

    print("== a read-only file is refused")
    if os.geteuid() == 0:
        print("  (skipped: root can write anything)")
    else:
        home = new_home(root, claude=True)
        md = home / ".claude/CLAUDE.md"
        md.write_bytes(b"mine\n")
        md.chmod(0o444)
        for args in (["enable", "--dry-run"], ["enable"]):
            code, out = tool(home, *args)
            check(code == 1 and md.read_bytes() == b"mine\n" and "~/.claude/CLAUDE.md is read-only" in out
                  and not backups(home, ".claude/CLAUDE.md"), f"{' '.join(args)}: refused, exit 1, file untouched")
        check((home / ".agents/AGENTS.md").exists(), "the other items are still done")
        md.chmod(0o644)
        tool(home, "enable")
        md.chmod(0o444)
        with_blk = md.read_bytes()
        for args in (["disable", "--dry-run"], ["disable"]):
            code, out = tool(home, *args)
            check(code == 1 and md.read_bytes() == with_blk and "is read-only" in out,
                  f"{' '.join(args)}: refused, exit 1, file untouched")
        code, out = tool(home, "status")
        check(code == 0, "status still works")

    print("== the file changes between the plan and the write")
    home = new_home(root)
    (home / ".agents").mkdir()
    md = home / ".agents/AGENTS.md"
    md.write_bytes(b"v1\n")
    m = load_tool(home)
    step = [s for s in m.plan("enable", ("agents",)) if s["do"] == "write"][0]
    md.write_bytes(b"v1\nwritten by another program after the plan\n")
    try:
        m.apply(step, m.Backup())
        said = ""
    except OSError as e:
        said = e.strerror
    check(md.read_bytes() == b"v1\nwritten by another program after the plan\n" and "changed while this ran" in said,
          "enable: the other program's line is kept and the item fails with 'run it again'")
    check(not (home / ".local").exists(), "and no backup was made of it")
    tool(home, "enable")
    step = [s for s in m.plan("disable", ("agents",)) if s["do"] == "write"][0]
    md.write_bytes(md.read_bytes() + b"more\n")
    try:
        m.apply(step, m.Backup())
        said = ""
    except OSError as e:
        said = e.strerror
    check(md.read_bytes().endswith(b"more\n") and "changed while this ran" in said, "disable: the same")

    print("== two runs at the same moment")
    home = new_home(root)
    m = load_tool(home)
    steps = [s for s in m.plan("enable", ("agents",)) if s["do"] in ("link", "write")]
    code, out = tool(home, "enable")  # the other run gets there first
    once = snapshot(home)
    try:
        said = [m.apply(s, m.Backup()) for s in steps]
    except OSError as e:
        said = [f"FAILED {e}"]
    check(code == 0 and len(said) == 2 and not any("FAILED" in x for x in said) and snapshot(home) == once,
          "a run whose plan was overtaken by another enable finds the work done and does not fail")
    home = new_home(root)
    runs = [subprocess.Popen([sys.executable, "-I", str(TOOL), "enable"], stdout=subprocess.DEVNULL,
                             env={"PATH": "/usr/bin:/bin", "HOME": str(home)}) for _ in range(4)]
    codes = [r.wait() for r in runs]
    check(codes == [0] * 4 and "overall: on" in tool(home, "status")[1], "four enable runs at once: all exit 0, on")

    print("== HOME behind a symlink")
    home = new_home(root)
    (home / ".agents").mkdir()
    (home / ".agents/AGENTS.md").write_bytes(b"x\n")
    via = home.parent / "hl"
    os.symlink(home, via)
    code, out = tool(via, "enable")
    made = sorted(str(p.relative_to(home / ".local/state/caelestia4")).split("/", 1)[1]
                  for p in (home / ".local/state/caelestia4").glob("backup-*/**/*") if p.is_file())
    check(code == 0 and made == [".agents/AGENTS.md"], "the backup copy is at its path relative to the home folder")
    check(str(root) not in out, "and no real path is printed")
    code, out = tool(via, "disable")
    check(code == 0 and (home / ".agents/AGENTS.md").read_bytes() == b"x\n"
          and not (home / ".agents/skills").exists(),
          "disable works through the link too")

    print("== a config path that is not UTF-8")
    odd = os.fsdecode(os.fsencode(str(root)) + b"/odd\xff")
    try:
        os.makedirs(os.path.join(odd, "quickshell/ii/agents/skills/caelestia4"))
        usable = True
    except OSError:
        usable = False
        print("  (skipped: this file system takes no such name)")
    if usable:
        Path(odd, "quickshell/ii/agents/skills/caelestia4/SKILL.md").write_text("stand-in\n")
        home = new_home(root, skill=False)
        code, out = tool(home, "enable", env_extra={"XDG_CONFIG_HOME": odd})
        data = (home / ".agents/AGENTS.md").read_bytes() if (home / ".agents/AGENTS.md").exists() else b""
        check(code == 0 and "Traceback" not in out
              and b"/odd\xff/quickshell/ii/agents/skills/caelestia4/SKILL.md" in data,
              "enable works and the block holds the path's own bytes")
        code, out = tool(home, "status", env_extra={"XDG_CONFIG_HOME": odd})
        check(code == 0 and "overall: on" in out and "Traceback" not in out, "status: on")
        code, out = tool(home, "disable", env_extra={"XDG_CONFIG_HOME": odd})
        check(code == 0 and not (home / ".agents").exists(), "disable removes it again")

    print("== a relative XDG value is ignored")
    home = new_home(root)
    (home / "cfg/quickshell/ii/agents/skills/caelestia4").mkdir(parents=True)
    rel = {"XDG_CONFIG_HOME": "cfg", "XDG_STATE_HOME": "st"}
    (home / ".agents").mkdir()
    (home / ".agents/AGENTS.md").write_bytes(b"x\n")
    code, out = tool(home, "enable", env_extra=rel, cwd=home)
    check(code == 0 and os.readlink(home / ".agents/skills/caelestia4")
          == str(home / ".config/quickshell/ii/agents/skills/caelestia4") and not (home / "st").exists()
          and backups(home, ".agents/AGENTS.md") == [b"x\n"], "the link and the backup use the defaults under HOME")
    code, out = tool(home, "status", env_extra=rel, cwd="/")
    check(code == 0 and "overall: on" in out, "status from another folder: on")

    print("== the backup folder cannot be made")
    if os.geteuid() == 0:
        print("  (skipped: root can write anything)")
    else:
        home = new_home(root)
        (home / ".agents").mkdir()
        (home / ".agents/AGENTS.md").write_bytes(b"x\n")
        (home / ".local/state").mkdir(parents=True)
        (home / ".local/state").chmod(0o555)
        code, out = tool(home, "enable")
        (home / ".local/state").chmod(0o755)
        check(code == 1 and (home / ".agents/AGENTS.md").read_bytes() == b"x\n", "the file is not changed, exit 1")
        check("Copies of the files" not in out, "no line about copies when none was made")
        check(any("FAILED" in ln and "~/.local/state/caelestia4" in ln for ln in out.splitlines()),
              "the failure names the path that could not be made")

    print("== the two cases where disable is not an exact undo (stated in disable --help)")
    home = new_home(root, claude=True, codex=True)
    (home / "dot").mkdir()
    os.symlink("../dot/CLAUDE.md", home / ".claude/CLAUDE.md")
    (home / ".codex/AGENTS.md").write_bytes(b"")
    tool(home, "enable", "--only", "claude,codex")
    code, out = tool(home, "disable", "--only", "claude,codex")
    check(code == 0 and (home / "dot/CLAUDE.md").read_bytes() == b"" and (home / ".claude/CLAUDE.md").is_symlink(),
          "a file enable made through a symlink is left empty")
    check(not (home / ".codex/AGENTS.md").exists() and (home / ".codex").is_dir(),
          "a file that was empty before enable is deleted")
    code, out = tool(home, "disable", "--help")
    flat = " ".join(out.split())
    check("left empty, not deleted" in flat and "empty before enable is deleted" in flat
          and "left: also used by" in flat and "read-only" in flat and "removes nothing" in flat,
          "disable --help states both, the folder rule, --only with a shared file, read-only files")

    print("== add and remove are exact inverses")
    mod = load_tool(new_home(root))
    rng = random.Random(4)
    pieces = [b"a", b" ", b"\n", b"\r\n", b"\r", b"\t", b"# h", b"\xff", b"<!-- x -->", b"\n\n"]
    wrong = 0
    for _ in range(3000):
        text = b"".join(rng.choice(pieces) for _ in range(rng.randint(1, 8)))
        added = mod.with_block(text)
        if mod.without_block(added) != text or mod.with_block(added) != added:
            wrong += 1
    check(wrong == 0, "3000 random files: removing the block gives the file back, adding twice adds once")
finally:
    shutil.rmtree(root, ignore_errors=True)

if failures:
    print(f"agent-setup tests: {len(failures)} FAILED")
    for f in failures:
        print(f"  {f}")
    sys.exit(1)
print("agent-setup tests: OK")
