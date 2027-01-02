#!/usr/bin/env python3
"""caelestia4: what the repository says about itself is so, and the desktop speaks with one voice.

  python3 -I tools/tests/one-voice/run.py [--root REPO]

Each statement below went stale once because nothing compared it with its source. This reads both and compares:
1. Credit for end-4: the README doesn't say end-4's history is in this repo's git log (it isn't: the files were taken
   over, the commits were not). It links end-4's repository, its contributors and the revision in tools/end4-reviewed.
2. Licences: nothing says "or later" of end4-pC (its LICENSE file is GPL-3.0 and the project states nothing more). A
   NOTICE file at the top has a line for each origin with the revision the code names (tools/end4-reviewed, the
   plugin's GIT_REVISION, the CLI package's _commit, the end4pc header, PcWidgetsLoader.qml), a date and the licence,
   and says the files were modified. README and docs/feature-comparison.md name the same revisions,
   with the same dates.
3. The interface: no translated text names a parent project (end-4, Caelestia, end4-pC, illogical-impulse, their
   authors) where it should say what the thing is. Allowed: technical names one types or builds (caelestia_4,
   caelestia4-*, "Caelestia plugin", "Caelestia4 native module", the preset gallery's repository), the words one can
   search Nexus by, which are never shown and help people who know a parent, and About's based-on line. Every text is read through tools/i18n-missing.py, so none is left out. A label written
   without a translation is looked for too: it shows the same.
4. Docs: every relative link in a Markdown file leads to a file git has (one only on this computer is no target); the commit rule is not
   "Area: what changed" (the history is whole sentences); the bug form names the installer people run (install.sh);
   the undo of the packages doesn't remove by a name pattern, which also takes what was there before, and names the
   list the installer keeps; docs/feature-comparison.md doesn't say that Caelestia's library has no licence or that
   the pull requests which use it are open (merged in December 2026), and names the plugin's revision.
5. Nothing that reaches other people's systems describes one PC: the four comments of the greeter and session files,
   a graphics card's model, and the cache rule for one editor.
Reads files only (with --root, another copy of the repo: the break-checks use that).
"""
import json
import os
import re
import subprocess
import sys
import tempfile

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
if "--root" in sys.argv:
    ROOT = os.path.abspath(sys.argv[sys.argv.index("--root") + 1])
II = "dots/.config/quickshell/ii"
OWN = "tools/tests/one-voice/"  # this file names what it forbids
fails = 0


def ok(text):
    print(f"ok: {text}")


def bad(text, lines=()):
    global fails
    fails += 1
    print(f"FAIL: {text}")
    for line in list(lines)[:12]:
        print(f"    | {line[:200]}")
    if len(lines) > 12:
        print(f"    | ... and {len(lines) - 12} more")


def check(passed, text, lines=()):
    if passed:
        ok(text)
    else:
        bad(text, lines)


def read(path):
    try:
        with open(os.path.join(ROOT, path), encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def tracked(*options):
    """The repo's files: git's list, or every file when this copy has no .git (a tarball in the container)"""
    try:
        out = subprocess.run(["git", "-C", ROOT, "ls-files", *options, "-z"], capture_output=True, timeout=60)
        if out.returncode == 0 and out.stdout:
            return [p for p in out.stdout.decode("utf-8", "replace").split("\0") if p and os.path.isfile(os.path.join(ROOT, p))]
    except (OSError, subprocess.TimeoutExpired):
        pass
    found = []
    for folder, dirs, names in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d != ".git"]
        found += [os.path.relpath(os.path.join(folder, n), ROOT) for n in names]
    return found


FILES = sorted(tracked("-co", "--exclude-standard"))
PUBLISHED = tracked("-c")  # without the files git doesn't know yet, which nobody else has
OURS = [p for p in FILES if not p.startswith(("third_party/", OWN))]


def grep(pattern, paths, flags=0):
    """["path:line: text", ...] of the lines that match"""
    rx, hits = re.compile(pattern, flags), []
    for p in paths:
        if p.endswith((".png", ".webp", ".jpg", ".ttf", ".otf", ".qsb", ".gif", ".svg", ".mp3", ".wav", ".onnx")):
            continue
        for n, line in enumerate(read(p).splitlines(), 1):
            if rx.search(line):
                hits.append(f"{p}:{n}: {line.strip()}")
    return hits


