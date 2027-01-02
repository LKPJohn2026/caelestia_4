#!/usr/bin/env bash
# caelestia4: static checks on modules/end4pc, the end-4-pC bar and dock code ported from pctrade/end4-pC (GPL-3).
# Offline, reads the files only (tools/tests/end4pc-load builds them for real in Quickshell). Fails on:
#   1. a file whose first line is not the port's attribution header:
#      "// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0), <original path>; caelestia4 changes: <...>"
#      The licence is named as end4-pC's LICENSE file gives it: the project names no other version anywhere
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
#  13. Caelestia's bar popouts from the bar's buttons (docs/dev/end4-popouts-2026-12-21; tools/tests/end4-popouts runs
#      them): the hover hook (bar/CaelestiaPopoutHover.qml) able to take a press (anything but a HoverHandler), not
#      letting go of its popout when it is destroyed, or not on every BarGroup and both island side widgets; a popout
#      name in PopoutControl's map or an item's own answer that Caelestia does not have (bar/popouts/PopoutNames.qml),
#      a mapped id the bar cannot draw, or a part item without its answer; PopoutControl live without the owner's
#      switch or without a bar that is really up, opening beside the island's panel (open or shrinking), under the lock
#      or on a hidden bar, or not closing on the switch, the bar going, any edge change, the island (at once), Super+J
#      and both locks (screenLocked and hyprlockAt); an end-4 tooltip of a mapped item not held back through
#      caelestiaPopoutHold; a tray icon with any menu but end-4's, opened by anything but a right click (or any click, where
#      it is only a menu), a popout beside an open tray menu, or a grab of the tray's that outlives its menu or swallows
#      a click on another icon; an auto-hiding bar not kept shown under its popout, a press on the bar that a held popout never hears of, or a bar window that does not say where it ends; an island
#      file knowing of any of this
# Usage: tools/tests/end4pc-static/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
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
header='^// Ported from pctrade/end4-pC fdbcc08 \(GPL-3\.0\), [^;[:space:]][^;]*; caelestia4 changes: [^[:space:]]'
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
if (re.search(r'property: "progress"|Behavior on', morph) or re.findall(r"root\.progress = ([^;\n]*)", morph) != ["motion.value"]
        or len(re.findall(r"^    SpringValue \{", morph, re.M)) != 1):
    bad.append("  IslandMorph.qml: something besides the one spring drives the shape")
for f in ("IslandMorph.qml", "DynamicIsland.qml", "DiViewSwitch.qml"):
    if re.search(r"\bduration: (?!End4PcAppearance\.ms\()", code(f)):
        bad.append(f"  {f}: an animation that doesn't follow Nexus' Animation duration (End4PcAppearance.ms)")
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

