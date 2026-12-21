#!/usr/bin/env bash
# caelestia4: static checks on modules/end4pc, the end-4-pC bar and dock code ported from pctrade/end4-pC (GPL-3).
# Offline, reads the files only (tools/tests/end4pc-load builds them for real in Quickshell). Fails on:
#   1. a file whose first line is not the port's attribution header:
#      "// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), <original path>; caelestia4 changes: <...>"
#      A compiled shader (*.qsb, binary: it cannot carry a comment) is the one exception, and only with its source next
#      to it (<name>.qsb beside <name>, e.g. areaDownsample.frag.qsb beside areaDownsample.frag): the source carries the
#      header. The repo commits prebuilt .qsb files (no build step), as modules/caelestia/.../shaders already does
#   2. a reference to end-4's notification service (Notifications.<member>): services/Notifications.qml makes a second
#      NotificationServer; the port reads Caelestia's adapters instead. The headers are skipped, since one names the
#      fork's services/Notifications.qml as its original path
#   3. a way to run something other than through AppLauncher with a desktop entry (critique D1, B3): a desktop entry's
#      or action's own .execute(), Quickshell's fuzzy heuristicLookup, a shell (sh -c, bash -c), a command -v probe, or
#      a public-IP lookup (api.ipify)
#   4. code that breaks on Qt sequences or old QML engines: ??=, flatMap, Array.isArray
#   5. a read of the owner's bar or dock block (Config.options.bar. / Config.options.dock.): the port reads
#      Config.options.end4pc.bar and .dock, the preset's copy
#   6. End4PcState.ported not exactly `readonly property bool ported: true` (on since the horizontal bar is ported and
#      wired in, plan D1; one constant turns the whole feature off again), or End4PcState.dockPorted not exactly
#      `readonly property bool dockPorted: true` gating dockActive (on since the dock is ported, PR7; the same one
#      constant for the dock alone)
#   7. a StyledText, Text, StyledToolTip or PopupToolTip whose text is not a plain string literal (or a bare
#      Translation.tr("...") of one) and that does not set `textFormat: Text.PlainText`. Their default, AutoText,
#      renders anything that looks like markup, so a window title, a tray tooltip, an SSID or a song title could draw
#      images or links in the bar. The heuristic is deliberately broad (a number or a date gets PlainText too: it costs
#      nothing); ALLOW below names the deliberate exceptions, as "<path under modules/end4pc>:<type>:<text binding>"
#      prefixes. It is empty: nothing in the port means to render markup
#   8. an IpcHandler or a compositor shortcut (GlobalShortcut / CompositorGlobalShortcut) anywhere in the port:
#      KeybindBridge owns the bar's names ("bar" IPC, barToggle/barOpen/barClose) and sends them to whichever bar is up,
#      so a second registration would clash. Comments do not count. Also the two bar windows (bar/Bar.qml,
#      verticalBar/VerticalBar.qml) never read screenLocked: unloading on lock would drop their exclusive zones and
#      reflow every window under the lock (critique E3)
#   9. the dynamic island (bar/DynamicIsland.qml) working off screen (critique F3): a Timer that runs on its own
#      (running, repeat or triggeredOnStart), one not stopped when the island stops being `live` (visible and not behind
#      the shell's lock), or a Connections other than TimerService's that is not `enabled: root.live`. And its expanded
#      panel: the window (bar/IslandPanel.qml) made only while End4PcState.islandExpandedOn(its screen), and inside it
#      (IslandPanelContent.qml, IslandPlayer.qml) a Timer that does not run only while `root.live`, or a Connections
#      not `enabled: root.live`
# Usage: tools/tests/end4pc-static/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 2
D=dots/.config/quickshell/ii/modules/end4pc
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

