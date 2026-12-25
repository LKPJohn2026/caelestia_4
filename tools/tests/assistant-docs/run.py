#!/usr/bin/env python3
"""caelestia4: checks that the docs of the assistant's Phase 3 features say what the code does.

  python3 -I tools/tests/assistant-docs/run.py [--root REPO]

docs/agents.md ("The agent backend (ACP)"), docs/install.md, docs/feature-comparison.md and the skill's
references/hyprland.md and shell.md describe the usage meter, the key binds, the terminal hand-off, the hand-offs from
outside, dictation, computer use and the panic key. A doc that drifts from the code tells the user (or an agent
reading the skill) something that is not so, so this reads both and compares:
1. agents.md has the Phase 3 subsections, in the ACP section, before "What this does and doesn't protect", which
   names the new limits.
2. Key binds: the five combos in the docs' tables (agents.md, hyprland.md) and the feature table are the ones
   keybinds.lua binds to the four globals; the panic combo also runs agent-panic.py, and the docs say so; no doc tells
   anyone to write custom/keybinds.lua for them.
3. IPC: the `assistant` IpcHandler's functions are exactly the ones agents.md and shell.md name.
4. Every option table (`| Option (`ai.X`) | Default |`) gives the default that E4Defaults.js (generated from
   Config.qml) has, and lists the keys of that block that matter.
5. The Bash ask rules listed are acp.js's HANDS_BASH_ASK, in its order.
6. Every line the new subsections quote ("…") is in the shell's code, and every bold name (**…**) that is not a list
   label is a Nexus row title or a string of the code.
7. The numbers the text gives are the code's: the crash report's stack, log tail and journal lines, the crash
   notifications kept and for how long, the 60 s second press, the 3 s panic repeat, the 75 % and 90 % levels, the
   6-character match.
8. install.md lists voxtype-bin as optional, and no install script or package installs it.
9. feature-comparison.md has a row for each Phase 3 feature.
Reads files only (with --root, another copy of the repo: the break-checks use that).
"""
import json
import re
import sys
from pathlib import Path
import os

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
REFS = II / "agents/skills/caelestia4/references"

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
        return ""


def flat(text):
    return re.sub(r"\s+", " ", text)


def part(text, heading):
    """The text under a heading line (exact), up to the next heading of the same or a higher level."""
    level = len(heading) - len(heading.lstrip("#"))
    lines = text.splitlines()
    try:
        start = lines.index(heading)
    except ValueError:
        return ""
    out = []
    for line in lines[start + 1:]:
        m = re.match(r"^(#+) ", line)
        if m and len(m.group(1)) <= level:
            break
        out.append(line)
    return "\n".join(out)


KEY_NAMES = {"super": "Super", "ctrl": "Ctrl", "shift": "Shift", "alt": "Alt", "escape": "Esc", "esc": "Esc"}
ORDER = ["Super", "Ctrl", "Alt", "Shift"]


def combo(text):
    """'SUPER + CTRL + SHIFT + A' or 'Super+Ctrl+Shift+A' -> a canonical 'Super+Ctrl+Shift+A'."""
    keys = [k.strip() for k in text.split("+") if k.strip()]
    names = [KEY_NAMES.get(k.lower(), k.upper() if len(k) == 1 else k) for k in keys]
    mods = sorted((n for n in names if n in ORDER), key=ORDER.index)
    rest = [n for n in names if n not in ORDER]
    return "+".join(mods + rest)


def table_rows(text):
    return [[c.strip() for c in line.strip().strip("|").split("|")] for line in text.splitlines()
            if line.startswith("|") and not re.match(r"^\|[-| ]+\|$", line)]


# ---- 0. the helpers ----
check(combo("SUPER + CTRL + SHIFT + A") == "Super+Ctrl+Shift+A" == combo("Super+Shift+Ctrl+A"),
      "a combo is the same however it is written")
check(combo("SUPER + SHIFT + Escape") == "Super+Shift+Esc", "Escape is Esc")
check(part("# a\n## b\nx\n### c\ny\n## d\nz", "## b") == "x\n### c\ny", "a part ends at the next heading of its level")
check(part("## b\nx", "## missing") == "", "a missing heading has no part")