# 13. Caelestia's popouts from the bar's buttons
if hits=$(D="$D" python3 - <<'PY'
import glob, os, re, sys
d = os.environ["D"]
def raw(f):
    return open(f"{d}/{f}", encoding="utf-8").read()
def code(f):
    return re.sub(r"//[^\n]*", "", raw(f))
bad = []
hook = code("bar/CaelestiaPopoutHover.qml")
ctl = code("bar/PopoutControl.qml")
# the hook is a HoverHandler and nothing that could take a press
types = re.findall(r"\b([A-Z]\w*) \{", hook)
if not re.search(r"^HoverHandler \{$", hook, re.M) or sorted(set(types)) != ["Binding", "HoverHandler", "Timer"]:
    bad.append(f"  CaelestiaPopoutHover.qml: more than a HoverHandler with a timer and a binding ({sorted(set(types))})")
for word in ("MouseArea", "TapHandler", "DragHandler", "PointHandler", "WheelHandler", "acceptedButtons", "grabPermissions", "blocking",
             "onPressed", "onClicked", "onTapped", "onWheel"):
    if re.search(rf"\b{word}\b", hook):
        bad.append(f"  CaelestiaPopoutHover.qml: {word} (the hook must not be able to take a press)")
if not re.search(r"Component\.onDestruction: PopoutControl\.drop\(root\.owner, root\.heldScreen\)", hook):
    bad.append("  CaelestiaPopoutHover.qml: a destroyed hook leaves its popout open")
if "readonly property bool tipHold: root.live && (!root.settled || (root.owns && root.wantName === root.heldName && root.wantAnchor === root.heldAnchor))\n" not in hook \
        or "readonly property bool live: PopoutControl.active && PopoutControl.maps(root.widgetName)\n" not in hook \
        or "enabled: root.live\n" not in hook:
    bad.append("  CaelestiaPopoutHover.qml: live without PopoutControl.active, or a tooltip held back while the popout is not this item's")
m = re.search(r"readonly property Timer retry: Timer \{(.*?)\n    \}", hook, re.S)
if not m or "running: root.live && root.over && root.wantName !== \"\" && !root.holding\n" not in m.group(1) or hook.count("Timer {") != 1:
    bad.append("  CaelestiaPopoutHover.qml: a timer that runs with no refused hover to ask again for")
group = code("bar/BarGroup.qml")
content = code("bar/BarContent.qml")
if len(re.findall(r"CaelestiaPopoutHover \{", group)) != 1 or "widgetName: root.widgetName\n" not in group or "widget: root.loadedWidget\n" not in group:
    bad.append("  BarGroup.qml: no hover hook on the group's item")
for side in ("Left", "Right"):
    if not re.search(rf"id: di{side}Widget\b.*?CaelestiaPopoutHover \{{\s*widgetName: root\.conf\.dynamicIsland\.{side.lower()}Widget\s*"
                     rf"widget: di{side}Widget\.item\s*\}}", content, re.S):
        bad.append(f"  BarContent.qml: the island's {side.lower()} widget has no hover hook")
users = sorted(os.path.relpath(f, d) for f in glob.glob(f"{d}/**/*.qml", recursive=True)
               if re.search(r"\bCaelestiaPopoutHover \{", re.sub(r"//[^\n]*", "", open(f, encoding="utf-8").read())))
if users != ["bar/BarContent.qml", "bar/BarGroup.qml"]:
    bad.append(f"  the hover hook is made in {users} (only BarGroup and BarContent's island widgets)")
# the map: names Caelestia has, ids the bar draws, part items that answer
names_file = f"{d}/../caelestia/bar/popouts/PopoutNames.qml"
m = re.search(r"readonly property list<string> names: \[([^\]]*)\]", open(names_file, encoding="utf-8").read())
names = set(re.findall(r'"(\w+)"', m.group(1))) if m else set()
m = re.search(r"readonly property var itemPopouts: \(\{(.*?)\}\)", ctl, re.S)
item_map = dict(re.findall(r'"(\w+)": "(\w+)"', m.group(1))) if m else {}
m = re.search(r"readonly property list<string> partItems: \[([^\]]*)\]", ctl)
parts = re.findall(r'"(\w+)"', m.group(1)) if m else []
m = re.search(r"readonly property var itemFiles: \(\{(.*?)\}\)", code("bar/BarControl.qml"), re.S)
files = dict(re.findall(r'"(\w+)": "(\w+\.qml)"', m.group(1))) if m else {}
if not names or not item_map or sorted(parts) != ["systemIcons", "utilButtons"]:
    bad.append(f"  PopoutControl.qml: no map to read (names {len(names)}, items {len(item_map)}, parts {parts})")
for wid, name in sorted(item_map.items()):
    if name not in names:
        bad.append(f"  PopoutControl.itemPopouts: {wid} opens \"{name}\", which Caelestia has no popout for")
    if wid not in files and wid not in ("passwordlessSudo", "aiLimits"):  # (no layout ids: checked below)
        bad.append(f"  PopoutControl.itemPopouts: {wid} is not a bar item")
want = {"activeWindow": "activewindow", "aiLimits": "ailimits", "batteryIndicator": "battery", "bluetooth": "bluetooth", "hyprlandXkbIndicator": "kblayout",
        "networkSpeed": "network", "passwordlessSudo": "passwordlesssudo", "updatesCount": "updates"}
if item_map != want:
    bad.append(f"  PopoutControl.itemPopouts is not the decided mapping: {item_map}")
# the sign of Passwordless sudo: no preset can name it (or leave it out), and both bars place it, only while it is on
if "passwordlessSudo" in files or "passwordlessSudo" in code("End4PcState.qml"):
    bad.append("  passwordlessSudo is a layout id: a preset could name it, or leave it out")
for f in ("bar/BarContent.qml", "verticalBar/VerticalBarContent.qml"):
    if not re.search(r"id: sudoSign\b.*?\n\s*active: CA\.PasswordlessSudo\.active\n.*?widgetName: \"passwordlessSudo\"\n.*?PasswordlessSudoSign \{", code(f), re.S):
        bad.append(f"  {f}: no sign while sudo asks for no password")
# the same for the AI limits, and the adapter that asks the programs is named only once its setting is on: naming it makes it
if "aiLimits" in files or "aiLimits" in code("End4PcState.qml"):
    bad.append("  aiLimits is a layout id: a preset could name it, or leave it out")
for f in ("bar/BarContent.qml", "verticalBar/VerticalBarContent.qml"):
    src = code(f)
    if src.count("AiLimits.") != 1 or not re.search(r"id: limitsSign\b.*?\n\s*active: Config\.options\.ai\.limits\.bar && Config\.options\.policies\.ai === 1 "
                     r"&& CA\.AiLimits\.percent >= 0\n.*?widgetName: \"aiLimits\"\n.*?AiLimitsSign \{", src, re.S):
        bad.append(f"  {f}: no sign of the AI limits, or their adapter is made with the setting off")
answers = {"systemIcons": {"audio", "kblayout", "network", "bluetooth", "battery"}, "utilButtons": {"audio"}}
for wid in parts:
    src = code("bar/" + files.get(wid, "missing.qml")) if wid in files else ""
    m = re.search(r"function caelestiaPopoutAt\(x: real, y: real\): var \{(.*?)\n    \}", src, re.S)
    if not m:
        bad.append(f"  {files.get(wid)}: a part item with no caelestiaPopoutAt(x, y)")
        continue
    said = set(re.findall(r'"([a-z]+)"', m.group(1)))
    if said != answers[wid] or not said <= names:
        bad.append(f"  {files.get(wid)}: caelestiaPopoutAt names {sorted(said)}, wanted {sorted(answers[wid])} (all Caelestia popouts)")
# the tray maps to no popout: its one menu is end-4's (the owner's choice, 2026-12-31)
tray = code("bar/SysTray.qml")
item = code("bar/SysTrayItem.qml")
if "sysTray" in item_map or re.search(r"traymenu|trayName|trayEligible", ctl + tray + item) or re.search(r"caelestiaPopout|popoutHold", tray + item):
    bad.append("  SysTray.qml / SysTrayItem.qml / PopoutControl.qml: a tray icon opens Caelestia's menu popout again, beside its end-4 menu")
# when it is live, what it refuses, what closes it
if "readonly property bool wanted: Config.options.caelestia.presetBarPopouts\n" not in ctl \
        or "readonly property bool active: root.wanted && End4PcState.barActive && !End4PcState.orientationHeld\n" not in ctl:
    bad.append("  PopoutControl.qml: active without the owner's switch, or without an end-4 bar that is really up")
m = re.search(r"function show\(owner: string, name: string, anchor: Item\): bool \{(.*?)\n    \}", ctl, re.S)
body = m.group(1) if m else ""
for need, what in (("if (!root.active || !owner || !anchor)\n            return false;", "not active"),
                   ("GlobalStates.screenLocked || End4PcState.isBarHidden(screenName)", "the lock or a hidden bar"),
                   ("End4PcState.islandExpandedOn(screenName) || End4PcState.islandClosingOn(screenName)", "the island's panel open or shrinking"),
                   ("if (root.openTray?.QsWindow?.window === win)\n            return false;", "an open menu of the tray")):
    if need not in body or body.index(need) > body.index("CA.ShellState.showBarPopout("):
        bad.append(f"  PopoutControl.show: opens in spite of {what}")
for need, what in ((r"onActiveChanged: \{\s*if \(!root\.active\)\s*root\.closeAll\(\"now\"\);", "the switch going off or the bar going"),
                   (r"onEdgeChanged: root\.closeAll\(\"now\"\)", "an edge change"),
                   (r"onOpenTrayChanged: \{\s*if \(root\.openTray\)\s*root\.closeOn\(root\.openTray\.QsWindow\?\.window\?\.screen \?\? null\);", "a menu of the tray opening"),
                   (r"function onIslandExpandedScreensChanged\(\) \{\s*root\.closeWhere\(name => End4PcState\.islandExpandedOn\(name\), \"snap\"\);", "the island opening (at once)"),
                   (r"function onBarHiddenScreensChanged\(\) \{\s*root\.closeWhere\(name => End4PcState\.isBarHidden\(name\), \"now\"\);", "Super+J"),
                   (r"function onScreenLockedChanged\(\) \{\s*if \(GlobalStates\.screenLocked\)\s*root\.closeAll\(\"snap\"\);", "the shell's lock"),
                   (r"function onHyprlockAtChanged\(\) \{\s*root\.closeAll\(\"snap\"\);", "Hyprlock")):
    if not re.search(need, ctl):
        bad.append(f"  PopoutControl.qml: an open popout survives {what}")
if 'readonly property string edge: BarControl.barEdge\n' not in ctl \
        or "Math.max((win.popoutEdge ?? 0) + root.gap, win.popoutReach ?? 0)" not in ctl \
        or "return Math.max(root.barEnd(win), root.dockEnd > 0 ? root.dockEnd + root.gap : 0);" not in ctl or "BarControl.frameInset(root.edge) + (win.margins[root.edge] ?? 0)" not in ctl:
    bad.append("  PopoutControl.qml: the popout does not start past the bar as it is really shown (frame, margin, paint, input), or past a dock on its edge")
# a press on either bar window ends a held popout, and nothing is taken from the press: a PointHandler (it only ever
# watches), beside the focus grab and the Escape of what the tray or the app list has open
watch = code("bar/BarPressWatch.qml")
if re.findall(r"\b([A-Z]\w*) \{", watch) != ["Item", "PointHandler", "HyprlandFocusGrab", "Shortcut"] or "grabPermissions" in watch or "z: 1000\n" not in watch \
        or not re.search(r"if \(press\.active\)\s*PopoutControl\.pressed\(root\.screen, root\.QsWindow\.window, press\.point\.scenePosition\);", watch) \
        or 'CA.ShellState.hideBarPopout(screen, "", "press");' not in ctl \
        or not re.search(r"if \(root\.openTray\)\s*root\.openTray\.barPressed\(win, at\.x, at\.y\);", ctl):
    bad.append("  BarPressWatch.qml: a press on the bar does not reach a held popout or the tray's open menu, or could be taken from the button")
for f in ("bar/Bar.qml", "verticalBar/VerticalBar.qml"):
    if not re.search(r"id: hoverRegion\b.*?BarPressWatch \{\s*screen: barRoot\.screen\s*\}", code(f), re.S):
        bad.append(f"  {f}: a press on the bar does not end the Wi-Fi password step (the bar is inside the drawers' grab)")
# that one grab: there as long as something is open on the bar, and until the press that closed it is over (the keyboard
# goes with it, and a press in a window that loses the keyboard is dropped), with the bar's window in it, so that a press on
# another button reaches it. Noted before the press closes anything
if "readonly property bool grabbing: root.openItem !== null || root.held\n" not in watch \
        or not re.search(r"root\.held = press\.active && root\.openItem !== null;\s*if \(press\.active\)\s*PopoutControl\.pressed\(", watch) \
        or not re.search(r"HyprlandFocusGrab \{\s*active: root\.grabbing\s*windows: \[root\.win\]\.concat\(root\.openItem\?\.menuWindows \?\? \[\]\)\s*"
                         r"onCleared: root\.openItem\?\.closeOpen\(\)\s*\}", watch) \
        or not re.search(r'Shortcut \{\s*sequence: "Escape"\s*context: Qt\.ApplicationShortcut\s*enabled: root\.openItem !== null\s*onActivated: root\.openItem\?\.closeOpen\(\)\s*\}', watch):
    bad.append("  BarPressWatch.qml: the grab of the bar's menus ends under a press, swallows a click on the bar, or Escape closes nothing")
# the bar windows: where they end, and an auto-hiding one stays under its popout
for f in ("bar/Bar.qml", "verticalBar/VerticalBar.qml"):
    src = code(f)
    m = re.search(r"property bool mustShow:(.*?)\n\s*(?://|readonly|property)", raw(f), re.S)
    if not m or "PopoutControl.openOn(barRoot.screen)" not in m.group(1):
        bad.append(f"  {f}: an auto-hiding bar slides away under its open popout")
    if not re.search(r"readonly property real popoutEdge: [^\n]*barContent\.", src) or not re.search(r"readonly property real popoutReach: [^\n]*barContent\.[^\n]*hoverRegionWidth", src):
        bad.append(f"  {f}: the window does not say where the shown bar and its input end")
# the mapped items' end-4 tooltips step aside only through the hook's hold
popup = code("widgets/StyledPopup.qml")
if "property bool caelestiaHeld: false\n" not in popup or not re.search(r"\n    property bool shouldShow: [^;]*?&& !root\.caelestiaHeld\n", popup, re.S):
    bad.append("  StyledPopup.qml: shouldShow ignores caelestiaHeld")
# a popup's window that goes takes the keyboard from the bar's grab: it stays until the grab has ended, and takes no click
if "active: root.shouldShow || root.closing || root.kept\n" not in popup or "item: root.shouldShow ? inputArea : null\n" not in popup \
        or "if (!root.shouldShow && !root.closing && End4PcState.grabWindow === null) root.kept = false\n" not in popup:
    bad.append("  StyledPopup.qml: a popup that closes takes the keyboard from an open menu of the bar, or its kept window takes clicks")
for f, pop in (("bar/BatteryIndicator.qml", "BatteryPopup"), ("bar/Bluetooth.qml", "BluetoothPopup"), ("bar/NetworkSpeed.qml", "NetworkSpeedPopup")):
    src = code(f)
    if "property bool caelestiaPopoutHold: false\n" not in src or not re.search(rf"{pop} \{{[^}}]*?caelestiaHeld: root\.caelestiaPopoutHold\n", src, re.S):
        bad.append(f"  {f}: its {pop} shows beside Caelestia's popout")
icons = code("bar/SystemIcons.qml")
if "property bool caelestiaPopoutHold: false\n" not in icons or not re.search(r"StyledToolTip \{[^}]*?extraVisibleCondition: !root\.caelestiaPopoutHold\n", icons, re.S):
    bad.append("  SystemIcons.qml: a peripheral's tooltip shows beside Caelestia's battery popout")
# a tray icon: a right click is its menu (any click, where it is only a menu), anything else activates, on the click alone,
# and its tooltip is not there beside the menu
click = re.search(r"onClicked: \(event\) => \{(.*?)\n    \}", item, re.S)
if re.sub(r"\s+", " ", click.group(1) if click else "").strip() != (
        "const wantsMenu = item.hasMenu && (event.button === Qt.RightButton || item.onlyMenu); const wasShown = root.menuShown; "
        "if (wasShown) menu.item.close(); if (!wantsMenu) { item.activate(); root.activated(); } else if (!wasShown) menu.open();") \
        or item.count("activate()") != 1 or item.count("menu.open()") != 1 or "onPressed" in item or "onReleased" in item \
        or "acceptedButtons: Qt.LeftButton | Qt.RightButton\n" not in item or "readonly property bool menuShown: menu.active\n" not in item:
    bad.append("  SysTrayItem.qml: not the decided clicks (right: the menu; left: activate; no menu: activate; only a menu: the menu)")
if "extraVisibleCondition: root.containsMouse && !root.quiet\n" not in item or tray.count("quiet: root.quiet\n") != 2 \
        or "readonly property bool quiet: root.activeMenu !== null || (PopoutControl.openTray !== null && PopoutControl.openTray !== root)\n" not in tray:
    bad.append("  SysTrayItem.qml: no end-4 tooltip on hover, or one over an open menu (the tray's own, or the app list's)")
# what the tray has open, for the bar's grab: there as long as the popup or a menu is (a menu destroyed with its icon turns
# the property null)
if "property QtObject activeMenu: null\n" not in tray or "readonly property bool grabbing: root.trayOverflowOpen || root.activeMenu !== null\n" not in tray \
        or "readonly property var menuWindows: [trayOverflowLayout.QsWindow?.window, root.activeMenu]\n" not in tray \
        or not re.search(r"function closeOpen\(\) \{\s*root\.trayOverflowOpen = false\s*root\.closeMenu\(\)\s*\}", tray) or "FocusGrab" in tray \
        or tray.count("onMenuOpened: (qsWindow) => root.menuOpened(qsWindow)\n") != 2 or tray.count("onMenuClosed: (qsWindow) => root.menuClosed(qsWindow)\n") != 2:
    bad.append("  SysTray.qml: the grab outlives the menu, ends with the popup still open, or has a menu outside it")
# the bar's app list: a right click is the dock's menu, for a pinned and for a running app, and only that menu pins. The
# menu takes its side from the edge it is told (the dock's own when it isn't), and leaves the grab to the bar's window
apps = code("bar/DocktoPanel.qml")
menu = code("widgets/DockContextMenu.qml")
if "togglePin" in apps or len(re.findall(r"altAction:\s*\(\) => \{\s*root\.toggleMenu\(", apps)) != 2:
    bad.append("  DocktoPanel.qml: a right click on an app does not open its menu, or pins without it")
if not re.search(r"DockContextMenu \{[^}]*?\bedge: BarControl\.barEdge\n[^}]*?\bownGrab: false\n", apps) \
        or "property string edge: DockStyle.position\n" not in menu or menu.count("DockStyle.") != 1 \
        or "readonly property var menuWindows: [menu.window]\n" not in apps or "function closeOpen() { menu.close() }\n" not in apps \
        or not re.search(r"HyprlandFocusGrab \{\s*active: root\.ownGrab\s*windows: \[contextPopup\]\n", menu):
    bad.append("  DocktoPanel.qml / DockContextMenu.qml: the menu opens by the dock's edge, or its grab swallows a click on the bar")
# the island files know nothing of it
for f in sorted(glob.glob(f"{d}/bar/Di[A-Z]*.qml") + glob.glob(f"{d}/bar/Island*.qml") + [f"{d}/bar/DynamicIsland.qml"]):
    if re.search(r"PopoutControl|CaelestiaPopoutHover|caelestiaPopout|BarPopout", open(f, encoding="utf-8").read()):
        bad.append(f"  {os.path.basename(f)}: an island file reaches for the popouts")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
); then ok "Caelestia's popouts from the bar: a hover-only hook on every item, the decided map, live and closed by the right things, tooltips held back only through it"
else bad "Caelestia's popouts from the bar's buttons:"$'\n'"$hits"; fi