def first(pattern, text, what):
    m = re.search(pattern, text, re.M)
    if not m:
        bad(f"{what}: not found, so nothing could be compared with it")
        return ""
    return m.group(1)


# ---------------------------------------------------------------- the sources the statements are compared with
end4_rev = read("tools/end4-reviewed").strip()
plugin_rev = first(r'^GIT_REVISION="([0-9a-f]{7,40})"', read("tools/build-caelestia-plugin.sh"), "GIT_REVISION in tools/build-caelestia-plugin.sh")
cli_rev = first(r"^_commit=([0-9a-f]{40})", read("packaging/caelestia4-cli/PKGBUILD"), "_commit in packaging/caelestia4-cli/PKGBUILD")
bar_rev = first(r"^// Ported from pctrade/end4-pC ([0-9a-f]{7,40}) ", read(f"{II}/modules/end4pc/End4PcState.qml"), "the end4pc header's revision")
widgets_rev = first(r"pctrade/end4-pC ([0-9a-f]{7,40})", read(f"{II}/modules/caelestia/background/PcWidgetsLoader.qml"), "PcWidgetsLoader.qml's revision")
check(re.fullmatch(r"[0-9a-f]{40}", end4_rev) is not None, "tools/end4-reviewed holds one commit id")

# ---------------------------------------------------------------- 1. credit for end-4
readme = read("README.md")
check("is kept in this repo's git log" not in readme and not re.search(r"full history of dots-hyprland", readme),
      "README: doesn't say end-4's history and contributors are in this repo's git log",
      grep(r"full history of dots-hyprland|kept in this repo's git log", ["README.md"]))
check(re.search(r"github\.com/end-4/dots-hyprland/(commit|tree)/" + re.escape(end4_rev[:7]), readme) is not None,
      f"README: links the end-4 revision the files were taken from ({end4_rev[:7]}, tools/end4-reviewed)")
check("github.com/end-4/dots-hyprland/graphs/contributors" in readme, "README: links end-4's contributors")

# ---------------------------------------------------------------- 2. licences
hits = grep(r"end4-pC.*or[- ]later|or[- ]later as upstream", OURS, re.I)
check(not hits, f"nothing says 'or later' of end4-pC ({len(hits)} lines do)", hits)
notice_name = next((p for p in ("NOTICE", "NOTICE.md") if p in FILES), "")
notice = read(notice_name) if notice_name else ""
check(bool(notice_name), "a NOTICE file at the top of the repo lists where the code comes from")
ORIGINS = [
    ("end-4/dots-hyprland", end4_rev, "tools/end4-reviewed"),
    ("caelestia-dots/shell", plugin_rev, "the plugin's GIT_REVISION"),
    ("caelestia-dots/cli", cli_rev, "the CLI package's _commit"),
    ("caelestia-dots/caelestia", "", ""),
    ("pctrade/end4-pC", bar_rev, "the end4pc header"),
    ("pctrade/end4-pC", widgets_rev, "PcWidgetsLoader.qml"),
]
for repo, rev, source in ORIGINS:
    # A line (a table row, say) that names the repo with a revision, a date and the licence
    rows = [l for l in notice.splitlines() if repo in l and re.search(r"\b[0-9a-f]{7,40}\b", l)]
    whole = [l for l in rows if re.search(r"\b20\d\d-\d\d-\d\d\b", l) and re.search(r"\b(GPL-3\.0|MIT|LGPL-3\.0)\b", l)]
    if not source:
        check(bool(whole), f"NOTICE: {repo} with a revision, its date and its licence")
    else:
        check(any(re.search(r"\b" + re.escape(rev[:7]), l) for l in whole),
              f"NOTICE: {repo} at {rev[:7]} ({source}), with its date and its licence", rows)