doc = read(REPO / "docs/agents.md")
install = read(REPO / "docs/install.md")
features = read(REPO / "docs/feature-comparison.md")
hypr_md = read(REFS / "hyprland.md")
shell_md = read(REFS / "shell.md")
keybinds = read(REPO / "dots/.config/hypr/hyprland/keybinds.lua")
bridge = read(II / "modules/caelestia/KeybindBridge.qml")
acp_js = read(II / "services/acp/acp.js")
present_js = read(II / "services/acp/present.js")
client = read(II / "services/acp/AcpClient.qml")
crash_py = read(II / "scripts/caelestia4/crash-report.py")
crash_watch = read(II / "services/CrashWatch.qml")
panic_py = read(II / "scripts/caelestia4/agent-panic.py")
for name, text in (("docs/agents.md", doc), ("docs/install.md", install), ("docs/feature-comparison.md", features),
                   ("references/hyprland.md", hypr_md), ("references/shell.md", shell_md), ("keybinds.lua", keybinds),
                   ("KeybindBridge.qml", bridge), ("acp.js", acp_js), ("present.js", present_js),
                   ("AcpClient.qml", client), ("crash-report.py", crash_py), ("CrashWatch.qml", crash_watch),
                   ("agent-panic.py", panic_py)):
    check(text != "", f"{name} is there")

# ---- 1. the subsections ----
acp = part(doc, "## The agent backend (ACP)")
SUBS = ["Usage and limits", "Key binds", "Continue in a terminal", "Hand-offs", "Dictation", "Computer use",
        "The panic key"]
heads = re.findall(r"^### (.+)$", acp, re.M)
for sub in SUBS:
    check(sub in heads, f"agents.md's ACP section has ### {sub}")
if all(s in heads for s in SUBS) and "What this does and doesn't protect" in heads:
    where = [heads.index(s) for s in SUBS]
    check(where == sorted(where) and max(where) < heads.index("What this does and doesn't protect"),
          "the subsections come in order, before What this does and doesn't protect")
protect = flat(part(acp, "### What this does and doesn't protect"))
for word in ("allowManagedPermissionRulesOnly", "speed bump", "breach", "panic key", "terminal", "Dictation"):
    check(word in protect, f"What this does and doesn't protect names {word!r}")
new_text = "\n".join(part(acp, "### " + s) for s in SUBS)

# ---- 2. key binds ----
GLOBALS = {"assistantAgent": "agent", "assistantTerminal": "terminal", "assistantDictate": "dictation",
           "assistantSelection": "selected", "agentPanic": "panic"}
lua_lines = flat(keybinds)
bound = {}
for name in GLOBALS:
    found = re.findall(r'hl\.bind\("([^"]+)",\s*hl\.dsp\.global\("quickshell:' + name + r'"\)', lua_lines)
    check(len(found) == 1, f"keybinds.lua binds quickshell:{name} once")
    if found:
        bound[name] = combo(found[0])
panic_exec = re.findall(r'hl\.bind\("([^"]+)",\s*hl\.dsp\.exec_cmd\("[^"]*"\s*\.\.\s*qsScripts\s*\.\.\s*'
                        r'"/caelestia4/agent-panic\.py"\)', lua_lines)
check(len(panic_exec) == 1 and combo(panic_exec[0]) == bound.get("agentPanic"),
      "the panic combo also runs agent-panic.py")
for where, text in (("agents.md", part(acp, "### Key binds")), ("hyprland.md", hypr_md)):
    rows = {combo(r[0]): r[1].lower() for r in table_rows(text) if re.match(r"^Super\+", r[0])}
    check(set(rows) == set(bound.values()), f"{where}'s table has exactly the bound combos ({sorted(rows)})")
    for name, keys in bound.items():
        check(GLOBALS[name] in rows.get(keys, ""), f"{where}: {keys} is said to be the {GLOBALS[name]} bind")
    check("agent-panic.py" in text, f"{where} says the panic key runs agent-panic.py")
    check("custom/keybinds.lua" in text and re.search(r"(never writes|Never unbind)[^.]*custom/keybinds\.lua|"
          r"not in `custom/keybinds\.lua`", flat(text)) is not None,
          f"{where} says the binds are not written to custom/keybinds.lua")
row = next((r for r in table_rows(features) if r[0] == "Assistant: key binds"), None)
check(row is not None and set(combo(k) for k in re.findall(r"Super\+[A-Za-z+]+", row[2])) == set(bound.values()),
      "feature-comparison's key binds row names the bound combos")

# ---- 3. IPC ----
handler = re.search(r'IpcHandler\s*\{\s*target:\s*"assistant"(.*?)\n    \}', bridge, re.S)
functions = sorted(re.findall(r"function (\w+)\(", handler.group(1))) if handler else []
check(functions == ["agent", "panic", "reviews"], f"the assistant IPC target has agent, panic and reviews ({functions})")
binds_part = flat(part(acp, "### Key binds"))
named = sorted(set(re.findall(r"`(?:qs -c ii ipc call )?assistant (\w+)`", binds_part)))
check(named == functions, f"agents.md names the IPC functions there are ({named})")
shell_part = flat(shell_md[shell_md.find("The `assistant` target"):][:800])
check(sorted(set(re.findall(r"`(\w+)` (?:opens|stops)", shell_part))) == functions
      and "three functions only" in shell_part, "shell.md names exactly the assistant target's functions")

