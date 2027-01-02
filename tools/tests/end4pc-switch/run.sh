#!/usr/bin/env bash
# caelestia4: the Caelestia side of the switch between the two bars (docs/dev/preset-bar-2026-12-20/plan.md D1, PR4).
# While a preset's end-4 bar is up, Caelestia's bar, frame, edges and exclusive zones are gone, and only one thing
# decides that: End4PcState.caelestiaHidden (the end-4 side reads End4PcState.barActive, with a gap between them). Static checks only (reads files, runs nothing). Fails when:
#   1. a hide point (the bar, the frame, the exclusion zones, the input regions, the edge hovers, the drawer contents
#      that clamp on the frame, the desktop widgets and visualiser) does not read End4PcState.caelestiaHidden
#   2. one of the branches is gone: the bar's instant "end4" state, the frame scaled by frameHiddenProg (no Behavior),
#      the zones at 0 (or, while the end-4 bar is up, the end-4 frame's own edge, from frame/FrameEdge.qml loaded
#      only then), no edge strip, the edge hovers off, the open-in-shortcut-mode API, the fullscreen path that
#      closes the drawers, the switch clearing the old bar's hover and popouts; or an inset that no longer reduces to
#      the pre-PR4 value with the reserved edges at 0; or the lock screen's widgets ignoring the switch
#   3. something else gates either side: panelFamily read outside End4PcState, End4PcState.ported / hasItems /
#      dockActive read by the Caelestia side, or the preset's end4pc block read there; or a drawer content file still
#      clamps on the raw border.thickness; or End4PcState.nexusSummary (Nexus' read-only view of the preset's bar)
#      read anywhere but under modules/caelestia/nexus
#   4. End4PcState.ported is not true (on since the end-4 bar is ported and wired in), or the end-4 side's own switch
#      points are gone: CaelestiaFamily's horizontal and vertical bar on End4PcState.horizontalBarActive /
#      verticalBarActive (barActive plus the orientation, a gap between them), either bar without IPC, shortcuts or a
#      lock gate, the dock's loader last and on End4PcState.dockActive alone (which needs barActive: never a dock beside
#      the Caelestia bar), no window or loader of the frame's own (it is drawn in Caelestia's exclusion windows, mapped at
#      start, so outside the bar: exclusive zones stack in mapping order) and shown only with barActive, and
#      KeybindBridge's Super+J / barOpen / barClose / "bar" IPC branching on End4PcState.barActive
#   5. the dynamic island's hold-back is not one gate: Caelestia's OSD drawer (osd/Wrapper.qml shouldBeActive) and its
#      notification popups (notifications/Content.qml, the popup list's model) must read End4PcState.islandHoldsOn (with
#      their screen and their showOverFullscreen) and nothing else of the end-4 side for it, islandHoldsOn must be
#      islandShown plus "this screen's bar not hidden, not under a fullscreen window Caelestia's drawers go over", and
#      islandShown must stay "the horizontal end-4 bar is up with the island, not hidden by Super+J on every screen, not
#      auto-hiding" and be read only there and by the island (which shows the OSD and popups only then: never both);
#      or the island takes its OSD or notifications from anywhere but Caelestia's adapters, runs its session strip
#      (DiSession) through anything but end-4's Session lock/suspend and Caelestia's session commands, or puts a
#      notification before the OSD; or the island is not on every horizontal end-4 bar (dynamicIslandEnabled)
#   6. the Caelestia dashboard can open while a preset's end-4 bar is up (the owner's rule, 2026-12-21): Interactions
#      must refuse and clear screenState.dashboard on end4BarActive (one place for every writer), dashboard/Wrapper.qml
#      must not draw then, KeybindBridge's Super+M / mediaControlsOpen / mediaControlsClose and the mediaControls IPC
#      must go to the island (End4PcState.setFocusedIslandExpanded) while barActive, and nothing under modules/end4pc
#      may open the dashboard
#   7. Caelestia's bar popouts opened from the end-4 bar's buttons (docs/dev/end4-popouts-2026-12-21) change the
#      Caelestia bar's own: the popout wrapper's geometry must be upstream's expressions unless Wrapper.barDriven, which
#      only the end-4 driver's opening sets and the finished close clears; that driver (drawers/BarPopoutDriver.qml) must
#      refuse unless `active`, which Interactions binds to end4BarActive and nothing else, and be the only writer of its
#      `owner`; Interactions' two hover branches for the Caelestia bar's popouts must still be there, behind an `owner`
#      that is only ever set while the end-4 bar is up; the input region and the background must take the end-4 kind
#      only on the wrapper's barGeom; the focus grab must cover the Wi-Fi password step only for the end-4 driver; and
#      Content.qml's tray list and PopoutNames must be one rule
# Usage: tools/tests/end4pc-switch/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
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
check(re.search(r"property bool (shouldBeVisible|wantVisible): !end4BarActive &&", bw), "BarWrapper: not shown while the end-4 bar is up")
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
check(re.search(r"Loader \{\s*id: content.*?active: root\.(shouldBeVisible|wantVisible)", bw, re.S) and re.search(r"property bool (shouldBeVisible|wantVisible): !end4BarActive &&", bw),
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
check(re.search(r'side: "left"\s*caelestiaZone: root\.bar\.exclusiveZone', ex)
      and "property int caelestiaZone: contentItem.Config.border.thickness" in ex
      and all(f'side: "{e}"' in ex for e in ("top", "right", "bottom")),
      "Exclusions: with the Caelestia bar up, the bar side reserves the bar and the other three edges the frame")
check("exclusiveZone: root.end4BarActive ? (zoneWindow.frameEdge?.zone ?? 0) : zoneWindow.caelestiaZone" in ex,
      "Exclusions: while the end-4 bar is up, an edge reserves only the end-4 frame's own edge (0 without one)")
check(len(re.findall(r"exclusiveZone:", ex)) == 1, "Exclusions: no other exclusive zone")
# The end-4 frame lives in these windows (no windows of its own: each mapped window costs memory). Loaded only behind the
# gate, it alone decides whether its strip shows (only with barActive), and the window keeps its 1 px, input-less shape
# otherwise
check(re.search(r"active: root\.end4BarActive\s*sourceComponent: E4PCFrame\.FrameEdge \{", ex)
      and "readonly property bool frameShown: root.end4BarActive && (zoneWindow.frameEdge?.shown ?? false)" in ex
      and "item: root.end4BarActive ? (zoneWindow.frameEdge?.inputItem ?? null) : null" in ex
      and "implicitWidth: !zoneWindow.horizontal && zoneWindow.frameShown ? zoneWindow.frameEdge.drawn : 1" in ex
      and "implicitHeight: zoneWindow.horizontal && zoneWindow.frameShown ? zoneWindow.frameEdge.drawn : 1" in ex
      and all(re.search(rf"{a}: zoneWindow\.side === \"{a}\" \|\| \((!)?zoneWindow\.horizontal && zoneWindow\.frameShown\)", ex)
              for a in ("left", "right", "top", "bottom")),
      "Exclusions: the end-4 frame's edge is loaded only behind the gate; without it each window is the old 1 px one")
fe = code(read(II + "modules/end4pc/frame/FrameEdge.qml"))
check("readonly property bool shown: End4PcState.barActive && BarControl.frameVisibleFor(root.side)" in fe
      and "PanelWindow" not in fe and "frameReady" not in fe,
      "FrameEdge: shown only with barActive and the bar's frame visibility, and no window of its own")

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
      and all(f"anchors.{e.lower()}Margin: root.snapToDevice(frame + E4PC.End4PcState.reserved{e})" in lbc for e in ("Top", "Bottom", "Right"))
      and "anchors.leftMargin: root.snapToDevice(E4PC.End4PcState.caelestiaHidden ? E4PC.End4PcState.reservedLeft :" in lbc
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
# the OSD drawer and the notification popups also read the island gate (checked in 5), and nothing else does
ISLAND_HOLDERS = (C + "osd/Wrapper.qml", C + "notifications/Content.qml")
ISLAND = II + "modules/end4pc/bar/DynamicIsland.qml"
other, end4cfg, rawclamp = [], [], []
for p in qml:
    if not p.startswith(C):
        continue
    t = code(read(p))
    for mem in re.findall(r"End4PcState\.(\w+)", t):
        # KeybindBridge sends Super+J to whichever bar is up: it reads barActive and calls the end-4 bar's per-screen
        # hide (checked in 4). It also sends Super+M (the mediaControls names) to the island's expanded panel while the
        # end-4 bar is up, and Ctrl+Alt+Delete (the session names) to the island's session strip when the island takes
        # it (checked in 6): the two entry points End4PcState offers for that, nothing that gates
        # Nexus shows the preset's bar read-only (Panels > Preset bar, Bar in use, the OSD and pop-up notes) through
        # End4PcState.nexusSummary alone: a summary that gates nothing, allowed under modules/caelestia/nexus only
        if mem not in allowed and not (p == C + "KeybindBridge.qml" and mem in ("barActive", "setFocusedBarHidden",
                                                                                 "setFocusedIslandExpanded", "setFocusedIslandSession")) \
                and not (p in ISLAND_HOLDERS and mem == "islandHoldsOn") \
                and not (p.startswith(C + "nexus/") and mem == "nexusSummary"):
            other.append(f"{p[len(C):]}: End4PcState.{mem}")
    if re.search(r"options\.end4pc\b", t):
        end4cfg.append(p[len(C):])
check(not other, "the Caelestia side reads only End4PcState.caelestiaHidden and the reserved edges"
      + (": " + "; ".join(sorted(set(other))) if other else ""))
# the summary stays a read-only view for Nexus: declared once, read-only, and read nowhere else (never a gate)
summary_readers = [p[len(II):] for p in qml if p != state and not p.startswith(C + "nexus/")
                   and re.search(r"\bnexusSummary\b", code(read(p)))]
check(len(re.findall(r"^    readonly property var nexusSummary: \{$", read(state), re.M)) == 1 and not summary_readers,
      "End4PcState.nexusSummary: one read-only summary, read only by Nexus"
      + (": also " + ", ".join(summary_readers) if summary_readers else ""))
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

# 4. switched on: ported, and the end-4 side's own switch points
st = read(state)
check(re.search(r"^    readonly property bool ported: true$", st, re.M), "End4PcState.ported is true")
m = re.search(r"readonly property bool carried: ([^\n]*\n[^\n]*)\n", st)
check(m and "vertical" not in m.group(1),
      "End4PcState.carried: a vertical preset gets an end-4 bar too (the orientation only picks which one loads)")
check(re.search(r"readonly property bool horizontalBarActive: root\.barActive && !root\.orientationHeld && !root\.settledVertical\n", st)
      and re.search(r"readonly property bool verticalBarActive: root\.barActive && !root\.orientationHeld && root\.settledVertical\n", st)
      and re.search(r"readonly property bool vertical: Config\.options\.end4pc\.bar\.vertical\n", st)
      and re.search(r"onVerticalChanged: \{[\s\S]*?root\.orientationHeld = true;\s*orientationTimer\.restart\(\);", st)
      and re.search(r"id: orientationTimer\s*interval: root\.switchGap\s*onTriggered: \{\s*root\.settledVertical = root\.vertical;"
                    r"\s*root\.orientationHeld = false;", st)
      and len(re.findall(r"root\.settledVertical = ", st)) == 2,
      "End4PcState: the horizontal and the vertical bar each need barActive and the settled orientation (written only "
      "at start and when the switchGap after a change ends), so never both end-4 bars at once")
# The drawers keep the leaving bar's edges through the orientation gap (one move, not out to the edge and back)
check(all(re.search(rf"readonly property int barShown{e}: root\.orientationHeld \? root\.heldReserved\.{e.lower()} : "
                    rf"root\.barReserved{e}\n", st) for e in ("Top", "Bottom", "Left", "Right")),
      "End4PcState: during the orientation gap the reserved edges stay the leaving bar's")
fam = code(read(II + "panelFamilies/CaelestiaFamily.qml"))
loaders = re.findall(r"PanelLoader \{\s*extraCondition: ([^\n]*(?:\n\s*&&[^\n]*)*)\n\s*component: (E4PC\w+\.\w+) \{\}", fam)
want = {"E4PCBar.Bar": "E4PC.End4PcState.horizontalBarActive",
        "E4PCVerticalBar.VerticalBar": "E4PC.End4PcState.verticalBarActive",
        "E4PCDock.Dock": "E4PC.End4PcState.dockActive"}
got = {comp: re.sub(r"\s+", " ", cond).strip() for cond, comp in loaders}
check(got == want, "CaelestiaFamily: the end-4 bars load on End4PcState.barActive only (the horizontal or the "
      "vertical bar by orientation), the dock on End4PcState.dockActive only"
      + ("" if got == want else f": {got}"))
check([comp for _, comp in loaders] == ["E4PCBar.Bar", "E4PCVerticalBar.VerticalBar", "E4PCDock.Dock"],
      "CaelestiaFamily: the dock's loader comes last")
check(len(re.findall(r"\bE4PC(Bar|VerticalBar|Frame|Dock)?\.", fam)) == 6, "CaelestiaFamily: no other end-4 loader or gate")
# the dock is never beside the Caelestia bar: dockActive needs the end-4 bar up (and the dock constant on)
check(re.search(r"readonly property bool dockActive: root\.dockPorted && root\.barActive && Config\.options\.end4pc\.dock\.enable\n", st)
      and re.search(r"^    readonly property bool dockPorted: true$", st, re.M),
      "End4PcState.dockActive needs the end-4 bar up (barActive), the dock constant and the preset's dock.enable")
check(not any(re.search(r"\bframeReady\b", code(read(p))) for p in qml) and not os.path.exists(II + "modules/end4pc/frame/ScreenFrame.qml"),
      "no frame windows to wait for: frameReady and ScreenFrame are gone (the frame is in Caelestia's exclusion windows)")
kb = code(read(C + "KeybindBridge.qml"))
m = re.search(r"function barHidden\(hidden: var\): void \{(.*?)\n    \}", kb, re.S)
check(m and re.search(r"if \(E4PC\.End4PcState\.barActive\)\s*E4PC\.End4PcState\.setFocusedBarHidden\(hidden\);\s*"
                      r"else\s*root\.setDrawer\(\"barHidden\", hidden\);", m.group(1)),
      "KeybindBridge: Super+J goes to the end-4 bar on the focused screen while it is up, else ScreenState.barHidden")
check('setDrawer("barHidden"' not in kb.replace(m.group(1) if m else "", "")
      and len(re.findall(r"root\.barHidden\((\"toggle\"|true|false)\)", kb)) == 6,
      "KeybindBridge: barToggle, barOpen, barClose and the three bar IPC calls all go through barHidden()")
bc = code(read(II + "modules/end4pc/bar/Bar.qml"))
check("IpcHandler" not in bc and "GlobalShortcut" not in bc and "screenLocked" not in bc,
      "end-4 Bar.qml: no IPC or shortcuts of its own, and not unloaded on lock (critique E3)")
check("active: !!barLoader.modelData && !End4PcState.isBarHidden(barLoader.modelData.name)" in bc,
      "end-4 Bar.qml: hidden per screen only by Super+J (and gone with its screen)")
vb = code(read(II + "modules/end4pc/verticalBar/VerticalBar.qml"))
check("IpcHandler" not in vb and "GlobalShortcut" not in vb and "screenLocked" not in vb,
      "end-4 VerticalBar.qml: no IPC or shortcuts of its own (KeybindBridge owns them), and not unloaded on lock")
check("active: !!barLoader.modelData && !End4PcState.isBarHidden(barLoader.modelData.name)" in vb
      and "model: CA.Screens.screens" in vb,
      "end-4 VerticalBar.qml: one per Caelestia screen, hidden per screen only by Super+J")
check(all(re.search(rf'property: "barReserved{e}"\s*value: BarControl\.reservedFor\("{e.lower()}"\)', vb)
          for e in ("Top", "Bottom", "Left", "Right"))
      and "GlobalFocusGrab.addPersistent(barRoot);" in vb and "BarControl.register(barRoot);" in vb
      and "BarControl.unregister(barRoot);" in vb,
      "end-4 VerticalBar.qml: fills the reserved edges (left or right) and joins both focus grabs")
check(vb.count('WlrLayershell.namespace: "quickshell:verticalBar"') == 1
      and '"quickshell:verticalBar" : "quickshell:bar"' in code(read(II + "modules/end4pc/widgets/StyledPopup.qml")),
      "end-4 VerticalBar.qml's layer is quickshell:verticalBar, the namespace StyledPopup looks the vertical bar up by")
cwin = code(read(C + "drawers/ContentWindow.qml"))
check("windows: [root].concat(E4PCBar.BarControl.windowsFor(root.screen))" in cwin,
      "ContentWindow: the end-4 bar's window joins the drawers' focus grab")
check(re.search(r"readonly property bool carried: root\.ported &&", st), "End4PcState.wanted needs ported (through carried)")
# the person's setting is part of the one decision, and nothing else reads it: a preset's bar only with "Use its layout
# too" on, and only once that was decided from what an older version left (preset-import.py --settle-layout)
check(re.search(r"readonly property bool wanted: root\.carried && root\.decided && Config\.options\.background\.usePresetLayout\n", st)
      and re.search(r"readonly property bool decided: Config\.options\.background\.usePresetLayoutDecided\n", st),
      "End4PcState.wanted needs a carried bar, \"Use its layout too\" on, and that setting decided")
layout_readers = [p[len(II):] for p in qml if p not in (state, config) and re.search(r"options\.background\.usePresetLayout", code(read(p)))]
check(not layout_readers, "\"Use its layout too\" is read only by End4PcState (Nexus writes it through its registry id)"
      + (": also " + ", ".join(layout_readers) if layout_readers else ""))
# one bar at a time, also while switching: the end-4 side needs end4Up (set switchGap ms after `wanted`), the Caelestia
# side stays hidden while the end-4 side is up or was up less than switchGap ms ago
check(re.search(r"readonly property bool barActive: root\.end4Up && root\.wanted\n", st), "End4PcState.barActive waits for end4Up")
check(re.search(r"readonly property bool caelestiaHidden: root\.asking \|\| root\.wanted \|\| root\.end4Up \|\| root\.caelestiaHeld\n", st),
      "End4PcState.caelestiaHidden covers the switch both ways, and the moment the setting is being decided")
# while it is being decided neither bar is up, and that ends by itself: the end-4 side never reads `asking`
check(re.search(r"readonly property bool asking: root\.carried && !root\.decided && !root\.askOver\n", st)
      and re.search(r"id: askTimer\s*interval: root\.askLimit\s*onTriggered: root\.askOver = true", st)
      and len(re.findall(r"\broot\.asking\b", st)) == 1,
      "End4PcState.asking: only a carried, undecided bar, over after askLimit ms, and read by caelestiaHidden alone")
check(re.search(r"onTriggered: root\.end4Up = root\.wanted", st) and re.search(r"onTriggered: root\.caelestiaHeld = false", st)
      and re.search(r"readonly property int switchGap: [1-9][0-9]{2}\n", st), "End4PcState: both switch timers, a gap of 100-999 ms")
for edge in ("Top", "Bottom", "Left", "Right"):
    check(re.search(rf"readonly property int reserved{edge}: root\.barActive \? .* : 0\n", st),
          f"End4PcState.reserved{edge} is 0 while the end-4 bar is off")

# 5. the dynamic island holds back Caelestia's OSD and notification popups (the owner's rule: no doubles), through one
#    gate, End4PcState.islandHoldsOn (per screen), and only while the island can be seen there
m = re.search(r"readonly property bool islandShown: ([^\n]*\n[^\n]*)\n", st)
check(m and re.sub(r"\s+", " ", m.group(1)).strip() == "root.horizontalBarActive && root.dynamicIslandEnabled"
      " && !root.everyBarHidden && !Config.options.end4pc.bar.autoHide.enable"
      and len(re.findall(r"property[^:\n]*\bislandShown\s*:", st)) == 1,
      "End4PcState.islandShown: the horizontal end-4 bar up with the island, not hidden on every screen, not auto-hiding")
m = re.search(r"function islandHoldsOn\(screen: var, overFullscreen: bool\): bool \{\n(.*?)\n    \}\n", st, re.S)
body = re.sub(r"\s+", " ", m.group(1)).strip() if m else ""
check(body == "if (!root.islandShown) return false; if (!screen) return true; if (root.isBarHidden(screen.name ?? \"\")) "
      "return false; const mon = CA.Hypr.monitorFor(screen); const drawersOver = (overFullscreen && "
      "CA.Hypr.hasFullscreenWindow(mon)) || (!!CA.Hypr.specialWorkspaceFor(mon) && "
      "CA.Hypr.hasFullscreenWindowOnWs(mon?.activeWorkspace ?? null)); return !drawersOver;",
      "End4PcState.islandHoldsOn: islandShown, this screen's bar not hidden, not under a fullscreen window that "
      "Caelestia's drawers are drawn over (ContentWindow's layer rule)")
cw = code(read(C + "drawers/ContentWindow.qml"))
check("WlrLayershell.layer: (fsTransitionProg > 0 && contentItem.Config.general.showOverFullscreen) || (specialWs && "
      "hasFullscreenOnNormalWs) ? WlrLayer.Overlay : WlrLayer.Top" in cw,
      "drawers/ContentWindow.qml: the layer rule islandHoldsOn mirrors is unchanged (update both together)")
check(re.search(r"readonly property bool dynamicIslandEnabled: root\.listHas\(root\.supportedItems, \"dynamicIsland\"\) && root\.wanted\s*"
                r"&& !root\.vertical\n", st)
      and "End4PcState.withIsland(filterLayout(root.conf.layouts.middleLayout, \"middleLayout\"))" in code(read(II + "modules/end4pc/bar/BarContent.qml")),
      "End4PcState.dynamicIslandEnabled: the island on every horizontal end-4 bar (BarContent adds it to the middle "
      "when the preset lacks it), whatever the preset's layout says")
osd = code(read(C + "osd/Wrapper.qml"))
check(IMPORT.search(read(C + "osd/Wrapper.qml"))
      and "readonly property bool islandHolds: E4PC.End4PcState.islandHoldsOn(root.screen, Config.general.showOverFullscreen)\n" in osd
      and re.search(r"readonly property bool shouldBeActive: !islandHolds && screenState\.osd && ", osd)
      and len(re.findall(r"\bislandHolds\b", osd)) == 3 and len(re.findall(r"End4PcState\.", osd)) == 1,
      "osd/Wrapper.qml: the OSD is held back on End4PcState.islandHoldsOn alone (shouldBeActive, and a held open request "
      "lapses), nothing else of the end-4 side")
nt = code(src["notifications/Content.qml"])
check("readonly property bool islandHolds: E4PC.End4PcState.islandHoldsOn((QsWindow.window as QsWindow)?.screen ?? null, "
      "Config.general.showOverFullscreen)\n" in nt
      and "values: root.islandHolds ? [] : Notifs.popups.filter(n => !n.closed)\n" in nt
      and len(re.findall(r"\bislandHolds\b", nt)) == 2 and len(re.findall(r"End4PcState\.island", nt)) == 1,
      "notifications/Content.qml: the popups are held back on End4PcState.islandHoldsOn alone (the popup list's model)")
readers, holders = [], []
for p in qml:
    if p == state:
        continue
    t = code(read(p))
    if p != ISLAND and re.search(r"\bislandShown\b", t):
        readers.append(p[len(II):])
    if p not in ISLAND_HOLDERS and re.search(r"\bislandHoldsOn\b", t):
        holders.append(p[len(II):])
check(not readers, "End4PcState.islandShown is read only by End4PcState and the island"
      + (": also " + ", ".join(readers) if readers else ""))
check(not holders, "End4PcState.islandHoldsOn is read only by the OSD drawer and the notification popups"
      + (": also " + ", ".join(holders) if holders else ""))
# no second way to hold them back: neither file reads the island's own inputs or the end-4 config
for f in ISLAND_HOLDERS:
    t = code(read(f))
    check(not re.search(r"dynamicIsland|horizontalBarActive|everyBarHidden|islandShown|options\.end4pc", t),
          f"{f[len(C):]}: no other island or end-4 bar input")
# the island shows the OSD and popups exactly while Caelestia's are held back (islandShown), never besides them
di = code(read(ISLAND))
check("readonly property bool showsAlerts: End4PcState.islandShown\n" in di
      and re.search(r"readonly property var latestNotification: root\.live && root\.showsAlerts\s*\?", di)
      and len(re.findall(r"enabled: root\.live && root\.showsAlerts && root\.osdEnabled\n", di)) == 4,
      "the island: notifications and every OSD source only while islandShown (Caelestia's held back) and osd.enabled")
# the OSD before a notification in the pill (a popup outlasts the OSD; held back, a volume change would show nowhere)
order = re.findall(r"\{ id: \"(\w+)\", active:", di)
check(order[:2] == ["osd", "notification"], "the island: the OSD wins over a notification (" + ", ".join(order[:2]) + ")")
# the island's sources are Caelestia's: never end-4's notification service (a second server), nor its OSD state
isl = "".join(code(read(II + "modules/end4pc/bar/" + f)) for f in
              ("DynamicIsland.qml", "DiIdle.qml", "DiMedia.qml", "DiNotifs.qml", "DiOsd.qml", "DiTimers.qml", "DiSession.qml",
               "DiButton.qml", "DiBadge.qml", "DiViewSwitch.qml",
               "DiCover.qml",
               "IslandPanel.qml", "IslandMorph.qml", "IslandPanelContent.qml", "IslandPlayer.qml"))
ses = code(read(II + "modules/end4pc/bar/DiSession.qml"))
check(re.search(r"target: CA\.Audio", isl) and "CA.Brightness.getMonitorForScreen(root.screen)" in isl
      and "End4PcNotifications.popupList" in isl and not re.search(r"(^|[^\w])Notifications\.", isl)
      and "osdVolumeOpen" not in isl and "diSessionOpen" not in isl
      and "End4PcNotifications.newestPopup(" in isl
      and "E4F.Session.lock()" in ses and "E4F.Session.suspend()" in ses
      and "CC.GlobalConfig.session?.commands?.reboot" in ses and "CC.GlobalConfig.session?.commands?.shutdown" in ses
      and not re.search(r"Session\.(reboot|poweroff)\(", ses)
      and 'BarControl.toggleDrawer(diIdleRoot.di.screen, "sidebar")' in isl,
      "the island: OSD from CA.Audio / CA.Brightness, popups from End4PcNotifications, its session strip through end-4's "
      "lock / suspend and Caelestia's session commands (never Session.reboot/poweroff, which kill every window), the bell "
      "opens the sidebar through BarControl")

# 6. no Caelestia dashboard while a preset's end-4 bar is up (the owner's rule, 2026-12-21)
it = code(read(C + "drawers/Interactions.qml"))
m = re.search(r"function onDashboardChanged\(\) \{\s*if \(root\.screenState\.dashboard && root\.end4BarActive\) \{\s*"
              r"root\.screenState\.dashboard = false;\s*return;\s*\}", it)
check(m, "Interactions: a dashboard opened while the end-4 bar is up is shut at once (every writer: shortcuts, IPC, flags)")
m = re.search(r"onEnd4BarActiveChanged: \{(.*?)\n    \}", it, re.S)
check(m and re.search(r"if \(end4BarActive\)\s*screenState\.dashboard = false;", m.group(1)),
      "Interactions: a dashboard open when the end-4 bar comes up closes")
dw = read(C + "dashboard/Wrapper.qml")
check(IMPORT.search(dw) and "readonly property bool shouldBeActive: screenState.dashboard && Config.dashboard.enabled && "
      "!E4PC.End4PcState.caelestiaHidden\n" in code(dw),
      "dashboard/Wrapper.qml: never drawn while the end-4 bar is up")
kb = code(read(C + "KeybindBridge.qml"))
m = re.search(r"function mediaControls\(value: var\): void \{(.*?)\n    \}", kb, re.S)
check(m and re.search(r"if \(E4PC\.End4PcState\.barActive\)\s*E4PC\.End4PcState\.setFocusedIslandExpanded\(value\);\s*"
                      r"else\s*root\.setDrawer\(\"dashboard\", value\);", m.group(1)),
      "KeybindBridge: Super+M goes to the island's expanded panel while the end-4 bar is up, else the dashboard")
check(len(re.findall(r"root\.mediaControls\((\"toggle\"|true|false)\)", kb)) == 6
      and 'setDrawer("dashboard"' not in kb.replace(m.group(1) if m else "", ""),
      "KeybindBridge: mediaControlsToggle/Open/Close and the three mediaControls IPC calls all go through mediaControls()")
m = re.search(r"function session\(value: var\): void \{(.*?)\n    \}", kb, re.S)
check(m and "E4PC.End4PcState.setFocusedIslandSession(value)" in m.group(1)
      and len(re.findall(r"root\.session\((\"toggle\"|true|false)\)", kb)) == 6,
      "KeybindBridge: Ctrl+Alt+Delete and the session names go to the island's strip when it takes them, else the drawer")
opens = []
for p in qml:
    if p.startswith(II + "modules/end4pc/") and re.search(r"Drawer\([^)]*\"dashboard\"", code(read(p))):
        opens.append(p[len(II):])
check(not opens, "nothing under modules/end4pc opens Caelestia's dashboard" + (": " + ", ".join(opens) if opens else ""))

# 7. Caelestia's bar popouts from the end-4 bar leave the Caelestia bar's own alone
P = C + "bar/popouts/"
clip = code(read(P + "ClipWrapper.qml"))
wrap = code(read(P + "Wrapper.qml"))
drv = code(read(C + "drawers/BarPopoutDriver.qml"))
check("property real offsetScale: (barGeom ? snaps < 0 || content.isDetached : x > 0) || content.hasCurrent ? 0 : 1\n" in clip
      and "property int snaps: 0\n" in clip and re.findall(r"\bsnaps [^\n<]*=[^\n]*", clip) == ["snaps += 1;"],
      "ClipWrapper: upstream's `x > 0` decides open or closed unless the end-4 bar opened the popout (then the state does)")
check("readonly property bool barGeom: content.barDriven\n" in clip and 'readonly property string growEdge: barGeom ? content.edge : "left"\n' in clip,
      "ClipWrapper: the end-4 geometry only while Wrapper.barDriven; the left edge otherwise")
check("        if (barGeom)\n            return barX + ((parent.width - width) / 2 - barX) * detachProg;\n"
      "        return content.isDetached ? (parent.width - content.nonAnimWidth) / 2 : 0;\n" in clip
      and re.search(r"if \(content\.isDetached\)\s*return \(parent\.height - content\.nonAnimHeight\) / 2;\s*"
                    r"const off = content\.currentCenter - borderThickness - content\.nonAnimHeight / 2;\s*"
                    r"const diff = parent\.height - Math\.floor\(off \+ content\.nonAnimHeight\);\s*"
                    r"if \(diff < 0\)\s*return off \+ diff;\s*return Math\.max\(off, 0\);", clip),
      "ClipWrapper: x and y are upstream's expressions when not barGeom")
check("implicitWidth: growsVertically ? content.implicitWidth : content.implicitWidth * (1 - offsetScale)\n" in clip
      and "implicitHeight: growsVertically ? shownHeight * (1 - offsetScale) : shownHeight\n" in clip
      and "readonly property real room: !barGeom || content.isDetached ? Infinity : " in clip
      and "readonly property real shownHeight: Math.min(content.implicitHeight, room)\n" in clip
      and "readonly property real overflow: content.implicitHeight - shownHeight\n" in clip
      and "readonly property real shift: overflow > 0 ? overflow / 2 - Math.min(scroll, overflow) : 0\n" in clip
      and re.search(r"WheelHandler \{\s*enabled: root\.overflow > 0\n", clip) and clip.count("WheelHandler {") == 1
      and 'anchors.leftMargin: root.growEdge === "left" ? (-implicitWidth - 5) * root.offsetScale :' in clip
      and "anchors.verticalCenter: parent.verticalCenter\n" in clip and "anchors.left: parent.left\n" in clip
      and re.search(r'anchors\.verticalCenterOffset: root\.growEdge === "top" \? [^\n]* : root\.growEdge === "bottom" \? [^\n]* : root\.shift\n', clip),
      "ClipWrapper: the size and the slide-in are upstream's on the left edge (the width grows, the margin, no offset, no height limit)")
check(re.search(r"Behavior on x \{\s*enabled: !content\.barAnimsOff\s", clip)
      and re.search(r"Behavior on y \{\s*enabled: root\.offsetScale < 1 && !content\.barAnimsOff\s", clip)
      and re.search(r"Behavior on offsetScale \{\s*enabled: !root\.snapping\s", clip)
      and re.search(r"Behavior on along \{\s*enabled: root\.barGeom &&", clip) and re.search(r"Behavior on detachProg \{\s*enabled: root\.barGeom\s", clip),
      "ClipWrapper: upstream's Behaviors are off only for the end-4 geometry, whose own run only then")
check(len(re.findall(r"\bbarDriven = ", wrap)) == 2 and len(re.findall(r"\bbarAnimsOff = ", wrap)) == 2
      and re.search(r"function driveFromBar\([^)]*\): void \{\s*barAnimsOff = true;.*?barDriven = true;\s*\}", wrap, re.S)
      and re.search(r"function endBarDrive\(\): void \{\s*barDriven = false;\s*barAnimsOff = false;\s*\}", wrap)
      and "property bool barDriven: false\n" in wrap and 'property string edge: "left"\n' in wrap,
      "Wrapper: barDriven is set by driveFromBar and cleared by endBarDrive alone (the Behaviors' switch first, then last)")
check(re.search(r"Behavior on implicitWidth \{\s*enabled: !root\.growsVertically \|\| root\.offsetScale < 1\s", wrap)
      and re.search(r"Behavior on implicitHeight \{\s*enabled: root\.growsVertically \|\| root\.offsetScale < 1\s", wrap)
      and 'readonly property bool growsVertically: barDriven && (edge === "top" || edge === "bottom")\n' in wrap,
      "Wrapper: the size Behaviors are upstream's unless the end-4 bar opened it from the top or bottom")
uses = [p[len(II):] for p in qml if re.search(r"\b(driveFromBar|endBarDrive|snapShut)\(", code(read(p)))]
check(sorted(uses) == ["modules/caelestia/bar/popouts/ClipWrapper.qml", "modules/caelestia/bar/popouts/Wrapper.qml",
                       "modules/caelestia/drawers/BarPopoutDriver.qml"],
      "only the end-4 driver starts the end-4 geometry, and only the wrapper ends it" + (": " + ", ".join(sorted(uses))))
m = re.search(r"function show\(request: var\): bool \{(.*?)\n    \}", drv, re.S)
body = m.group(1) if m else ""
check(m and body.lstrip().startswith("if (!root.active || root.fullscreen || root.blocked)\n            return false;")
      and "BarPopouts.PopoutNames.has(request.name)" in body and "root.popouts.isDetached || root.typing" in body
      and "root.clip.offsetScale < 1 && (!root.popouts.barDriven || root.popouts.edge !== request.edge)" in body
      and body.index("return false;\n        root.popouts.driveFromBar(") < body.index("root.popouts.hasCurrent = true;") < body.index("root.owner = request.owner;"),
      "BarPopoutDriver.show: refused unless active (then: a known name, not detached, not over the password step, not while another closes)")
check(re.search(r"onActiveChanged: \{\s*if \(!root\.active\) \{\s*root\.hide\(\"\", \"now\"\);\s*root\.clip\.leaveBarGeom\(\);", drv)
      and re.search(r"function leaveBarGeom\(\): void \{\s*if \(!content\.barDriven\)\s*return;\s*if \(!content\.isDetached\)\s*snapShut\(\);\s*content\.endBarDrive\(\);", clip),
      "BarPopoutDriver: the moment the Caelestia bar is back, none of the end-4 geometry is left for its own popouts to open in")
check(len(re.findall(r"root\.owner = ", drv)) == 2 and 'root.owner = "";' in drv and "E4PC" not in drv and "End4Pc" not in drv,
      "BarPopoutDriver: the only writer of its owner, and it reads nothing of the end-4 side")
m = re.search(r"function hide\(who: string, how: string\): void \{(.*?)\n    \}", drv, re.S)
check(m and re.match(r'if \(how === "snap" && who === "" && root\.popouts\.barDriven && !root\.popouts\.isDetached\) \{\s*root\.clip\.snapShut\(\);\s*return;\s*\}\s*'
                     r'if \(root\.owner === "" \|\| \(who !== "" && who !== root\.owner\)\)\s*return;\s*'
                     r'if \(how === "press" && !root\.typing\)\s*return;', m.group(1).lstrip()),
      "BarPopoutDriver.hide: only the holder lets go (a late exit of another button does nothing), never the Caelestia bar's popout")
check('readonly property bool typing: owner !== "" && popouts.hasCurrent && popouts.currentName === "wirelesspassword"\n' in drv
      and "onTypingChanged: root.leaveSoon()\n" in drv
      and re.search(r"onTriggered: \{\s*if \(root\.owner !== \"\" && !root\.ownerHovered && !root\.pointerInside && !root\.typing\)", drv),
      "BarPopoutDriver: the password step is held from the moment it shows, and the timer never closes it")
m = re.search(r"readonly property BarPopoutDriver barPopout: BarPopoutDriver \{(.*?)\n    \}", it, re.S)
check(m and "active: root.end4BarActive\n" in m.group(1) and "pointerInside: root.containsMouse && root.inBarPopout(root.mouseX, root.mouseY)" in m.group(1)
      and it.count("BarPopoutDriver {") == 1 and "readonly property string barPopoutOwner: barPopout.owner\n" in it,
      "Interactions: one end-4 popout driver, active on end4BarActive alone; the pointer counts only while it is in the window")
check(re.search(r'if \(root\.barPopoutOwner !== ""\) \{\s*\} else if \(!popouts\.currentName\.startsWith\("traymenu"\) \|\| '
                r'\(\(popouts\.current as StackView\)\?\.depth \?\? 0\) <= 1\) \{\s*popouts\.hasCurrent = false;\s*bar\.closeTray\(\);', it)
      and re.search(r'\} else if \(root\.barPopoutOwner !== ""\) \{\s*\} else if \(\(!popouts\.currentName\.startsWith\("traymenu"\) \|\| '
                    r'\(\(popouts\.current as StackView\)\?\.depth \?\? 0\) <= 1\) && !inLeftPanel\(panels\.popoutsWrapper, x, y\)\) \{\s*'
                    r'popouts\.hasCurrent = false;\s*bar\.closeTray\(\);', it),
      "Interactions: the Caelestia bar's popout still closes when the pointer leaves it or the window (unless the end-4 driver holds it)")
check(re.search(r"function showBarPopout\(request: var\): bool \{\s*return root\.barPopout\.show\(request\);", it)
      and re.search(r"function hideBarPopout\(owner: string, how: string\): void \{\s*root\.barPopout\.hide\(owner, how\);", it)
      and re.search(r"function showBarPopout\(screen: ShellScreen, request: var\): bool \{\s*const wrapper = componentsFor\(screen\)\?\.interactionWrapper;\s*"
                    r"return wrapper \? wrapper\.showBarPopout\(request\) : false;", ss)
      and "componentsFor(screen)?.interactionWrapper?.hideBarPopout(owner, how);" in ss
      and 'return componentsFor(screen)?.interactionWrapper?.barPopoutOwner ?? "";' in ss,
      "ShellState.showBarPopout / hideBarPopout / barPopoutOwner reach that screen's Interactions, and do nothing without one")
check("width: root.panels.popoutsWrapper.barGeom ? panel.width : panel.width * (1 - root.panels.popoutsWrapper.offsetScale)\n" in rg,
      "Regions: the popout's input region is upstream's unless the end-4 bar opened it (then exactly the visible part)")
check("x: barGeom ? panels.popoutsWrapper.x + root.insetLeft : panels.popoutsWrapper.x + panels.popouts.x + root.insetLeft - panels.popouts.width * extraWidth\n" in cwin
      and "implicitWidth: barGeom ? panels.popoutsWrapper.width : interactions.end4BarActive && !panels.popoutsWrapper.visible ? 0 : panels.popouts.width * (1 + extraWidth)\n" in cwin
      and "readonly property bool barGeom: panels.popoutsWrapper.barGeom\n" in cwin
      and "property real extraWidth: panels.popouts.isDetached ? 0 : 0.2\n" in cwin,
      "ContentWindow: the popout's background is upstream's unless the end-4 bar opened it (then the visible part, no extra width), and empty with the popout while that bar is up")
m = re.search(r"exclude: barGeom \? \[(.*)\]\.filter\(d => d\[1\]\.offsetScale === 1\)\.map\(d => d\[0\]\) : \[\]\n", cwin)
drawn = set(re.findall(r"PanelBg \{\s*id: (\w+)", cwin)) - {"popoutBg", "notifsBg"}
check(m and drawn and set(re.findall(r"\[(\w+Bg), panels\.\w+\]", m.group(1))) == drawn,
      "ContentWindow: no closed drawer's background (parked at the end-4 bar's edge) melts with the popout that bar opened, and with the Caelestia bar nothing is left out")
check(re.search(r"if \(interactions\.barPopout\.typing\)\s*return true;\s*return false;", cwin),
      "ContentWindow: the focus grab covers the end-4 driver's password step (a click outside ends it)")
m = re.search(r"component ComponentRef: QtObject \{(.*?)\n    \}", ss, re.S)
check(m and re.search(r"onTargetChanged: \{\s*if \(target && !claimed\) \{\s*claimed = true;\s*held = target;\s*target\[slot\] = component;\s*\}\s*\}", m.group(1))
      and re.search(r"Component\.onDestruction: \{\s*if \(held && held\[slot\] === component\)\s*held\[slot\] = null;\s*\}", m.group(1))
      and len(re.findall(r"\[slot\] = ", m.group(1))) == 2,
      "ShellState.ComponentRef: a ref fills one screen's slot, once (a window of a monitor that goes never takes, then clears, another screen's)")
names = code(read(P + "PopoutNames.qml"))
content = code(read(P + "Content.qml"))
fixed = re.findall(r'Popout \{\s*(?:id: \w+\s*)?name: "(\w+)"', content)
m = re.search(r"readonly property list<string> names: \[([^\]]*)\]", names)
listed = re.findall(r'"(\w+)"', m.group(1)) if m else []
check(fixed and sorted(fixed) == sorted(listed) and len(set(listed)) == len(listed),
      f"PopoutNames.names is Content.qml's fixed popouts ({len(fixed)}), so a name can be checked before Content exists")
# A name is one icon's own (two apps can share an id: tools/tests/tray-menu-twins), so nobody but PopoutNames makes one
bar = code(read(C + "bar/Bar.qml"))
makers = [p for p in qml if re.search(r"[`\"']traymenu\d*[-$]", code(read(p)))]
check("values: SystemTray.items.values.filter(i => Pop.PopoutNames.trayEligible(i))" in content and "name: Pop.PopoutNames.trayName(modelData)" in content
      and "popouts.currentName = BarPopouts.PopoutNames.trayName((trayItem as TrayItem).modelData);" in bar
      and "let name = root.trayNames.get(item);" in names and "root.trayNames.set(item, name);" in names
      and makers == [P + "PopoutNames.qml"]
      and "return !!item && item.hasMenu && item.status !== Status.Passive && !GlobalConfig.bar.tray.hiddenIcons.includes(item.id);" in names,
      "Content.qml's tray menus, Caelestia's bar and PopoutNames share one eligibility rule and one name, an icon's own")

print("end4pc-switch: " + ("FAILED" if fail else "passed"))
sys.exit(fail)
PY