check(re.search(r"\b(modified|changed)\b", notice, re.I) is not None, "NOTICE: says the files were modified here")
check(not re.search(r"or[- ]later", notice, re.I), "NOTICE: no 'or later'")
check(re.search(r"\]\(NOTICE(\.md)?\)", readme) is not None, "README: its licence section links NOTICE")
check(bool(bar_rev) and bar_rev in readme and bool(widgets_rev) and widgets_rev in readme,
      f"README: names end4-pC's two revisions as the code does ({widgets_rev}, {bar_rev})")
others = sorted({m for m in re.findall(r"pctrade/end4-pC `?([0-9a-f]{7,12})\b", read("docs/feature-comparison.md")) if m not in (bar_rev, widgets_rev)})
check(not others, f"docs/feature-comparison.md: names no other end4-pC revision than the code's ({', '.join(others)})")

# (a commit's date in UTC; the day where the writer was is another one for some)
dates = {}
for line in notice.splitlines():
    revs, days = re.findall(r"\[`([0-9a-f]{7,40})`\]", line), re.findall(r"\b20\d\d-\d\d-\d\d\b", line)
    if len(revs) == len(days):
        dates.update({r[:7]: d for r, d in zip(revs, days)})
pairs = re.findall(r"`([0-9a-f]{7,40})` \((20\d\d-\d\d-\d\d)", read("docs/feature-comparison.md"))
others = sorted({f"{r} ({d}, NOTICE: {dates[r[:7]]})" for r, d in pairs if dates.get(r[:7], d) != d})
check(len([r for r, _ in pairs if r[:7] in dates]) > 4 and not others,
      f"docs/feature-comparison.md: gives each revision the date NOTICE gives it ({len(others)} differ)", others)

# ---------------------------------------------------------------- 3. the interface names things, not their authors
PARENT = re.compile(r"end-?4|caelestia|illogical.?impulse|pctrade|soramane", re.I)
# Names one types, builds or downloads from: taken out before a text is looked at
TECHNICAL = re.compile(r"caelestia_4|caelestia4-[a-z*]+|Caelestia4 native module|Caelestia plugin|pctrade/end4-pCpresets|“caelestia”")
# A whole text: whose presets the gallery holds
ALLOWED = {"%1 from pctrade, %2 from third parties"}
ABOUT = f"{II}/modules/caelestia/nexus/pages/AboutPage.qml"
with tempfile.TemporaryDirectory() as tmp:
    out = os.path.join(tmp, "texts.json")
    # A language there is no catalogue of: every text is "missing", and --json lists each with its places
    subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools/i18n-missing.py"), "xx_XX", "--json", out],
                   capture_output=True, timeout=300, cwd=ROOT)
    try:
        with open(out, encoding="utf-8") as f:
            texts = json.load(f)["xx_XX"]
    except (OSError, ValueError, KeyError):
        texts = []
check(len(texts) > 3000, f"every text of the interface was read through tools/i18n-missing.py ({len(texts)})")


def searched_by(places):
    """Each of these places is a list of words to search by, which is never shown"""
    for place in places:
        path, _, n = place.rpartition(":")
        if not read(path).splitlines()[int(n) - 1].lstrip().startswith("keywords: ["):
            return False
    return True


named, words = [], set()
for entry in texts:
    if entry["text"] in ("end-4", "caelestia") and searched_by(entry["places"]):
        words.add(entry["text"])
        continue
    for text in (entry["text"], entry.get("plural") or ""):
        if text in ALLOWED or not PARENT.search(TECHNICAL.sub("", text)):
            continue
        # Credits: About's based-on line, and only there
        if text.startswith("Based on ") and all(p.startswith(ABOUT + ":") for p in entry["places"]):
            continue
        named.append(f"{entry['places'][0].replace(II + '/', '')}: {text}")
check(words == {"end-4", "caelestia"}, f"Nexus can still be searched by the parents' names ({', '.join(sorted(words)) or 'by none'})")
check(not named, f"no text of the interface names a parent project for a thing ({len(named)} do)", sorted(named))