# ---- 4. option tables ----
defaults_src = read(II / "modules/caelestia/nexus/registry/E4Defaults.js")
body = defaults_src[defaults_src.find("{"):defaults_src.rfind("}") + 1]
try:
    defaults = json.loads(body)
except ValueError:
    defaults = {}
check(bool(defaults), "E4Defaults.js reads as JSON")


def shown(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, list):
        return ", ".join(str(v) for v in value) if value else "none"
    if isinstance(value, str):
        return f"`{value}`"
    return str(value)


tables = re.findall(r"^\| Option \(`(ai\.[a-z.]+)`\) \| Default \|.*\n\|[-| ]+\|\n((?:\|.*\n)+)", new_text, re.M)
check(sorted(t[0] for t in tables) == ["ai.acp", "ai.dictation", "ai.handoff"],
      f"agents.md has option tables for ai.acp, ai.handoff and ai.dictation ({[t[0] for t in tables]})")
for block, rows_text in tables:
    keys = []
    for r in table_rows(rows_text):
        key = r[0].strip("`")
        keys.append(key)
        full = f"{block}.{key}"
        check(full in defaults, f"{full} is an option")
        if full in defaults:
            check(r[1] == shown(defaults[full]),
                  f"{full}'s default is {shown(defaults[full])} as the doc says ({r[1]})")
    want = sorted(k[len(block) + 1:] for k in defaults if k.startswith(block + ".") and "." not in k[len(block) + 1:])
    if block == "ai.acp":
        # The ACP options of Phase 2 are under Switching and Limits; these are Phase 3's
        want = [k for k in want if k in ("computerUse", "handsServers", "panicStopsYdotool", "barIndicator",
                                         "terminalHandoff")]
    check(sorted(keys) == want, f"the {block} table lists {want} ({sorted(keys)})")
usage_part = flat(part(acp, "### Usage and limits"))
for key, title in (("ai.acp.usage.showLimits", "Show usage limits"), ("ai.acp.usage.showCost", "Show the cost")):
    check(defaults.get(key) is True and f"**{title}**" in usage_part and "(both on)" in usage_part,
          f"{key} is on, as Usage and limits says")
block_apps = defaults.get("ai.handoff.blockApps", [])
check(bool(block_apps) and f"({', '.join(block_apps)})" in flat(part(acp, "### Hand-offs")),
      "Hand-offs lists the apps without the button as Config does")
agent = (defaults.get("ai.acp.agents") or [{}])[0]
check(f"`{agent.get('terminal')}`" in flat(part(acp, "### Continue in a terminal")),
      f"the terminal command given is the default entry's ({agent.get('terminal')})")

# ---- 5. the ask rules ----
ask = re.search(r"const HANDS_BASH_ASK = \[(.*?)\];", acp_js, re.S)
ask_rules = re.findall(r'"(Bash\([^"]*\))"', ask.group(1)) if ask else []
doc_rules = re.findall(r"`(Bash\([^`]*\))`", part(acp, "### Computer use"))
check(len(ask_rules) == 15 and doc_rules == ask_rules,
      f"Computer use lists acp.js's {len(ask_rules)} ask rules in order ({len(doc_rules)} listed)")

# ---- 6. quoted lines and bold names ----
code = "\n".join(read(p) for p in sorted(II.rglob("*")) if p.suffix in (".qml", ".js", ".py") and p.is_file())
registry = "\n".join(read(p) for p in sorted((II / "modules/caelestia/nexus/registry").glob("Reg*.qml")))
titles = set(re.findall(r'title: Tr\.mark\("((?:[^"\\]|\\.)*)"\)', registry))


def in_code(phrase):
    # As written, or as a JSON or JS string literal escapes it
    return phrase in code or json.dumps(phrase)[1:-1] in code


quotes = re.findall(r'"([^"\n]{3,200})"', flat(new_text))
check(len(quotes) >= 20, f"the subsections quote the interface ({len(quotes)} quotes)")
for q in sorted(set(quotes)):
    check(in_code(q), f"the quoted {q!r} is in the code")
bolds = re.findall(r"\*\*([^*]+)\*\*(:?)", new_text)
for name, colon in sorted(set(bolds)):
    if colon:
        continue  # a list item's label, not a name in the interface
    ok = in_code(name) or any(t == name or t.startswith(name + " (") for t in titles)
    check(ok, f"**{name}** is a Nexus row or a string of the code")

