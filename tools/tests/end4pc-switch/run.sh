#!/usr/bin/env bash
# caelestia4: the Caelestia side of the switch between the two bars (docs/dev/preset-bar-2026-12-20/plan.md D1, PR4).
# While a preset's end-4 bar is up, Caelestia's bar, frame, edges and exclusive zones are gone, and only one thing
# decides that: End4PcState.caelestiaHidden (the end-4 side reads End4PcState.barActive, with a gap between them). Static checks only (reads files, runs nothing). Fails when:
#   1. a hide point (the bar, the frame, the exclusion zones, the input regions, the edge hovers, the drawer contents
#      that clamp on the frame, the desktop widgets and visualiser) does not read End4PcState.caelestiaHidden
#   2. one of the branches is gone: the bar's instant "end4" state, the frame scaled by frameHiddenProg (no Behavior),
#      the zones at 0, no edge strip, the edge hovers off, the open-in-shortcut-mode API, the fullscreen path that
#      closes the drawers, the switch clearing the old bar's hover and popouts; or an inset that no longer reduces to
#      the pre-PR4 value with the reserved edges at 0; or the lock screen's widgets ignoring the switch
#   3. something else gates either side: panelFamily read outside End4PcState, End4PcState.ported / hasItems /
#      dockActive read by the Caelestia side, or the preset's end4pc block read there; or a drawer content file still
#      clamps on the raw border.thickness
#   4. End4PcState.ported is not false (the gate stays shut until the end-4 bar is ported and wired in)
# Usage: tools/tests/end4pc-switch/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
command -v python3 >/dev/null || { echo "skip: python3 is not installed"; exit 0; }
python3 -I - <<'PY'
import os, re, sys
fail = 0
def check(cond, msg):
    global fail
    print(("ok" if cond else "FAIL") + ": " + msg)
    if not cond:
        fail = 1

II = "dots/.config/quickshell/ii/"
C = II + "modules/caelestia/"
def read(p):
    return open(p, encoding="utf-8").read()
def code(text):
    # comments out, so a note that merely names something does not count as reading it
    return re.sub(r"//[^\n]*", "", text)

GATE = "E4PC.End4PcState.caelestiaHidden"
IMPORT = re.compile(r"^import qs\.modules\.end4pc as E4PC\b", re.M)

# 1. every hide point reads the gate (through the E4PC import)
hide_points = [
    "bar/BarWrapper.qml", "drawers/ContentWindow.qml", "drawers/Exclusions.qml", "drawers/Regions.qml",
    "drawers/Interactions.qml", "background/Background.qml", "background/Visualiser.qml",
    "assistant/Wrapper.qml", "dashboard/Content.qml", "launcher/Content.qml", "launcher/Wrapper.qml",
    "launcher/WallpaperList.qml", "notifications/Content.qml", "osd/Content.qml", "session/Content.qml",
    "sidebar/Wrapper.qml", "utilities/Wrapper.qml", "utilities/RecordingDeleteModal.qml",
]
src = {f: read(C + f) for f in hide_points}
missing = [f for f in hide_points if GATE not in code(src[f]) or not IMPORT.search(src[f])]
check(not missing, f"every hide point ({len(hide_points)} files) reads End4PcState.caelestiaHidden"
      + (": missing in " + ", ".join(missing) if missing else ""))

# 2. the branches
bw = code(src["bar/BarWrapper.qml"])
check("readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden" in bw, "BarWrapper: end4BarActive is the gate")
check(re.search(r"property int exclusiveZone: end4BarActive \? 0 :", bw), "BarWrapper: no exclusive zone while the end-4 bar is up")
check(re.search(r"property bool shouldBeVisible: !end4BarActive &&", bw), "BarWrapper: not shown while the end-4 bar is up")
check(re.search(r"property int clampedWidth: end4BarActive \? 0 :", bw), "BarWrapper: no 2 px hover strip either")
m = re.search(r"\n    states: \[(.*?)\n    \]\n", bw, re.S)
states = m.group(1) if m else ""
first = re.search(r'name: "(\w+)"', states)
check(first and first.group(1) == "end4" and "when: root.end4BarActive" in states
      and re.search(r'name: "end4".*?root\.implicitWidth: 0', states, re.S),
      'BarWrapper: the "end4" state comes first and takes the width to 0')
