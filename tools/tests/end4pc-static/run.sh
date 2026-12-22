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
#      panel: the window (bar/IslandPanel.qml) made only while End4PcState.islandExpandedOn(its screen) or while its
#      shape shrinks back into the pill (islandClosingOn), closing noted only for a shape on screen and always ended
#      (islandClosed), everything dropped at once on either lock, Super+J, the bar and the monitor going; and inside it
#      (IslandMorph.qml, IslandPanelContent.qml, IslandPlayer.qml) a Timer that does not run only while `root.live`, or a Connections
#      not `enabled: root.live`
#  10. the island's looks contract: a view (Di*.qml) that writes in the theme's colOnLayer0 instead of the island's
#      contentColor (unreadable on a coloured pill), the panel's content (IslandPanelContent.qml) reaching for its host
#      (End4PcState's expanded state, a window, a screen name) instead of asking through closeRequested(), or an
#      animation that never ends (a pulse) in any island file
#  11. the one shape sits in the bar, not on it: its card's bar-side edge and corners from the bar surface (placement's
#      surface, DynamicIsland.barSurface given by BarContent), no outline, the content drawn at the shape's width (never
#      cut at its side), the motion not held back for the first frame, and the bar's items under the card fading with it
#      (End4PcState.islandCovers, set while it grows, cleared when it shrinks and by everything that ends the panel), the
#      surface itself with its corners too once it is empty; the pill's picture only in a shape about the pill's size; the
#      player's text and seek line in colours checked against its scrim (End4PcAppearance.readableOver), not the fork's
#  12. nothing unseen takes input, and the panel follows its bar: a bar item faded under the card, the badges, or the
#      handed-over pill's buttons and wheel still enabled (opacity 0 takes clicks); the card's input let in before its
#      late sections show; a stopped timer that hides another one still running; an island loaded into a bar window
#      already there never registered (onCompleted); a panel kept when its island is rebuilt or the preset moves the
#      bar; the sidebar request shared by every screen's panel; the panel on another layer than its bar; an
#      auto-hiding bar sliding away under an open panel; the Material wrapper losing to the clear centre pill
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
if ("active: !!panelLoader.modelData && (End4PcState.islandExpandedOn(panelLoader.modelData.name) "
        "|| End4PcState.islandClosingOn(panelLoader.modelData.name))") not in re.sub(r"\s+", " ", win):
    bad.append("  IslandPanel.qml: the window is not made only while open or closing on its screen")
if win.count("PanelWindow {") != 1 or not re.search(r"Component\.onDestruction: \{[^}]*islandClosed\(", win):
    bad.append("  IslandPanel.qml: not one window that ends its closing state when it goes")
# sized once: nothing of the motion in the window's own geometry
for prop in ("implicitWidth", "implicitHeight", "left"):
    if not re.search(rf"\b{prop}: panelWindow\.place\?\.\w+ \?\? [01]\n", win):
        bad.append(f"  IslandPanel.qml: the window's {prop} is not the one worked out when it was made")
morph = code("IslandMorph.qml")
if "islandClosed(root.screenName)" not in morph or "setIslandDrawn(root.screenName, false)" not in morph:
    bad.append("  IslandMorph.qml: the shape does not give the pill back and end")
if len(re.findall(r'property: "progress"', morph)) != 2 or re.search(r"Behavior on", morph):
    bad.append("  IslandMorph.qml: something besides the opening and the closing animation drives the shape")
state = open(f"{d}/../End4PcState.qml", encoding="utf-8").read()
state = re.sub(r"//[^\n]*", "", state)
def body(name):
    m = re.search(rf"function {name}\([^\n]*\{{\n(.*?)\n    \}}\n", state, re.S)
    return m.group(1) if m else ""
if not re.search(r"if \(!want && root\.islandDrawnOn\(screenName\)\)\s*root\.islandClosingScreens", body("setIslandExpanded")):
    bad.append("  End4PcState.setIslandExpanded: closing is not kept to a shape on screen")