# ---- 7. numbers ----


def const(text, name):
    m = re.search(rf"^{name} = (\d+)$", text, re.M)
    return int(m.group(1)) if m else None


handoffs = flat(part(acp, "### Hand-offs"))
journal = re.search(r'"--journal-lines", type=int, default=(\d+)', crash_py)
check(const(crash_py, "STACK_LINES") is not None
      and f"first {const(crash_py, 'STACK_LINES')} lines of the stack trace" in handoffs
      and f"last {const(crash_py, 'LOG_TAIL_LINES')} log lines" in handoffs
      and journal is not None and f"last {journal.group(1)} journal lines" in handoffs,
      "the crash report's stack, log tail and journal lines are crash-report.py's")
check(re.search(r"Signal.*Crashed process ID.*Run ID.*Shell ID.*Config Path", crash_py) is not None
      and "(the signal, the process id, the run and shell ids, the config path)" in handoffs,
      "the instance lines named are the ones crash-report.py keeps")
open_max = re.search(r"readonly property int maxOpen: (\d+)", crash_watch)
life = re.search(r"property int noticeLifeMs: (\d+) \* 3600 \* 1000", crash_watch)
poll = defaults.get("ai.handoff.crashPollMin")
check(open_max is not None and life is not None and f"(at most {open_max.group(1)}, each for {life.group(1)} hours)"
      in handoffs and f"checks every {poll} minutes" in handoffs,
      "the crash notifications kept and the poll are CrashWatch's")
terminal = flat(part(acp, "### Continue in a terminal"))
check(len(re.findall(r"Date\.now\(\) - c\.at (?:<=|>) 60000", client)) == 2 and "within 60 seconds" in terminal
      and "within a minute" in terminal, "the second /terminal and /load are within 60 s, as AcpClient checks")
check("now - root.panicAt < 3000" in client and "within 3 seconds" in flat(part(acp, "### The panic key")),
      "a second panic within 3 s does nothing, as AcpClient checks")
check(re.search(r"worst >= 0\.9 \? \"high\" : \(worst >= 0\.75 \? \"warn\"", present_js) is not None
      and "at 75%" in usage_part and "at 90%" in usage_part, "the usage levels are present.js's 75 and 90 %")
match_min = re.search(r"^MIN_MATCH = (\d+)$", panic_py, re.M)
acp_table = next((t[1] for t in tables if t[0] == "ai.acp"), "")
check(match_min is not None and f"({match_min.group(1)} characters or more)" in acp_table,
      "the match text's minimum is agent-panic.py's")
dictation = flat(part(acp, "### Dictation"))
check("(60 seconds by default)" in dictation and "voxtype setup --download" in dictation
      and "systemctl --user enable --now voxtype" in dictation, "Dictation gives Voxtype's setup and its own limit")
for flag in ("--no-osd", "--no-auto-submit"):
    check(flag in read(II / "services/Dictation.qml"), f"Dictation.qml passes {flag}, as the doc says (no display)")

# ---- 8. install.md ----
optional = install.partition("Optional, enables the matching features:")[2].partition("\n### ")[0]
entry = flat(optional.partition("`voxtype-bin`")[2].partition("\n- ")[0])
check("(AUR, MIT" in entry and "142 MB" in entry and "voxtype setup --download" in entry
      and "agents.md#dictation" in entry and "Neither `install.sh` nor the shell installs" in entry,
      "install.md lists voxtype-bin as optional: AUR, MIT, the model's size, never installed for you")
installers = [REPO / "install.sh", *sorted((REPO / "tools").glob("install*.sh")), *sorted((REPO / "sdata").rglob("*")),
              *sorted((REPO / "packaging").glob("*/PKGBUILD"))]
hits = [str(p.relative_to(REPO)) for p in installers if p.is_file() and "voxtype" in read(p).lower()]
check(not hits, f"no install script or package installs Voxtype ({hits})")

# ---- 9. feature-comparison.md ----
names = [r[0] for r in table_rows(features)]
for feature in ("Assistant: usage meter", "Assistant: key binds", "Assistant: continue a session in a terminal",
                "Assistant: hand-offs from notifications, crashes and the clipboard", "Assistant: dictation",
                "Assistant: computer use"):
    check(feature in names, f"feature-comparison.md has the row {feature!r}")

if failures:
    print(f"assistant-docs tests: {len(failures)} FAILED")
    for failure in failures:
        print(f"  - {failure}")
    sys.exit(1)
print("assistant-docs tests: OK")