m = re.search(r"\n    transitions: \[(.*?)\n    \]\n", bw, re.S)
check(m and "end4" not in m.group(1) and '"*"' not in m.group(1),
      "BarWrapper: no transition into or out of the end4 state (the switch is instant, never both bars at once)")
check(re.search(r"Loader \{\s*id: content.*?active: root\.shouldBeVisible", bw, re.S),
      "BarWrapper: the bar's content is unloaded while hidden")

cw = code(src["drawers/ContentWindow.qml"])
check("readonly property real frameHiddenProg: E4PC.End4PcState.caelestiaHidden ? 1 : 0" in cw,
      "ContentWindow: frameHiddenProg comes from the gate alone")
check("Behavior on frameHiddenProg" not in cw, "ContentWindow: the frame goes at once (no Behavior on frameHiddenProg)")
for prop in ("borderThickness", "borderRounding", "screenRounding", "shadowOpacity", "borderLayoutThickness"):
    check(re.search(r"readonly property real " + prop + r": [^\n]*\(1 - frameHiddenProg\)\n", cw),
          f"ContentWindow: {prop} goes to 0 with the frame")
check("sdfBorderOffset: 2 * Math.max(fsTransitionProg, frameHiddenProg)" in cw,
      "ContentWindow: the SDF offset still hides the frame's edge when it is hidden")
m = re.search(r"onHasFullscreenChanged: \{(.*?)\n    \}", cw, re.S)
check(m and all(x in m.group(1) for x in ("screenState.launcher = false", "screenState.session = false",
      "screenState.dashboard = false", "screenState.assistant = false", "panels.popouts.close()")),
      "ContentWindow: the fullscreen path still closes the drawers")
check(re.search(r"BlobInvertedRect \{\s*(//[^\n]*\s*)?visible: root\.borderThickness > 0 \|\| bar\.implicitWidth > 0",
      src["drawers/ContentWindow.qml"]), "ContentWindow: the frame's blob is not drawn at zero size")
for edge in ("Top", "Bottom", "Left", "Right"):
    check(f"readonly property real reserved{edge}: E4PC.End4PcState.reserved{edge}" in cw,
          f"ContentWindow: drawers move in by the end-4 {edge.lower()} edge")
check("x: panel.x + root.insetLeft" in cw and "y: panel.y + root.insetTop" in cw,
      "ContentWindow: the drawer backgrounds follow the insets")

ex = code(src["drawers/Exclusions.qml"])
check("readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden" in ex, "Exclusions: end4BarActive is the gate")
check("exclusiveZone: root.end4BarActive ? 0 : root.bar.exclusiveZone" in ex, "Exclusions: the bar side reserves nothing")
check("exclusiveZone: root.end4BarActive ? 0 : contentItem.Config.border.thickness" in ex,
      "Exclusions: the other three frame edges reserve nothing")
check(len(re.findall(r"exclusiveZone:", ex)) == 2, "Exclusions: no other exclusive zone")

rg = code(src["drawers/Regions.qml"])
check("readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden" in rg, "Regions: end4BarActive is the gate")
check("clampedThickness: end4BarActive ? 0 :" in rg and "edgePadding: end4BarActive ? 0 : win.dragMaskPadding" in rg
      and "borderThickness: win.contentItem.Config.border.thickness * (end4BarActive ? 0 : 1)" in rg,
      "Regions: no edge strip, no drag margin and no frame while the end-4 bar is up")
check("win.dragMaskPadding" not in rg.replace("edgePadding: end4BarActive ? 0 : win.dragMaskPadding", ""),
      "Regions: the drag margin is only read through the gated edgePadding")

it = code(src["drawers/Interactions.qml"])
check("readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden" in it, "Interactions: end4BarActive is the gate")
for what, pat in [
    ("the bar's hover", r"if \(!end4BarActive && !screenState\.bar && Config\.bar\.showOnHover"),
    ("the bar's drag", r"if \(!end4BarActive && pressed && dragStart\.x < bar\.clampedWidth\)"),
    ("the sidebar's drag", r"const showSidebar = !end4BarActive && pressed"),
    ("the sidebar's corner hover", r"if \(!end4BarActive && Config\.sidebar\.showOnHover"),
    ("the sidebar's hover", r"const showSidebarHover = !end4BarActive &&"),
    ("the launcher's hover and drag", r"if \(end4BarActive\) \{[^}]*\} else if \(Config\.launcher\.showOnHover\)"),
    ("the utilities' hover opening", r"const showUtilities = inBottomPanel\(panels\.utilities, x, y, true\) && \(!end4BarActive \|\| screenState\.utilities\);"),
    ("the bar popouts", r"if \(!end4BarActive && x < bar\.implicitWidth\)"),
    ("the bar's wheel", r"if \(!end4BarActive && event\.x < bar\.implicitWidth\)"),
]:
    check(re.search(pat, it), f"Interactions: {what} is off while the end-4 bar is up")