for what, pat in (("the shell's lock", r"onScreenLockedChanged\(\) \{\s*if \(GlobalStates\.screenLocked\)\s*root\.dropIslands\(\)"),
                  ("Hyprlock", r"onHyprlockAtChanged\(\) \{\s*root\.dropIslands\(\)"),
                  ("Super+J", r"if \(hidden\)\s*root\.dropIsland\(screenName\)"),
                  ("the end-4 bar going", r"if \(!root\.barActive\) \{\s*root\.barHiddenScreens = \(\{\}\);\s*root\.dropIslands\(\)"),
                  ("a monitor going", r"onScreensChanged\(\) \{.*?root\.dropIsland\(name\)")):
    if not re.search(pat, state, re.S):
        bad.append(f"  End4PcState: {what} does not drop the panel at once")
if not re.search(r"onCoveredChanged: \{\s*if \(panelWindow\.covered\)\s*End4PcState\.dropIsland", win):
    bad.append("  IslandPanel.qml: a fullscreen window does not drop the panel at once")
if "live: !GlobalStates.screenLocked" not in win:
    bad.append("  IslandPanel.qml: the content's live is not 'not behind the shell's lock'")
for f in ("IslandMorph.qml", "IslandPanelContent.qml", "IslandPlayer.qml"):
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
); then ok "the island's expanded panel is made only while open or closing, sized once, dropped at once when it must, and idles behind the lock"
else bad "the island's expanded panel works when it should not:"$'\n'"$hits"; fi

# 10. one readable colour pair, a content that does not know its host, nothing pulsing
B=$D/bar
hits=$(for f in DiIdle DiMedia DiNotifs DiOsd DiTimers DiCover DynamicIsland IslandMorph IslandPanelContent; do
  body "$B/$f.qml" | sed -E 's#//.*$##' | grep -E 'colOnLayer0'
done)
if [[ -z $hits ]]; then ok "the island's views write in its contentColor, never the theme's colOnLayer0"
else bad "an island view writes in colOnLayer0 (unreadable on a coloured pill):"$'\n'"$hits"; fi
hits=$(body "$B/IslandPanelContent.qml" | sed -E 's#//.*$##' | grep -E 'setIslandExpanded|islandExpanded|PanelWindow|WlrLayershell|QsWindow|screenName|growFrom')
if [[ -z $hits ]] && grep -q 'signal closeRequested()' "$B/IslandPanelContent.qml"; then
  ok "the panel's content does not know its host (it asks through closeRequested)"
else bad "IslandPanelContent.qml reaches for its host:"$'\n'"$hits"; fi
hits=$(for f in "$B"/Di[A-Z]*.qml "$B/DynamicIsland.qml" "$B"/Island*.qml; do
  body "$f" | sed -E 's#//.*$##' | grep -E 'Animation\.Infinite|loops[[:space:]]*:'
done)
if [[ -z $hits ]]; then ok "no island animation runs forever"
else bad "an island animation never ends:"$'\n'"$hits"; fi