[[ -d $D ]] || { echo "FAIL: $D is missing"; exit 1; }
mapfile -t files < <(find "$D" -type f ! -name '*.qsb' | sort)
mapfile -t shaders < <(find "$D" -type f -name '*.qsb' | sort)
[[ ${#files[@]} -gt 0 ]] || { echo "FAIL: no files under $D"; exit 1; }

# 1. the attribution header on line 1 of every file (QML, JS, anything else that lands here)
header='^// Ported from pctrade/end4-pC fdbcc08 \(GPL-3\.0-or-later as upstream\), [^;[:space:]][^;]*; caelestia4 changes: [^[:space:]]'
hits=""
for f in "${files[@]}"; do
  grep -qE "$header" <<<"$(head -n 1 -- "$f")" || hits+="  $f"$'\n'
done
if [[ -z $hits ]]; then ok "every file under modules/end4pc (${#files[@]}) starts with the attribution header"
else bad "files without the attribution header on line 1:"$'\n'"$hits"; fi
hits=""
for f in "${shaders[@]}"; do
  [[ -f ${f%.qsb} ]] || hits+="  $f"$'\n'
done
if [[ -z $hits ]]; then ok "every compiled shader (${#shaders[@]}) has its source, with the header, beside it"
else bad "compiled shaders without their source beside them (the source carries the header):"$'\n'"$hits"; fi

# body FILE: the file without its first line, numbered as in the file (line 1 is the header, checked above)
body() { awk 'NR > 1 { print FILENAME ":" NR ": " $0 }' "$1"; }
# forbid REASON REGEX: no line after the header in any file matches the extended regex
forbid() {
  local reason=$1 re=$2 hits="" f
  for f in "${files[@]}"; do
    f=$(body "$f" | grep -E -e "$re") && hits+="$f"$'\n'
  done
  if [[ -z $hits ]]; then ok "no $reason"; else bad "$reason:"$'\n'"$hits"; fi
}

# 2. end-4's notification service ("End4PcNotifications." is the port's own view and does not match)
forbid "reference to end-4's Notifications service" '(^|[^[:alnum:]_])Notifications\.'
forbid "import of end-4's Notifications file" 'services/Notifications(\.qml)?"'

# 3. launches and lookups that bypass AppLauncher, shells, probes, the public-IP lookup
forbid ".execute( call (launch through AppLauncher)" '\.execute[[:space:]]*\('
forbid "heuristicLookup (a pin must name its desktop entry)" 'heuristicLookup'
forbid "sh -c (or dash, zsh, ksh, fish -c)" '(^|[^[:alnum:]_])(da|z|k|fi)?sh"?[[:space:]]*,?[[:space:]]*"?-c([^[:alnum:]_]|$)'
forbid "bash -c" '(^|[^[:alnum:]_])bash"?[[:space:]]*,?[[:space:]]*"?-c([^[:alnum:]_]|$)'
forbid "command -v probe" 'command[[:space:]]+-v'
forbid "public-IP lookup (api.ipify)" 'ipify'

# 4. Qt sequence and engine pitfalls
forbid "??= (logical nullish assignment)" '\?\?='
forbid "flatMap (Qt sequences have none)" 'flatMap'
forbid "Array.isArray (false on Qt sequences)" 'Array\.isArray'

# 5. the owner's bar and dock blocks
forbid "read of the owner's bar or dock config" 'Config\.options\.(bar|dock)\.'

# 6. the gate's constant
S=$D/End4PcState.qml
if [[ -f $S ]] && [[ $(grep -cE '^[[:space:]]*readonly property bool ported: true[[:space:]]*$' "$S") -eq 1 ]] &&
  [[ $(grep -cE 'property[^:]*[[:space:]]ported[[:space:]]*:' "$S") -eq 1 ]]; then
  ok "End4PcState.ported is the constant true"
else bad "End4PcState.qml must declare exactly 'readonly property bool ported: true'"; fi
if [[ -f $S ]] && [[ $(grep -cE '^[[:space:]]*readonly property bool dockPorted: true[[:space:]]*$' "$S") -eq 1 ]] &&
  [[ $(grep -cE 'property[^:]*[[:space:]]dockPorted[[:space:]]*:' "$S") -eq 1 ]] &&
  grep -qE 'readonly property bool dockActive: root\.dockPorted && root\.barActive' "$S"; then
  ok "End4PcState.dockPorted is the constant true and gates dockActive"
else bad "End4PcState.qml must declare exactly 'readonly property bool dockPorted: true' and gate dockActive on it"; fi

# 7. outside text shown as plain text
ALLOW=()
if hits=$(python3 - "$D" "${ALLOW[@]}" <<'PY'
import os, re, sys
root, allow = sys.argv[1], sys.argv[2:]
OPEN = re.compile(r'(?:^|[\s:])(StyledText|Text|StyledToolTip|PopupToolTip)\s*\{', re.M)
# text: "literal" / 'literal' / Translation.tr("literal"), nothing appended
SAFE = re.compile(r"""^(?:"[^"\\]*"|'[^'\\]*'|Translation\.tr\("[^"\\]*"\))\s*;?\s*$""")
bad = []
for dp, _, fs in os.walk(root):
    for fn in sorted(fs):
        if not fn.endswith('.qml'):
            continue
        path = os.path.join(dp, fn)
        rel = os.path.relpath(path, root)
        src = open(path, encoding='utf-8').read()
        for m in OPEN.finditer(src):
            # the block's own lines (depth 1), nested objects left out; strings kept, // comments dropped
            j, depth, quote, top = m.end() - 1, 0, None, []
            while j < len(src):
                c = src[j]
                if quote:
                    if c == '\\':
                        j += 2
                        continue
                    if c == quote:
                        quote = None
                    if depth == 1:
                        top.append(c)
                elif c in '"\'':
                    quote = c
                    if depth == 1:
                        top.append(c)
                elif src.startswith('//', j):
                    k = src.find('\n', j)
                    j = len(src) if k < 0 else k
                    continue
                elif c == '{':
                    depth += 1
                    if depth == 2:
                        top.append('{...}')
                elif c == '}':
                    depth -= 1
                    if depth == 0:
                        break
                elif depth == 1:
                    top.append(c)
                j += 1
            body = ''.join(top)
            if re.search(r'(^|[\s;{])textFormat\s*:\s*Text\.PlainText\b', body):
                continue
            t = re.search(r'(?:^|[\s;{])text\s*:\s*([^\n;]*)', body)
            val = t.group(1).strip() if t else None
            if val is not None and SAFE.match(val):
                continue
            key = f'{rel}:{m.group(1)}:{val}'
            if any(key.startswith(a) for a in allow):
                continue
            line = src.count('\n', 0, m.start(1)) + 1
            shown = val if val is not None else '(set from outside the block)'
            bad.append(f'  {rel}:{line}: {m.group(1)} text: {shown}')
print('\n'.join(bad))
sys.exit(1 if bad else 0)
PY
); then ok "every text in modules/end4pc that shows a non-literal string sets textFormat: Text.PlainText"
else bad "texts that show a non-literal string without textFormat: Text.PlainText (outside data could render as markup):"$'\n'"$hits"; fi

# 8. no IPC or shortcuts of the port's own; the bar windows are not gated on the lock
hits=""
for f in "${files[@]}"; do
  [[ $f == *.qml ]] || continue
  h=$(body "$f" | sed -E 's#//.*$##' | grep -E '(^|[^[:alnum:]_])(IpcHandler|(Compositor)?GlobalShortcut)([^[:alnum:]_]|$)') && hits+="$h"$'\n'
done
if [[ -z $hits ]]; then ok "no IpcHandler or GlobalShortcut in modules/end4pc (KeybindBridge owns the bar's IPC and keys)"
else bad "IpcHandler or GlobalShortcut in modules/end4pc (KeybindBridge owns them):"$'\n'"$hits"; fi
hits=""
for f in "$D/bar/Bar.qml" "$D/verticalBar/VerticalBar.qml"; do
  [[ -f $f ]] || { hits+="  $f is missing"$'\n'; continue; }
  h=$(body "$f" | sed -E 's#//.*$##' | grep -E 'screenLocked') && hits+="$h"$'\n'
done
if [[ -z $hits ]]; then ok "the horizontal and the vertical bar windows are not gated on the lock"
else bad "a bar window reads screenLocked (critique E3: no unload on lock):"$'\n'"$hits"; fi

# 9. the dynamic island idles off screen (critique F3): its timers are one-shots that only its handlers start, each one
#    stopped when the island stops being live, and every handler that reacts to the outside is off then (TimerService's
#    only notes which timer was started last: no timer, nothing shown)
I=$D/bar/DynamicIsland.qml
if hits=$(python3 - "$I" <<'PY'
import re, sys
src = re.sub(r"//[^\n]*", "", open(sys.argv[1], encoding="utf-8").read())
bad = []
def blocks(kind):
    out = []
    for m in re.finditer(r"(?:^|\s)" + kind + r"\s*\{", src):
        j, depth = m.end() - 1, 0
        while j < len(src):
            depth += {"{": 1, "}": -1}.get(src[j], 0)
            if depth == 0:
                break
            j += 1
        out.append(src[m.end():j])
    return out
timers = blocks("Timer")
ids = [re.search(r"\bid:\s*(\w+)", b) for b in timers]
if not timers:
    bad.append("  no Timer found (update this check)")
for b, i in zip(timers, ids):
    if not i:
        bad.append("  a Timer without an id (it could not be stopped off screen)")
    if re.search(r"\brunning\s*:", b) or re.search(r"\brepeat\s*:\s*true", b) or re.search(r"triggeredOnStart\s*:\s*true", b):
        bad.append(f"  Timer {i.group(1) if i else '?'}: runs on its own (running/repeat/triggeredOnStart)")
m = re.search(r"onLiveChanged:\s*\{(.*?)\n    \}", src, re.S)
stops = m.group(1) if m else ""
for i in ids:
    if i and f"{i.group(1)}.stop()" not in stops:
        bad.append(f"  Timer {i.group(1)} is not stopped in onLiveChanged")
if not re.search(r"readonly property bool live: root\.visible && !GlobalStates\.screenLocked\n", src):
    bad.append("  live is not 'root.visible && !GlobalStates.screenLocked'")
for b in blocks("Connections"):
    t = re.search(r"target:\s*([^\n]*)", b)
    target = t.group(1).strip() if t else "?"
    if target != "TimerService" and not re.search(r"enabled:\s*root\.live\b", b):
        bad.append(f"  Connections on {target} is not enabled: root.live")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
); then ok "the dynamic island's timers are one-shots stopped off screen, and its handlers are off then"
else bad "the dynamic island keeps working off screen (critique F3):"$'\n'"$hits"; fi

# 9b. the expanded panel: made only while open on its screen, and idle behind the lock
if hits=$(python3 - "$D/bar" <<'PY'
import re, sys
d = sys.argv[1]
def code(f):
    return re.sub(r"//[^\n]*", "", open(f"{d}/{f}", encoding="utf-8").read())
def blocks(src, kind):
    out = []
    for m in re.finditer(r"(?:^|\s)" + kind + r"\s*\{", src):
        j, depth = m.end() - 1, 0
        while j < len(src):
            depth += {"{": 1, "}": -1}.get(src[j], 0)
            if depth == 0:
                break
            j += 1
        out.append(src[m.end():j])
    return out
bad = []
win = code("IslandPanel.qml")
if "active: !!panelLoader.modelData && End4PcState.islandExpandedOn(panelLoader.modelData.name)" not in win:
    bad.append("  IslandPanel.qml: the window is not made only while End4PcState.islandExpandedOn(its screen)")
if "live: !GlobalStates.screenLocked" not in win:
    bad.append("  IslandPanel.qml: the content's live is not 'not behind the shell's lock'")
for f in ("IslandPanelContent.qml", "IslandPlayer.qml"):
    src = code(f)
    for b in blocks(src, "Timer"):
        if not re.search(r"\brunning:\s*root\.live\b", b) or re.search(r"triggeredOnStart\s*:\s*true", b):
            bad.append(f"  {f}: a Timer that does not run only while root.live")
    for b in blocks(src, "Connections"):
        if not re.search(r"enabled:\s*root\.live\b", b):
            bad.append(f"  {f}: a Connections that is not enabled: root.live")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
); then ok "the island's expanded panel is made only while open, and idles behind the lock"
else bad "the island's expanded panel works when it should not:"$'\n'"$hits"; fi

if [[ $fail -eq 0 ]]; then echo "end4pc-static tests: OK"; else echo "end4pc-static tests: FAILED"; fi
exit $fail