check(re.search(r"!inUtilitiesArea \|\| root\.end4BarActive", it) and re.search(r"!inSidebarArea \|\| root\.end4BarActive", it),
      "Interactions: a drawer opened while the end-4 bar is up is in shortcut mode")
# review D1: utilities is in no focus grab, so the hover hand-over is its only pointer close; it must stay reachable
check(re.search(r"\} else if \(showUtilities\) \{\s*utilitiesShortcutActive = false;", it),
      "Interactions: hovering a shortcut-opened utilities hands it over to hover, so moving away closes it")
# review R2: nothing the Caelestia bar left behind survives the switch
m = re.search(r"onEnd4BarActiveChanged: \{(.*?)\n    \}", it, re.S)
check(m and all(x in m.group(1) for x in ("bar.closeTray();", "bar.isHovered = false;", "popouts.hasCurrent = false;")),
      "Interactions: the switch clears the bar's hover, its popout and its tray menu")
m = re.search(r"function openInShortcutMode\(drawer: string, open: bool\): bool \{(.*?)\n    \}", it, re.S)
body = m.group(1) if m else ""
check(m and all(f"root.{d}ShortcutActive = open" in body for d in ("dashboard", "osd", "utilities", "sidebar"))
      and "default:\n            return false;" in body and "root.screenState[drawer] = open;" in body
      and body.index("ShortcutActive = open") < body.index("root.screenState[drawer] = open"),
      "Interactions: openInShortcutMode sets the shortcut flag first, and only for its own drawers")
ss = code(read(C + "adapters/ShellState.qml"))
check(re.search(r"function openInShortcutMode\(screen: ShellScreen, drawer: string, open: bool\): bool \{\s*"
                r"const wrapper = componentsFor\(screen\)\?\.interactionWrapper;\s*"
                r"return wrapper \? wrapper\.openInShortcutMode\(drawer, open\) : false;", ss)
      and "function toggleInShortcutMode(screen: ShellScreen, drawer: string): bool" in ss,
      "ShellState: openInShortcutMode / toggleInShortcutMode for the end-4 bar's buttons")

# review T1: with the reserved edges at 0 (end-4 bar off) every inset reduces to what was there before PR4: the frame
# as drawn (the animated borderThickness, not borderLayoutThickness) and the Caelestia bar's width on the left
for edge in ("Top", "Bottom", "Right"):
    check(f"readonly property real inset{edge}: borderThickness + reserved{edge}\n" in cw,
          f"ContentWindow: inset{edge} is the drawn frame plus the reserved edge")
check("readonly property real insetLeft: bar.implicitWidth + reservedLeft\n" in cw,
      "ContentWindow: insetLeft is the Caelestia bar plus the reserved edge")
check(all(f"inset{e}: root.inset{e}" in cw for e in ("Top", "Bottom", "Left", "Right")),
      "ContentWindow: Panels gets all four insets")
pn = code(read(C + "drawers/Panels.qml"))
check(all(f"anchors.{e.lower()}Margin: inset{e}" in pn for e in ("Top", "Bottom", "Left", "Right"))
      and not re.search(r"\n    anchors\.margins", pn), "Panels: laid out by exactly the four insets")
check("readonly property real insetTop: borderThickness + reservedTop\n" in it
      and "readonly property real insetLeft: bar.implicitWidth + reservedLeft\n" in it,
      "Interactions: its insets are Panels' (frame or bar, plus the reserved edge)")
check("x: panel.x + root.bar.implicitWidth + root.win.reservedLeft" in rg
      and "y: panel.y + root.borderThickness + root.win.reservedTop" in rg,
      "Regions: a drawer's input area sits where Panels puts the drawer")