# 11. in the bar, not on it
if hits=$(D="$D" python3 - <<'PY'
import os, re, sys
d = os.environ["D"]
def code(f):
    return re.sub(r"//[^\n]*", "", open(f"{d}/{f}", encoding="utf-8").read())
bad = []
morph = code("bar/IslandMorph.qml")
panel = code("bar/IslandPanel.qml")
bar = code("bar/BarContent.qml")
isl = code("bar/DynamicIsland.qml")
state = code("End4PcState.qml")
player = code("bar/IslandPlayer.qml")
if not re.search(r"border\.width:\s*0\b", morph) or re.search(r"border\.color", morph):
    bad.append("  IslandMorph.qml: the shape draws an outline (a seam across the bar)")
if not re.search(r"scale:\s*root\.contentScale", morph) or not re.search(r'contentScale: root\.stage === "open"', morph):
    bad.append("  IslandMorph.qml: the content is not drawn at the shape's width (or not at 1 at rest)")
if not re.search(r"Qt\.callLater\(root\.start\)", morph) or re.search(r"swaps >= 2\)\s*root\.grow\(\)", morph):
    bad.append("  IslandMorph.qml: the motion waits for the window's first frames again")
for k in ("topLeftRadius", "topRightRadius", "bottomLeftRadius", "bottomRightRadius"):
    if not re.search(rf"{k}: shape\.atBottom \? shape\.\w+Radius : shape\.\w+Radius", morph.replace("shape.radius", "shape.farRadius")):
        bad.append(f"  IslandMorph.qml: {k} does not follow the bar's side")
if "root.coverBar(true)" not in morph or "root.coverBar(false)" not in morph or "setIslandCover(root.screenName, null)" not in morph:
    bad.append("  IslandMorph.qml: the bar is not told what the card covers while it grows, and given back when it shrinks")
if not re.search(r"surface, island\?\.surfaceRadius\(root\.atBottom\)", panel) or "surfaceOnScreen()" not in panel:
    bad.append("  IslandPanel.qml: the card is not placed by the bar surface around the pill")
if not re.search(r'item\.barSurface = Qt\.binding\(\(\) => root\.islandSurface\)', bar) or "property Item barSurface" not in isl:
    bad.append("  BarContent.qml: the island is not told which surface it sits on")
fades = len(re.findall(r"opacity: [^\n]*root\.underIsland\(\w+, root\.islandCover\)", bar))
surfaces = re.findall(r"opacity: root\.surfaceOpacity\((\w+)\)\s*Behavior on opacity \{\s*IslandFade \{\}", bar)
if sorted(surfaces) != ["barBackground", "centerMaterialPill", "centerPill"] or \
        "root.bareUnder(root.islandSurface, root.islandCover)" not in bar:
    bad.append(f"  BarContent.qml: an emptied bar surface is left beside the card as ears ({sorted(surfaces)})")
for corner, surface in (("leftPillCorner", "centerPill"), ("rightPillCorner", "centerPill"),
                        ("centerLeftOutwardCorner", "centerMaterialPill"), ("centerRightOutwardCorner", "centerMaterialPill")):
    if not re.search(rf"id: {corner}\s*opacity: {surface}\.opacity", bar):
        bad.append(f"  BarContent.qml: {corner} stays when its surface fades")
if not re.search(r"id: roundDecorators\s*opacity: barContent\.backgroundOpacity", code("bar/Bar.qml")):
    bad.append("  Bar.qml: the screen corners under the bar stay when its background fades")
if not re.search(r"opacity: Math\.min\(root\.pillOpacity, Math\.max\(0, 1 - root\.progress \* ", morph):
    bad.append("  IslandMorph.qml: the pill's picture is drawn over a card still large")
if fades < 5 or len(re.findall(r"Behavior on opacity \{\s*IslandFade \{\}", bar)) != fades + len(surfaces):
    bad.append(f"  BarContent.qml: not every bar item under the card fades with it ({fades})")
if not re.search(r"opacity: End4PcState\.islandCoverOn\(root\.screenName\) \? 0 : 1", isl):
    bad.append("  DynamicIsland.qml: the badges beside the pill stay under the card")
def fn(name):
    m = re.search(rf"function {name}\([^\n]*\{{\n(.*?)\n    \}}\n", state, re.S)
    return m.group(1) if m else ""
if "root.setIslandCover(screenName, null)" not in fn("islandClosed") or "root.islandCovers = ({})" not in fn("dropIslands"):
    bad.append("  End4PcState.qml: a panel that ends leaves the bar's items covered")
for prop in ("titleColor", "subtextColor", "lineColor", "trackColor", "iconColor"):
    if not re.search(rf"property color {prop}: root\.readable\(", player):
        bad.append(f"  IslandPlayer.qml: {prop} is not checked against the scrim")
if re.search(r"color: root\.blendedColors\.col(OnLayer0|Subtext)\b", player) or \
        re.search(r"(highlight|track|handle)Color: root\.blendedColors", player):
    bad.append("  IslandPlayer.qml: text or the seek line in the fork's unchecked colours")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
); then ok "the one shape sits in the bar: edge, corners and place from its surface, no seam, nothing cut or covered by halves, readable player"
else bad "the one shape is laid on the bar again:"$'\n'"$hits"; fi