# A label that skips the translation functions ("label: "Caelestia"" in an options list) isn't among those texts
plain = re.compile(r'\b(?:text|label|title|desc|subtext|description|tip|placeholderText)\s*:\s*"([^"]*)"')
hits = []
for p in [p for p in OURS if p.startswith(II + "/modules/") and p.endswith(".qml")]:
    for n, line in enumerate(read(p).splitlines(), 1):
        # (the two settings files are named by their paths)
        hits += [f"{p}:{n}: {m.group(1)}" for m in plain.finditer(line)
                 if not m.group(1).startswith("~/") and PARENT.search(TECHNICAL.sub("", m.group(1)))]
check(not hits, f"no label written without a translation names a parent project ({len(hits)} do)", hits)

# ---------------------------------------------------------------- 4. docs
broken = []
for p in [p for p in OURS if p.endswith(".md")]:
    text = re.sub(r"```.*?```", "", read(p), flags=re.S)
    for m in re.finditer(r"\]\(([^)\s]+)\)", text):
        target = m.group(1).split("#")[0]
        if not target or re.match(r"[a-z][a-z0-9+.-]*:", target):
            continue
        path = os.path.normpath(os.path.join(os.path.dirname(p), target))
        if not any(f == path or f.startswith(path.rstrip("/") + "/") for f in PUBLISHED):
            broken.append(f"{p}: {m.group(1)}")
check(not broken, f"every relative link in the Markdown files leads to a file of the repo ({len(broken)} don't)", broken)
hits = grep(r"Area: what changed", [".github/CONTRIBUTING.md", ".github/pull_request_template.md"])
check(not hits, "CONTRIBUTING and the pull request form don't ask for 'Area: what changed' titles (the history is sentences)", hits)
form = read(".github/ISSUE_TEMPLATE/1-bug.yml")
check("install.sh" in form and "Fresh install with tools/install-main.sh" not in form,
      "the bug form names the installer people run (install.sh)", grep(r"Fresh install", [".github/ISSUE_TEMPLATE/1-bug.yml"]))
install_md = read("docs/install.md")
hits = grep(r"pacman -R\w* \$\(pacman -Q\w*\s*\|", ["docs/install.md", "README.md"])
check(not hits, "the undo of the packages doesn't remove by a name pattern (that takes what was there before too)", hits)
check("caelestia4/packages-installed" in install_md, "docs/install.md: the undo names the list of packages the installer installed new")
compare = read("docs/feature-comparison.md")
hits = grep(r"\*\*no licence\*\*|None is merged|none merged as of|until caelestia-dots/lib has a licence|once lib has a licence", ["docs/feature-comparison.md"])
check(not hits, "docs/feature-comparison.md: not the lib facts of 2026-11-20 (it has a licence, the pull requests are merged)", hits)
check(bool(plugin_rev) and plugin_rev[:7] in compare, f"docs/feature-comparison.md: names the plugin's revision ({plugin_rev[:7]})")

# ---------------------------------------------------------------- 5. nothing installed elsewhere describes one PC
ONE_PC = [
    (r"monitor's 1\.5 scale", "a screen's scale"),
    (r"UID 948", "a user id"),
    (r"since Plasma went \(2026", "one account's history"),
    (r"input method \(Bamboo\)", "one input engine"),
    (r"\b(RTX|GTX) ?\d{3,4}\b", "a graphics card's model"),
    (r"\d+ GiB on 20\d\d-\d\d-\d\d", "one measurement"),
]
for pattern, what in ONE_PC:
    hits = grep(pattern, [p for p in OURS if p.startswith(("dots/", "dots-extra/", "tools/", "install.sh", "sdata/")) and not p.startswith("tools/tests/")])
    check(not hits, f"no installed file or installer names {what}", hits)
rule = "dots-extra/user-tmpfiles.d/cursor-sandbox-cache.conf"
check(rule not in FILES, "the cache rule for one editor, which no script installs, is gone")
check(not re.search(r"\ba tmpfiles rule\b", install_md) or rule in FILES, "docs/install.md doesn't list a tmpfiles rule that is gone")

if fails:
    print(f"one-voice tests: {fails} FAILED")
    sys.exit(1)
print("one-voice tests: OK")
