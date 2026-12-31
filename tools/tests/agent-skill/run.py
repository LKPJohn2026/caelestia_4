#!/usr/bin/env python3
"""caelestia4: checks the agent skill (dots/.config/quickshell/ii/agents/skills/caelestia4) and docs/agents.md.

  python3 -I tools/tests/agent-skill/run.py

The skill is text an agent follows, installed without the clone, so a wrong path or command in it sends the agent
somewhere that isn't there. Checked:
1. The Agent Skills format: SKILL.md starts with frontmatter; `name` is lower-case letters, digits and single hyphens,
   at most 64 characters, and is the folder's name; `description` is 1 to 1024 characters and a value every YAML
   parser reads as one plain string; no unknown field; the body is under 500 lines; the folder holds Markdown only
   and no symlink.
2. Every relative link and every `references/...` mention resolves, inside the skill's folder.
3. Every ~/.config/quickshell/ii/... path the skill names exists in the repo; one under scripts/, and any .py or .sh
   file, is executable. Every tools/ script named is in the repo. The three commands (settings.py, machine-map.py,
   agent-setup.py) exist, and they and each subcommand the skill and the doc name answer --help with exit 0.
4. Every c: and e4: settings id the skill names is in the Nexus registry (or, for an end-4 key that follows a
   Caelestia key, in its ignored.json).
7. What the text says the commands do is what they do (run with a made-up home folder): the options named as
   refused are refused with the Nexus page, the table of settings kept in both files, the phrases quoted from
   refusals, the fullscreen test, the folders disable removes, what machine-map.py says about the sudo tools.
5. No monitor data: tools/lint-monitors.sh passes, and its three all-files patterns (plus a bare WIDTHxHEIGHT) find
   nothing in the skill or the doc (the lint reads tracked files only, so a new file would slip past it). No home
   path and no mail address either.
6. docs/agents.md is in docs/README.md's index and under "Only when you run them" in docs/install.md; its links
   resolve; the block lines it quotes are the ones agent-setup.py writes (run with a made-up home folder).

Never touches the real home folder, the desktop or the network.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

REPO = Path(__file__).resolve().parents[3]
II = REPO / "dots/.config/quickshell/ii"
SKILL = II / "agents/skills/caelestia4"
SCRIPTS = II / "scripts/caelestia4"
REGISTRY = II / "modules/caelestia/nexus/registry"
DOC = REPO / "docs/agents.md"
INSTALLED = "~/.config/quickshell/ii"
COMMANDS = {
    "settings.py": ["list", "describe", "get", "set", "reset"],
    "machine-map.py": [],
    "agent-setup.py": ["status", "enable", "disable"],
}
GUIDES = ["settings.md", "hyprland.md", "theming.md", "shell.md", "troubleshooting.md", "safety.md"]
BEGIN = "<!-- caelestia4:begin (added by caelestia_4's agent-setup.py; remove with: agent-setup.py disable) -->"
END = "<!-- caelestia4:end -->"

failures = []


def check(cond, what):
    if cond:
        print(f"ok: {what}")
    else:
        failures.append(what)
        print(f"FAIL: {what}")


def read(path):
    try:
        return path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return None


def rel(path):
    return str(path.relative_to(REPO))


def plain_scalar_problem(value):
    """Why a YAML parser would not read `key: value` as one plain string; None when it would."""
    if not value:
        return "it is empty"
    if value[0] in "-?:,[]{}#&*!|>'\"%@`":
        return f"it starts with {value[0]!r}"
    if ": " in value or value.endswith(":"):
        return "it holds a colon followed by a space, or ends with a colon"
    if " #" in value or "\t#" in value:
        return "it holds ' #', which starts a comment"
    return None


def symlinks_under(folder):
    found = []
    for top, dirs, files in os.walk(folder):
        found += [os.path.relpath(os.path.join(top, n), folder) for n in dirs + files
                  if os.path.islink(os.path.join(top, n))]
    return sorted(found)


def copy_tree(source, dest):
    """None when copied; the reason otherwise, so a failure is a check line and not a traceback."""
    try:
        shutil.copytree(source, dest, symlinks=True)
    except (OSError, shutil.Error) as error:
        return str(error)[:200]
    return None


def path_problem(root, sub):
    """What is wrong with an installed path the text names; None when nothing is."""
    target = Path(root) / sub
    if not target.exists():
        return "is missing"
    # The text tells the agent to run these directly
    if target.is_file() and (sub.startswith("scripts/") or target.suffix in (".py", ".sh")) \
            and not os.access(target, os.X_OK):
        return "is not executable"
    return None


# ---- 0. the checks themselves ----
for bad_value in ("a desktop: it is small", "ends with a colon:", "a value #x cut here", "- a list item", "?x", ":x",
                  ",x", "]x", "}x", "#x", "&x", "*x", "!x", "%x", "@x", "`x", ">x", "|x", "'x", '"x', "[x", "{x", ""):
    check(plain_scalar_problem(bad_value) is not None, f"a description {bad_value!r} is refused")
for good_value in ("A desktop. Use it before a change - shell settings, the bar (and panels).", "a:b c#d"):
    check(plain_scalar_problem(good_value) is None, f"a description {good_value!r} is accepted")
with tempfile.TemporaryDirectory() as tmp:
    os.makedirs(tmp + "/skill/references")
    os.makedirs(tmp + "/out")
    Path(tmp + "/skill/SKILL.md").write_text("x\n")
    check(symlinks_under(tmp + "/skill") == [], "a folder with no symlink has none")
    os.symlink(tmp + "/out", tmp + "/skill/references/extra")
    os.symlink("/nonexistent", tmp + "/skill/dangling")
    os.symlink("SKILL.md", tmp + "/skill/other.md")
    check(symlinks_under(tmp + "/skill") == ["dangling", "other.md", "references/extra"],
          "a symlinked folder, a dangling link and a linked file are all found")
    check(copy_tree(tmp + "/skill", tmp + "/copy") is None and os.path.islink(tmp + "/copy/dangling"),
          "copying a folder with a dangling link does not fail")
    check(isinstance(copy_tree(tmp + "/missing", tmp + "/copy2"), str)
          and isinstance(copy_tree(tmp + "/skill", tmp + "/copy"), str), "a copy that fails gives its reason")
    os.makedirs(tmp + "/ii/scripts/colors")
    os.makedirs(tmp + "/ii/modules/utils")
    for name, mode in (("scripts/colors/run.sh", 0o644), ("modules/utils/scheme.py", 0o644),
                       ("modules/utils/ok.py", 0o755), ("modules/utils/data.json", 0o644)):
        Path(tmp + "/ii/" + name).write_text("x\n")
        os.chmod(tmp + "/ii/" + name, mode)
    check(path_problem(tmp + "/ii", "scripts/colors/run.sh") == "is not executable", "a script without the x bit fails")
    check(path_problem(tmp + "/ii", "modules/utils/scheme.py") == "is not executable",
          "a .py outside scripts/ without the x bit fails")
    check(path_problem(tmp + "/ii", "modules/utils/ok.py") is None, "an executable .py passes")
    check(path_problem(tmp + "/ii", "modules/utils/data.json") is None and path_problem(tmp + "/ii", "modules") is None,
          "a data file and a folder need no x bit")
    check(path_problem(tmp + "/ii", "scripts/gone.py") == "is missing"
          and path_problem(tmp + "/ii", "modules/gone") == "is missing", "a missing path fails")


# ---- 1. format ----
skill_text = read(SKILL / "SKILL.md")
check(skill_text is not None, f"{rel(SKILL)}/SKILL.md exists")
skill_text = skill_text or ""
front = re.match(r"---\n(.*?)\n---\n(.*)\Z", skill_text, re.S)
check(front is not None, "SKILL.md starts with frontmatter between two --- lines")
fields, body = {}, skill_text
if front:
    body = front.group(2)
    for line in front.group(1).splitlines():
        # One `key: value` per line is all this skill uses; anything else (a folded or nested value) would need a
        # YAML parser to check, so it is refused here
        pair = re.fullmatch(r"([A-Za-z-]+):[ \t]+(\S.*)", line)
        check(pair is not None, f"frontmatter line is `key: value`: {line[:50]!r}")
        if pair:
            check(pair.group(1) not in fields, f"frontmatter field {pair.group(1)} appears once")
            fields[pair.group(1)] = pair.group(2).strip()
allowed = {"name", "description", "license", "compatibility", "metadata", "allowed-tools"}
check(set(fields) <= allowed, f"frontmatter has only the spec's fields (extra: {sorted(set(fields) - allowed)})")
name = fields.get("name", "")
check(re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name) is not None and len(name) <= 64,
      f"name is lower-case letters, digits and single hyphens, at most 64 characters: {name!r}")
check(name == SKILL.name, f"name is the folder's name ({SKILL.name})")
description = fields.get("description", "")
check(1 <= len(description) <= 1024, f"description is 1 to 1024 characters ({len(description)})")
for field, value in sorted(fields.items()):
    problem = plain_scalar_problem(value)
    check(problem is None, f"{field} is a plain YAML value" + ("" if problem is None else f": {problem}"))
check(len(fields.get("compatibility", "")) <= 500, "compatibility is at most 500 characters")
check(len(body.splitlines()) < 500, f"SKILL.md's body is under 500 lines ({len(body.splitlines())})")

# A link is not looked into by the checks below, and leads nowhere once the skill is installed alone
links = symlinks_under(SKILL) if SKILL.is_dir() else []
check(not links, f"the skill holds no symlink (found: {links})")
md_files = sorted(p for p in SKILL.rglob("*.md") if p.is_file() and not p.is_symlink()) if SKILL.is_dir() else []
others = sorted(rel(p) for p in SKILL.rglob("*") if p.is_file() and p.suffix != ".md") if SKILL.is_dir() else []
check(not others, f"the skill is Markdown only (also there: {others})")
for guide in GUIDES:
    check((SKILL / "references" / guide).is_file(), f"references/{guide} exists")
    check(f"references/{guide}" in skill_text, f"SKILL.md points to references/{guide}")
texts = {p: read(p) or "" for p in md_files}
for path, text in texts.items():
    check(len(text.splitlines()) < 500, f"{path.name} is under 500 lines")

# ---- 2. links ----
LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)\)")


def link_targets(text):
    for target in LINK.findall(text):
        if re.match(r"[a-z][a-z0-9+.-]*:", target) or target.startswith("#"):
            continue
        yield target


for path, text in texts.items():
    for target in sorted(set(link_targets(text))):
        dest = (path.parent / target.split("#")[0]).resolve()
        # The skill is installed alone: a link out of its folder would lead nowhere there
        inside = dest == SKILL.resolve() or SKILL.resolve() in dest.parents
        check(dest.exists() and inside, f"{path.name}: link {target} resolves inside the skill")
    for mention in sorted(set(re.findall(r"references/[A-Za-z0-9._/-]+", text))):
        mention = mention.rstrip("./")
        check((SKILL / mention).exists(), f"{path.name}: {mention} exists")

# ---- 3. installed paths and commands ----
PATH_RE = re.compile(re.escape(INSTALLED) + r"(/[A-Za-z0-9._@/-]*)?")
named = set()
for path, text in texts.items():
    for found in PATH_RE.finditer(text):
        named.add((found.group(1) or "").strip("/").rstrip("."))
for sub in sorted(named - {""}):
    problem = path_problem(II, sub)
    check(problem is None, f"the skill names {INSTALLED}/{sub}: in the repo, executable when it is a script"
          + ("" if problem is None else f" ({rel(II)}/{sub} {problem})"))

doc_text = read(DOC) or ""
every_text = "\n".join(texts.values())
for tool in sorted(set(re.findall(r"(?<![A-Za-z0-9_./-])tools/[A-Za-z0-9._/-]+\.(?:sh|py)\b", every_text + doc_text))):
    check((REPO / tool).is_file(), f"{tool} is in the repo")
help_env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "LC_ALL": "C"}


def answers_help(script, args):
    try:
        done = subprocess.run([sys.executable, "-I", str(script), *args, "--help"], capture_output=True, text=True,
                              timeout=30, env={**help_env, "HOME": fake_home, "XDG_CONFIG_HOME": fake_home + "/.config",
                                               "XDG_STATE_HOME": fake_home + "/.local/state"})
    except (OSError, subprocess.TimeoutExpired) as error:
        return False, str(error)
    return done.returncode == 0 and bool(done.stdout.strip()), (done.stderr or done.stdout).strip()[-200:]


with tempfile.TemporaryDirectory() as tmp:
    fake_home = tmp + "/home"
    os.makedirs(fake_home + "/.config")
    for command, subcommands in COMMANDS.items():
        script = SCRIPTS / command
        check(f"scripts/caelestia4/{command}" in named, f"the skill names {INSTALLED}/scripts/caelestia4/{command}")
        check(command in doc_text, f"docs/agents.md describes {command}")
        if not script.is_file():
            check(False, f"{rel(SCRIPTS)}/{command} is missing")
            continue
        good, why = answers_help(script, [])
        check(good, f"{command} --help exits 0 with text" + ("" if good else f" ({why})"))
        for subcommand in subcommands:
            check(re.search(rf"{re.escape(command)}\s+(\S+\|)*{subcommand}\b|\$S {subcommand}\b", every_text + doc_text)
                  is not None, f"{command} {subcommand} is documented")
            good, why = answers_help(script, [subcommand])
            check(good, f"{command} {subcommand} --help exits 0 with text" + ("" if good else f" ({why})"))

    # ---- 6b. the block the doc quotes is the block agent-setup.py writes ----
    check(BEGIN in doc_text and END in doc_text, "docs/agents.md quotes the block's begin and end lines")
    setup = SCRIPTS / "agent-setup.py"
    if setup.is_file() and SKILL.is_dir():
        # An installed copy in the made-up home, since the tool links to the installed skill
        installed = Path(fake_home) / ".config/quickshell/ii"
        for source, dest in ((SKILL, installed / "agents/skills/caelestia4"), (SCRIPTS, installed / "scripts/caelestia4")):
            failed = copy_tree(source, dest)
            check(failed is None, f"{rel(source)} copies into the made-up home" + ("" if failed is None else f": {failed}"))
        os.makedirs(fake_home + "/.claude")
        env = {**help_env, "HOME": fake_home, "XDG_CONFIG_HOME": fake_home + "/.config",
               "XDG_STATE_HOME": fake_home + "/.local/state"}

        def setup_run(*args):
            try:
                done = subprocess.run([sys.executable, "-I", str(installed / "scripts/caelestia4/agent-setup.py"), *args],
                                      capture_output=True, text=True, timeout=30, env=env)
            except (OSError, subprocess.TimeoutExpired) as error:
                return 1, str(error)
            return done.returncode, done.stdout + done.stderr

        setup_run("enable")
        written = read(Path(fake_home) / ".agents/AGENTS.md") or ""
        lines = written.splitlines()
        check(BEGIN in lines and END in lines, "agent-setup.py enable writes the begin and end lines the doc quotes")
        block = written[written.find(BEGIN):written.find(END)] if BEGIN in written and END in written else ""
        for word in ("agents/skills/caelestia4", "machine-map.py", "settings.py"):
            check(word in block, f"the block points to {word}")
        check((Path(fake_home) / ".agents/skills/caelestia4/SKILL.md").is_file(),
              "~/.agents/skills/caelestia4 leads to the skill")

        # ---- 7a. what disable removes is what the doc and install.md say ----
        code, out = setup_run("disable")
        removed = sorted(re.findall(r"removed the empty folder (\S+)", out))
        check(code == 0 and removed == ["~/.agents", "~/.agents/skills", "~/.claude/skills"],
              f"disable removes the three folders it emptied ({removed})")
        off = doc_text.partition("## Turning it off")[2].partition("\n## ")[0]
        entry = (read(REPO / "docs/install.md") or "").partition("agent-setup.py enable`")[2].partition("\n- ")[0]
        for folder in removed:
            check(f"`{folder}`" in off, f"docs/agents.md, Turning it off, names {folder}")
            check(f"`{folder}`" in entry, f"docs/install.md's entry names {folder}")
        check(re.search(r"^rmdir .*~/\.claude/skills", off, re.M) is not None, "the by-hand undo removes ~/.claude/skills")
        check("nothing else" not in entry, "docs/install.md does not say disable removes nothing else")
        copies = sorted((Path(fake_home) / ".local/state/caelestia4").glob("backup-*"))
        check("Copies of the files as they were" in out and len(copies) == 1 and copies[0].is_dir(),
              "disable makes a backup folder, and it is kept")
        for text_name, part in (("docs/agents.md, Turning it off,", off), ("docs/install.md's entry", entry)):
            check(re.search(r"`disable`[^.]*\b(copies|backup)", part) is not None and "kept" in part,
                  f"{text_name} says disable makes a backup and the folders are kept")

    # ---- 7b. settings.py does what the skill and the doc say ----
    settings_home = tmp + "/settings-home"
    os.makedirs(settings_home + "/.config/illogical-impulse")
    Path(settings_home + "/.config/illogical-impulse/config.json").write_text("{}\n")
    settings_md = texts.get(SKILL / "references/settings.md", "")

    def settings_run(*args):
        try:
            done = subprocess.run([sys.executable, "-I", str(SCRIPTS / "settings.py"), *args], capture_output=True,
                                  text=True, timeout=30, env={**help_env, "HOME": settings_home})
        except (OSError, subprocess.TimeoutExpired) as error:
            return 1, str(error)
        return done.returncode, (done.stdout + done.stderr).strip()

    PAGE = "Change it in Nexus (Super+I), page "
    for option in ("e4:lock.useHyprlock", "e4:caelestia.idle.lockMinutes", "e4:caelestia.idle.lockBeforeSleep",
                   "e4:caelestia.games.keepAwake", "e4:caelestia.session.holdToConfirm",
                   "e4:battery.automaticSuspend", "e4:battery.suspend", "e4:audio.protection.enable"):
        for verb in (("set", option, "1", "--dry-run"), ("reset", option, "--dry-run")):
            code, out = settings_run(*verb)
            check(code == 1 and "it is protected" in out and PAGE in out, f"settings.py {verb[0]} {option} is refused "
                  f"with the Nexus page ({out[-80:]!r})")
    for where, text in (("SKILL.md", skill_text), ("settings.md", settings_md),
                        ("shell.md", texts.get(SKILL / "references/shell.md", "")),
                        ("safety.md", texts.get(SKILL / "references/safety.md", "")), ("docs/agents.md", doc_text)):
        for prefix in ("`e4:lock.*`", "`e4:caelestia.idle.*`"):
            check(prefix in text, f"{where} names {prefix} as refused")
        check(re.search(r"suspend on low\s+battery", text) is not None and re.search(r"volume\s+protection", text)
              is not None, f"{where} names suspend on low battery and volume protection")
        check(re.search(r"(user's|yours) to\s+change in\s+Nexus|user\s+changes\s+them\s+in\s+Nexus", text) is not None,
              f"{where} says they are the user's to change in Nexus")
    for where, text in (("settings.md", settings_md), ("docs/agents.md", doc_text)):
        for key in ("caelestia.idle", "caelestia.games", "caelestia.session", "battery.automaticSuspend", "battery.suspend", "audio.protection"):
            check(f"`{key}`" in text, f"{where} lists {key} among the protected keys")
        check("`lock.security`" not in text, f"{where} does not give lock.security as the protected part of lock")
    check("options are protected in `settings.py`" not in every_text, "no guide calls c:lock or c:general.idle protected")
    for option in ("c:lock.enabled", "c:general.idle.timeouts"):
        code, out = settings_run("set", option, "1", "--dry-run")
        check(code == 1 and "is not offered as a setting" in out and PAGE not in out, f"{option} is not an option here")

    rows = re.findall(r"^\| `(c:[^`]+)`([^|]*)\| `(e4:[^`]+)` \|$", settings_md, re.M)
    check(len(rows) == 5, f"settings.md's table of settings kept in both files has five rows ({len(rows)})")
    for c_id, note, e4_id in rows:
        for verb in (("set", e4_id, "x", "--dry-run"), ("get", e4_id), ("describe", e4_id)):
            code, out = settings_run(*verb)
            check(code == 1 and f"so use that id" in out and c_id in out and PAGE not in out,
                  f"settings.py {verb[0]} {e4_id} is refused and names {c_id}, with no page")
        code, out = settings_run("describe", c_id)
        can = re.search(r"^\s*can set:\s+(yes|no)", out, re.M)
        check(code == 0 and can is not None and (can.group(1) == "no") == ("Nexus only" in note),
              f"settings.md is right about whether {c_id} can be set here ({can.group(1) if can else out[-80:]})")

    source = read(SCRIPTS / "settings.py") or ""
    phrases = re.findall(r'^    "[A-Za-z]+": "(applies [^"]+)",$', source, re.M)
    check(len(phrases) == 5, f"settings.py has five 'applies' phrases ({len(phrases)})")
    flat = re.sub(r"\s+", " ", settings_md)
    for phrase in phrases:
        check(f'"{phrase}"' in flat, f"settings.md quotes {phrase!r}")
    check(f'"{PAGE}ROUTE."' in flat, "settings.md quotes the Nexus page line as settings.py prints it")
    check("refuses with exit 1 and the line" not in settings_md, "settings.md does not give every refusal the page line")
    quoted = {
        "is not a setting of its own": ("set", "e4:time.format", "x"),
        "is not offered as a setting": ("set", "c:lock.enabled", "x"),
        "unknown id": ("set", "c:no.such.option", "x"),
        "Search with: settings.py list TEXT": ("set", "c:zzzzqqqq", "x"),
        "its type (font) can only be edited in Nexus": ("set", "c:appearance.font.mono.family", "x"),
        "shown by": ("describe", "c:services.maxVolume"),
        "can set": ("describe", "c:services.maxVolume"),
    }
    for phrase, args in quoted.items():
        code, out = settings_run(*args)
        check(phrase in flat and phrase in out, f"settings.md's {phrase!r} is what settings.py {args[0]} prints")
    code, out = settings_run("set", "c:services.maxVolume", "1", "--dry-run")
    check(code == 1 and PAGE in out and "`c:services.maxVolume`" in settings_md,
          "an option shown by another row is refused with the page, as settings.md says")
    code, out = settings_run("set", "x:services.maxVolumePercent", "1")
    check(code == 1 and PAGE in out, "an x: id is refused with the page")
    for bad_args in (("set", "c:bar.persistent", "maybe"), ("set", "c:services.clockFormat", "Nope")):
        code, out = settings_run(*bad_args)
        check(code == 1 and PAGE not in out, f"a value that fails a check is refused with no page ({bad_args[1]})")
    Path(settings_home + "/.config/illogical-impulse/config.json").write_text("{broken\n")
    code, out = settings_run("get", "e4:battery.low")
    check(code == 1 and "is not valid JSON" in out and "fix the file first" in out and "is not valid JSON" in flat
          and "fix the file first" in flat, "a broken settings file gives the line settings.md quotes")
    os.remove(settings_home + "/.config/illogical-impulse/config.json")
    code, out = settings_run("set", "e4:battery.low", "15")
    check(code == 1 and "config.json is missing" in out and "config.json` does not exist yet" in settings_md,
          "an e4 option with no config.json is refused, as settings.md says")
    code, out = settings_run("set", "c:bar.persistent", "--dry-run", "--", "false")
    check(code == 0 and "nothing written" in out and "--dry-run -- " in settings_md,
          "--dry-run goes before --, as settings.md says")

    # ---- 7c. the fullscreen test counts real fullscreen only ----
    shell_md = texts.get(SKILL / "references/shell.md", "")
    tests = re.findall(r"hyprctl -j clients \| jq '([^']+)'", shell_md)
    check(tests == ["[.[] | select(.fullscreen == 2)] | length"], f"shell.md's restart rule tests fullscreen == 2 ({tests})")
    check(".fullscreen !=" not in every_text and re.search(r"maximised window does not", every_text) is not None,
          "the skill says a maximised window does not block a restart")
    if shutil.which("jq") and tests:
        for clients, count in (('[{"fullscreen":1},{"fullscreen":0}]', "0"), ('[{"fullscreen":2},{"fullscreen":1}]', "1"),
                               ("[]", "0")):
            done = subprocess.run(["jq", tests[0]], input=clients, capture_output=True, text=True, timeout=30)
            check(done.stdout.strip() == count, f"the jq test prints {count} for {clients}")
    else:
        print("skip: the jq test is not run (jq is missing)")

    # ---- 7d. machine-map.py and the sudo and keyring tools ----
    empty_bin = tmp + "/bin"
    os.makedirs(empty_bin)
    try:
        done = subprocess.run([sys.executable, "-I", str(SCRIPTS / "machine-map.py")], capture_output=True, text=True,
                              timeout=120, env={"PATH": empty_bin, "HOME": settings_home, "LC_ALL": "C"})
        map_code, map_out = done.returncode, done.stdout
    except (OSError, subprocess.TimeoutExpired) as error:
        map_code, map_out = 1, str(error)
    check(map_code == 0 and "## Do not" in map_out, "machine-map.py prints its map in a made-up home")
    check("sudoers.d" not in map_out and "sudoers.d" not in every_text + doc_text,
          "neither the map nor the text names a sudoers file")
    safety_md = re.sub(r"\s+", " ", texts.get(SKILL / "references/safety.md", ""))
    check("passwordless-sudo-setup.sh enable/disable" in map_out and "Do not turn on passwordless sudo" in map_out
          and "`tools/passwordless-sudo-setup.sh enable` or `disable`" in safety_md and "Never turn it on" in safety_md
          and "`/usr/local/lib/caelestia4/passwordless-sudo`" in safety_md,
          "the map and safety.md forbid passwordless sudo: its setup tool, turning it on, its helper")
    check("fans-full-setup.sh enable/try/disable" in map_out and "`tools/fans-full-setup.sh enable`, `try` or `disable`" in safety_md
          and all("gpu-turn free`" in x and "/run/caelestia4-fans.sock" in x for x in (map_out, safety_md)),
          "the map and safety.md forbid the fans' setup tool and socket, and taking the graphics card's turn")
    for tool in ("update-sudo-rule.sh", "keyring-switch.sh"):
        check(f"`tools/{tool} status`" in map_out and f"`tools/{tool} status` only reads" in safety_md,
              f"the map and safety.md both allow tools/{tool} status")
    check("update-sudo-rule.sh enable/disable" in map_out and "`tools/update-sudo-rule.sh enable` or `disable`" in safety_md
          and "keyring-switch.sh set/prepare/finish" in map_out
          and "`tools/keyring-switch.sh set`, `prepare` or `finish`" in safety_md,
          "the map and safety.md forbid the same subcommands")
    check("not loaded" in (read(SCRIPTS / "machine-map.py") or "") and "not loaded" in shell_md and "not loaded" in doc_text,
          "shell.md and the doc say the map also lists units that are not loaded")
    check("user name never appears" not in doc_text and "no home path, user name" not in doc_text
          and "`/home/<user>`" in doc_text, "the doc does not claim the account name is removed everywhere")

# ---- 4. settings ids ----
registry = "\n".join(read(p) or "" for p in sorted(REGISTRY.glob("Reg*.qml")))
ignored = read(REGISTRY / "ignored.json") or ""
ID = r"(?<![A-Za-z0-9_])((?:c|e4):[A-Za-z_][A-Za-z0-9_.]*[A-Za-z0-9_])(\.\*|\.\.\.)?"
for setting, rest in sorted(set(re.findall(ID, every_text + doc_text))):
    if setting in ("c:", "e4:") or rest == "...":
        continue
    if rest:
        # `e4:lock.*`: some id is under it, or ignored.json has the same pattern
        known = f'"{setting}.' in registry or f'"{setting}.*":' in ignored
        check(known, f"{setting}.* covers an id the Nexus registry knows")
        continue
    # An end-4 key that follows a Caelestia key has no row of its own: ignored.json names it, with the key it follows
    known = f'"{setting}"' in registry or f'"{setting}":' in ignored
    check(known, f"{setting} is an id the Nexus registry knows")

# ---- 5. no monitor data, home path or mail address ----
B = r"(^|[^A-Za-z0-9_])"
CONN = r"(e?DP|DPI|DisplayPort|HDMI(-[A-D])?|DVI(-[ADI])?|VGA|LVDS|DSI|Virtual|HEADLESS|Writeback|USB|Unknown)"
NV = r"($|[^A-Za-z0-9_.]|\.($|[^0-9]))"
MONITOR = {
    "a connector name": B + "(" + CONN + "-[0-9]+|(eDP|HDMI)[0-9]+|--output\\s+" + CONN + "[0-9]+)" + NV,
    "a monitor description": B + "desc" + ":[A-Za-z0-9]",
    "a mode": B + "[0-9]{3,5}x[0-9]{3,5}($|[^A-Za-z0-9_])",
    "a home path": "/" + "home/[A-Za-z0-9_]",
    "a mail address": r"[A-Za-z0-9._+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}",
}
for path, text in {**texts, DOC: doc_text}.items():
    hits = [f"{what} (line {number})" for number, line in enumerate(text.splitlines(), 1)
            for what, pattern in MONITOR.items() if re.search(pattern, line)]
    check(not hits, f"{path.name} holds no monitor data, home path or mail address" + (f": {hits}" if hits else ""))

if shutil.which("git") and shutil.which("bash"):
    lint = subprocess.run(["bash", str(REPO / "tools/lint-monitors.sh")], capture_output=True, text=True, timeout=300)
    check(lint.returncode == 0, "tools/lint-monitors.sh passes" + ("" if lint.returncode == 0 else f": {lint.stdout[-400:]}"))
elif os.environ.get("CI") == "true":
    check(False, "git and bash are needed for tools/lint-monitors.sh")
else:
    print("skip: tools/lint-monitors.sh (git or bash is missing)")

# ---- 6. the doc ----
check(bool(doc_text), "docs/agents.md exists")
index = read(REPO / "docs/README.md") or ""
check(re.search(r"^- \[agents\.md\]\(agents\.md\): \S", index, re.M) is not None, "docs/README.md's index has agents.md")
install = read(REPO / "docs/install.md") or ""
section = install.partition("### Only when you run them")[2].partition("\n## ")[0]
check("agent-setup.py enable" in section and "agent-setup.py disable" in section and "agents.md" in section,
      'docs/install.md lists agent-setup.py, with its undo, under "Only when you run them"')


def anchors(text):
    # GitHub's heading anchors: lower case, punctuation dropped, spaces to hyphens
    return {re.sub(r"[^a-z0-9 _-]", "", h.strip().lower()).replace(" ", "-")
            for h in re.findall(r"^#+[ \t]+(.+)$", text, re.M)}


for target in sorted(set(link_targets(doc_text))):
    file_part, _, anchor = target.partition("#")
    dest = (DOC.parent / file_part).resolve()
    check(dest.exists(), f"docs/agents.md: link {file_part} resolves")
    if anchor and dest.is_file():
        check(anchor in anchors(read(dest) or ""), f"docs/agents.md: {file_part} has the heading #{anchor}")
for sub in sorted({(m.group(1) or "").strip("/").rstrip(".") for m in PATH_RE.finditer(doc_text)} - {""}):
    problem = path_problem(II, sub)
    check(problem is None, f"docs/agents.md names {INSTALLED}/{sub}: in the repo, executable when it is a script"
          + ("" if problem is None else f" ({problem})"))

if failures:
    print(f"agent-skill tests: {len(failures)} FAILED")
    for failure in failures:
        print(f"  - {failure}")
    sys.exit(1)
print("agent-skill tests: OK")