# 12. nothing unseen takes input; the panel follows its bar
if hits=$(D="$D" python3 - <<'PY'
import os, re, sys
d = os.environ["D"]
def code(f):
    return re.sub(r"//[^\n]*", "", open(f"{d}/{f}", encoding="utf-8").read())
bad = []
morph = code("bar/IslandMorph.qml")
panel = code("bar/IslandPanel.qml")
bar = code("bar/BarContent.qml")
barwin = code("bar/Bar.qml")
isl = code("bar/DynamicIsland.qml")
content = code("bar/IslandPanelContent.qml")
state = code("End4PcState.qml")
badge = code("bar/DiBadge.qml")
fades = re.findall(r"opacity: [^\n]*root\.underIsland\((\w+), root\.islandCover\)", bar)
offs = re.findall(r"enabled: [^\n]*!root\.underIsland\((\w+), root\.islandCover\)", bar)
if not fades or sorted(fades) != sorted(offs):
    bad.append(f"  BarContent.qml: a bar item fades under the card but still takes input ({sorted(set(fades) - set(offs))})")
if not re.search(r"enabled: !End4PcState\.islandCoverOn\(root\.screenName\)", isl):
    bad.append("  DynamicIsland.qml: the faded badges still take input")
for what in ("id: idleToggleWheelHandler", "id: viewSwitch"):
    m = re.search(re.escape(what) + r"(.*?)\n        \}", isl, re.S)
    if not m or "enabled: !root.handedOver" not in m.group(1):
        bad.append(f"  DynamicIsland.qml: the handed-over pill's {what.split()[-1]} still takes input")
if not re.search(r"enabled: !root\.open \|\| Math\.min\(root\.contentOpacity, root\.lateOpacity\) < 0\.5", morph):
    bad.append("  IslandMorph.qml: the card takes input before its late sections show (a turn late in a close)")
for f, src in (("DynamicIsland.qml", isl), ("IslandPanelContent.qml", content)):
    m = re.search(r"function resetActiveTimer\(\)[^\n]*\{\n(.*?)\n    \}\n", src, re.S)
    if not m or 'engagedTimerKind = ""' in m.group(1) or "root.engagedTimerKind = root.runningTimerKind()" not in m.group(1):
        bad.append(f"  {f}: a stopped timer hides another one still running")
m = re.search(r"Component\.onCompleted: \{(.*?)\n    \}", isl, re.S)
if not m or "End4PcState.registerIsland(root.screenName, root)" not in m.group(1):
    bad.append("  DynamicIsland.qml: an island loaded into a bar window already there is never registered")
m = re.search(r"function registerIsland\([^\n]*\{\n(.*?)\n    \}\n", state, re.S)
if not m or "root.dropIsland(name)" not in m.group(1):
    bad.append("  End4PcState.qml: a panel stays open when its screen's island is rebuilt")
if not re.search(r"onBarGeometryChanged: End4PcState\.dropIslands\(\)", panel):
    bad.append("  IslandPanel.qml: a preset that moves the bar on the same edge leaves the card where the old bar was")
if re.search(r"\bsidebarScreen\b", panel) or "panelWindow.sidebarAsked" not in panel:
    bad.append("  IslandPanel.qml: one sidebar request for every screen's panel")
if not re.search(r"WlrLayershell\.layer: panelWindow\.barOnOverlay \? WlrLayer\.Overlay : WlrLayer\.Top", panel) or \
        not re.search(r"WlrLayershell\.layer: \(monitorHasFullscreen && monitorHasSpecialOpen\) \? WlrLayer\.Overlay : WlrLayer\.Top", barwin):
    bad.append("  IslandPanel.qml: the panel's layer does not follow the bar's (Bar.qml)")
m = re.search(r"property bool mustShow:(.*?)\n\n", barwin, re.S)
if not m or "End4PcState.islandExpandedOn(" not in m.group(1) or "End4PcState.islandClosingOn(" not in m.group(1):
    bad.append("  Bar.qml: an auto-hiding bar slides away under the island's open panel")
m = re.search(r"readonly property Item islandSurface:(.*?)\n\n", bar, re.S)
if not m or not m.group(1).strip().startswith("(root.useTabWrapper && centerMaterialPill.visible) ? centerMaterialPill"):
    bad.append("  BarContent.qml: on a centre-only Material bar the clear centre pill is taken for the island's surface")
if "Qt.colorEqual(root.barSurface.color, root.surfaceColor)" not in isl:
    bad.append("  DynamicIsland.qml: the pill leaves its fill to a group of another colour than the one its text is picked for")
if re.search(r"Appearance\.colors\.colLayer1\b(?!Base)", badge):
    bad.append("  DiBadge.qml: the recording dot sits on the nearly clear colLayer1")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
); then ok "nothing unseen takes input, and the panel follows its bar (layer, preset, auto-hide, per-screen sidebar)"
else bad "something unseen takes input, or the panel lost its bar:"$'\n'"$hits"; fi

if [[ $fail -eq 0 ]]; then echo "end4pc-static tests: OK"; else echo "end4pc-static tests: FAILED"; fi
exit $fail