# review D2: the lock screen's preset widgets sit where the desktop's do (Background.qml), both bars considered
lb = read(II + "modules/ii/lock/LockBackdrop.qml")
lbc = code(lb)
check(IMPORT.search(lb) and "readonly property real frame: root.borderThickness * (E4PC.End4PcState.caelestiaHidden ? 0 : 1)" in lbc
      and all(f"anchors.{e.lower()}Margin: frame + E4PC.End4PcState.reserved{e}" in lbc for e in ("Top", "Bottom", "Right"))
      and "anchors.leftMargin: E4PC.End4PcState.caelestiaHidden ? E4PC.End4PcState.reservedLeft :" in lbc
      and "anchors.margins" not in lbc,
      "LockBackdrop: the preset widgets keep clear of the bar that is up, as on the desktop")

# 3. nothing else gates either side
qml = []
for root, _, files in os.walk(II):
    qml += [os.path.join(root, f) for f in files if f.endswith(".qml")]
state = II + "modules/end4pc/End4PcState.qml"
config = II + "modules/common/Config.qml"
pf = [p for p in qml if p not in (state, config) and re.search(r"\bpanelFamily\b", code(read(p)))]
check(not pf, "panelFamily is read only by End4PcState" + (": also " + ", ".join(pf) if pf else ""))
allowed = {"caelestiaHidden", "reservedTop", "reservedBottom", "reservedLeft", "reservedRight"}
other, end4cfg, rawclamp = [], [], []
for p in qml:
    if not p.startswith(C):
        continue
    t = code(read(p))
    for mem in re.findall(r"End4PcState\.(\w+)", t):
        if mem not in allowed:
            other.append(f"{p[len(C):]}: End4PcState.{mem}")
    if re.search(r"options\.end4pc\b", t):
        end4cfg.append(p[len(C):])
check(not other, "the Caelestia side reads only End4PcState.caelestiaHidden and the reserved edges"
      + (": " + "; ".join(sorted(set(other))) if other else ""))
check(not end4cfg, "the Caelestia side never reads the preset's end4pc block" + (": " + ", ".join(end4cfg) if end4cfg else ""))
contents = ["assistant/Wrapper.qml", "dashboard/Content.qml", "launcher/Content.qml", "launcher/Wrapper.qml",
            "launcher/WallpaperList.qml", "notifications/Content.qml", "osd/Content.qml", "session/Content.qml",
            "sidebar/Wrapper.qml", "utilities/Wrapper.qml", "utilities/RecordingDeleteModal.qml"]
for f in contents:
    t = code(src[f])
    defs = re.findall(r"readonly property real frameThickness: (root\.)?Config\.border\.thickness \* \(E4PC\.End4PcState\.caelestiaHidden \? 0 : 1\)\n", t)
    rest = re.sub(r"readonly property real frameThickness: [^\n]*\n", "", t)
    if len(defs) != 1 or "Config.border.thickness" in rest:
        rawclamp.append(f)
check(not rawclamp, "the drawer contents clamp on the frame as drawn (frameThickness), never the raw border.thickness"
      + (": " + ", ".join(rawclamp) if rawclamp else ""))

# 4. still shut in this change
st = read(state)
check(re.search(r"^    readonly property bool ported: false$", st, re.M), "End4PcState.ported is false")
check(re.search(r"readonly property bool wanted: root\.ported &&", st), "End4PcState.wanted needs ported")
# one bar at a time, also while switching: the end-4 side needs end4Up (set switchGap ms after `wanted`), the Caelestia
# side stays hidden while the end-4 side is up or was up less than switchGap ms ago
check(re.search(r"readonly property bool barActive: root\.end4Up && root\.wanted\n", st), "End4PcState.barActive waits for end4Up")
check(re.search(r"readonly property bool caelestiaHidden: root\.wanted \|\| root\.end4Up \|\| root\.caelestiaHeld\n", st),
      "End4PcState.caelestiaHidden covers the switch both ways")
check(re.search(r"onTriggered: root\.end4Up = root\.wanted", st) and re.search(r"onTriggered: root\.caelestiaHeld = false", st)
      and re.search(r"readonly property int switchGap: [1-9][0-9]{2}\n", st), "End4PcState: both switch timers, a gap of 100-999 ms")
for edge in ("Top", "Bottom", "Left", "Right"):
    check(re.search(rf"readonly property int reserved{edge}: root\.barActive \? .* : 0\n", st),
          f"End4PcState.reserved{edge} is 0 while the end-4 bar is off")

print("end4pc-switch: " + ("FAILED" if fail else "passed"))
sys.exit(fail)
PY