# 14. a player with nothing loaded: the card follows the pill
if hits=$(D="$D" python3 - <<'PY'
import os, re, sys
bar = os.environ["D"] + "/bar/"
pill = open(bar + "DynamicIsland.qml", encoding="utf-8").read()
card = open(bar + "IslandPanelContent.qml", encoding="utf-8").read()
rule = r"readonly property bool %s: (root\.activePlayer !== null\s*&& \(\(root\.activePlayer\.trackTitle \?\? \"\"\) !== \"\" \|\| root\.activePlayer\.isPlaying\))"
a, b = re.search(rule % "hasMedia", pill), re.search(rule % "playerLoaded", card)
bad = []
if not a or not b or re.sub(r"\s+", " ", a[1]) != re.sub(r"\s+", " ", b[1]):
    bad.append("  the card's playerLoaded is not the pill's hasMedia")
if "active: root.activePlayer !== null && root.showPlayer\n" not in card:
    bad.append("  IslandPanelContent.qml: the player section shows for an empty player")
if not re.search(r"property bool showPlayer: false\n", card) or "running: root.live && root.showPlayer && !root.playerLoaded\n" not in card:
    bad.append("  IslandPanelContent.qml: the section goes in the gap between two tracks")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
); then ok "the card shows a player only when the pill would, and keeps it between two tracks"
else bad "an empty player in the card:"$'\n'"$hits"; fi

if [[ $fail -eq 0 ]]; then echo "end4pc-static tests: OK"; else echo "end4pc-static tests: FAILED"; fi
exit $fail
