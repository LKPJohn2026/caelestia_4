// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), GlobalStates.qml; caelestia4 changes: only the bar's and dock's extra states, plus the one gate that picks the end-4 or the Caelestia bar
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Services
import qs
import qs.services
import qs.modules.common
import qs.modules.caelestia.adapters as CA

// caelestia4: the state the end-4-pC bar and dock share, kept out of GlobalStates (end-4's, left untouched) and out of
// ScreenState (every boolean there is listed as a toggleable drawer by the `drawers list` IPC).
//
// `wanted` is the single decision between the two bars (docs/dev/preset-bar-2026-12-20/plan.md, D1). The Caelestia side
// reads only caelestiaHidden, the end-4 loaders only barActive, both derived from it with a gap between them, and nothing
// else gates either side. At most one bar is on screen, at every moment.
Singleton {
    id: root

    // On since the horizontal bar is ported and wired in (modules/end4pc/bar, loaded by CaelestiaFamily). Turning the
    // whole feature off again is this one constant: false brings back the Caelestia bar whatever the preset says.
    readonly property bool ported: true

    // On since the dock is ported and wired in (modules/end4pc/dock, loaded by CaelestiaFamily on dockActive). Like
    // `ported`, one constant turns the dock alone off again: false and no dock is ever up, whatever end4pc.dock.enable
    // says (the frame's hover reveal and the reserved bottom/side edges read dockActive too).
    readonly property bool dockPorted: true

    // The bar ids this shell can draw. Must stay equal to preset-import's SUPPORTED_ITEMS and to BarControl's itemFiles
    // map, which both end-4 bars load from (tools/tests/preset-import pins the three together).
    readonly property list<string> supportedItems: ["activeWindow", "avatar", "batteryIndicator", "bluetooth",
        "clockWidget", "divisor", "docktoPanel", "dynamicIsland", "hyprlandXkbIndicator", "launcherButton",
        "leftSidebarButton", "media", "networkSpeed", "powerButton", "resources", "sysTray", "systemIcons",
        "updatesCount", "utilButtons", "visualizer", "weatherBar", "workspaces"]

    readonly property var layouts: Config.options.end4pc.bar.layouts

    // Re-checked here although preset-import already filtered the ids: a stale or hand-edited config.json must not turn
    // the end-4 bar on with nothing it can draw. A divisor draws only a dot between items, so a layout of divisors alone
    // is an empty bar (preset-import's SEPARATOR_ITEMS, the same ids). The tray counts although it may be empty: it can
    // fill at any moment, and the bar must not come and go with it.
    readonly property bool hasItems: root.anySupported(root.layouts.leftLayout)
        || root.anySupported(root.layouts.middleLayout)
        || root.anySupported(root.layouts.rightLayout)

    // What the applied preset carries (plan D1): an end-4 bar this shell can draw. presetsEnabled is part of it so
    // turning presets off always brings back the Caelestia bar, whatever panelFamily the last apply left behind. A
    // vertical preset carries one too (modules/end4pc/verticalBar): which of the two end-4 bars loads is
    // horizontalBarActive / verticalBarActive below, never part of this.
    readonly property bool carried: root.ported && Config.ready && Config.options.background.presetsEnabled
        && Config.options.panelFamily === "ii" && root.hasItems

    // The decision: is that bar shown? Only when the person said so ("Use its layout too", background.usePresetLayout,
    // off for a new install): a preset changes the look, and its bar and dock replace the Caelestia bar, frame and
    // dashboard only with that setting on. The preset's bar stays in the settings either way, so turning the setting on
    // or off acts at once, on the preset in use, with nothing applied again. `decided` is part of it because a version
    // without the setting showed every carried bar: preset-import.py --settle-layout looks once at what that version
    // left and turns the setting on where a preset's bar was in use, so an update changes nothing on screen.
    readonly property bool decided: Config.options.background.usePresetLayoutDecided
    readonly property bool wanted: root.carried && root.decided && Config.options.background.usePresetLayout

    // Asking (only at the first start after the update, or when the settings lost both keys). The shell asks and not
    // the installer: the version still running during an install drops keys it doesn't know at its next write. While
    // the answer is open and a bar is carried, neither bar is up: the Caelestia bar must not show for a moment on a
    // desktop that keeps its preset's bar, nor the other way round. No answer within askLimit ms, or a script that
    // can't say, is the Caelestia bar: never a screen left without one. An answer that comes later still counts.
    readonly property int askLimit: 5000
    property bool askOver: false
    property int askRuns: 0
    readonly property bool asking: root.carried && !root.decided && !root.askOver
    function ask(): void {
        if (!Config.ready || root.decided || root.askOver || settler.running)
            return;
        // run again when the answer didn't arrive: a write of the shell's own at start can land over the script's
        if (++root.askRuns > 3) {
            root.askOver = true;
            return;
        }
        askTimer.start();
        settler.running = true;
    }
    Connections {
        target: Config
        function onReadyChanged() {
            root.ask();
        }
    }
    // The setting changed by hand after the asking ended without an answer: asked once more, so that a row turned on
    // doesn't stay without effect for the whole session (the script keeps a setting that is already on)
    Connections {
        target: Config.ready ? Config.options.background : null
        function onUsePresetLayoutChanged() {
            if (root.decided || !root.askOver || settler.running) // still running: its late answer counts
                return;
            root.askRuns = 0;
            root.askOver = false;
            root.ask();
        }
    }
    Process {
        id: settler
        command: ["python3", Quickshell.shellPath("scripts/presets/preset-import.py"), "--settle-layout"]
        onExited: code => {
            if (code !== 0)
                root.askOver = true;
            else
                askAgain.restart();
        }
    }
    Timer {
        id: askAgain
        interval: 1000
        onTriggered: root.ask()
    }
    Timer {
        id: askTimer
        interval: root.askLimit
        onTriggered: root.askOver = true
    }

    // The two sides never share a frame (the owner's rule: strictly one bar). Flipping both from `wanted` at once is not
    // enough: a window that goes away is unmapped some frames after its loader lets go, while the other side draws at
    // once, so in the VM both bars showed together for up to ~150 ms. So the side that leaves goes at once and the side
    // that comes waits switchGap ms: for that moment there is no bar at all, never two.
    //  - barActive: the end-4 side is up. Every end-4 loader reads it; true only switchGap ms after `wanted` turned on
    //    (the Caelestia side has been gone that long), false the moment `wanted` turns off.
    //  - caelestiaHidden: the Caelestia bar, frame, edges and zones are down. Every Caelestia hide point reads it; true
    //    the moment `wanted` turns on (and while `asking`), false only switchGap ms after the end-4 side went.
    readonly property int switchGap: 200
    property bool end4Up: false
    property bool caelestiaHeld: false
    readonly property bool barActive: root.end4Up && root.wanted
    readonly property bool caelestiaHidden: root.asking || root.wanted || root.end4Up || root.caelestiaHeld

    onWantedChanged: root.followWanted()
    Component.onCompleted: {
        root.settledVertical = root.vertical;
        root.ask();
        root.followWanted();
    }
    function followWanted(): void {
        if (root.wanted) {
            root.caelestiaHeld = false;
            releaseTimer.stop();
            if (!root.end4Up)
                showTimer.restart();
        } else {
            showTimer.stop();
            if (root.end4Up) {
                root.end4Up = false;
                root.caelestiaHeld = true;
                releaseTimer.restart();
            }
        }
    }
    Timer {
        id: showTimer
        interval: root.switchGap
        onTriggered: root.end4Up = root.wanted
    }
    Timer {
        id: releaseTimer
        interval: root.switchGap
        onTriggered: root.caelestiaHeld = false
    }

    // ---- which end-4 bar: the horizontal (modules/end4pc/bar) or the vertical one (modules/end4pc/verticalBar), by
    // end4pc.bar.vertical. Strictly one bar holds between these two as well: a preset that turns the bar on its side
    // while the end-4 bar stays up (one preset after another, or presets per workspace) would otherwise unload one and
    // load the other at once, and the leaving window lingers some frames after its loader lets go (see switchGap). So
    // for switchGap ms after `vertical` changes neither is up. barActive itself does not move (the frame and the
    // Caelestia side stay as they are; the dock is made again after the new bar, Dock.barSettled). Only
    // CaelestiaFamily's two bar loaders and the dock read these.
    //
    // The two read settledVertical, which only this file writes (at start, below, and when the gap ends), never `vertical`
    // itself: read straight from the config, the bar that comes could turn on in the same change that turns the
    // leaving one off, before onVerticalChanged below has set orientationHeld (QML gives no order between a binding and
    // a handler on the same signal), and its loader would make it for that moment.
    readonly property bool vertical: Config.options.end4pc.bar.vertical
    property bool settledVertical: false
    property bool orientationHeld: false
    onVerticalChanged: {
        // The leaving bar is still loaded here (settledVertical has not moved), so its edges are the ones to keep
        root.heldReserved = {
            top: root.barReservedTop,
            bottom: root.barReservedBottom,
            left: root.barReservedLeft,
            right: root.barReservedRight
        };
        root.orientationHeld = true;
        orientationTimer.restart();
        // The bar the panel grew out of goes now: the next bar must not come up with it open
        root.dropIslands();
    }
    Timer {
        id: orientationTimer
        interval: root.switchGap
        onTriggered: {
            root.settledVertical = root.vertical;
            root.orientationHeld = false;
        }
    }
    readonly property bool horizontalBarActive: root.barActive && !root.orientationHeld && !root.settledVertical
    readonly property bool verticalBarActive: root.barActive && !root.orientationHeld && root.settledVertical

    // The dock never shows beside the Caelestia bar: a preset with a dock but no usable bar gets neither.
    readonly property bool dockActive: root.dockPorted && root.barActive && Config.options.end4pc.dock.enable

    // ---- the screen edges the end-4 bar and dock take (critique E2)
    //
    // While the end-4 bar is up, Caelestia's frame is gone (thickness 0) and its drawers window still covers the whole
    // screen, ignoring exclusive zones. So the drawers, their input regions and the desktop widgets are moved in by
    // what the end-4 bar and dock take on each edge, read from here. The bar fills in its own edge (its height plus
    // any gap or frame of its own), the dock its own; nothing else writes these. Per edge, in logical pixels.
    property int barReservedTop: 0
    property int barReservedBottom: 0
    property int barReservedLeft: 0
    property int barReservedRight: 0
    property int dockReservedBottom: 0
    property int dockReservedLeft: 0
    property int dockReservedRight: 0

    // What the Caelestia side reads. Always 0 while the end-4 bar is off, whatever the writers above left behind, so
    // with the Caelestia bar up every drawer sits exactly where it always did. (The dock is never at the top.)
    // During the orientation gap no end-4 bar is loaded and the barReserved* above are 0; the drawers, desktop widgets
    // and Background would go out to the screen edge and come back in 200 ms later. So for that moment the leaving
    // bar's edges (heldReserved, kept by onVerticalChanged) stand in: one move, to the new bar's edges, when it comes.
    property var heldReserved: ({
            top: 0,
            bottom: 0,
            left: 0,
            right: 0
        })
    readonly property int barShownTop: root.orientationHeld ? root.heldReserved.top : root.barReservedTop
    readonly property int barShownBottom: root.orientationHeld ? root.heldReserved.bottom : root.barReservedBottom
    readonly property int barShownLeft: root.orientationHeld ? root.heldReserved.left : root.barReservedLeft
    readonly property int barShownRight: root.orientationHeld ? root.heldReserved.right : root.barReservedRight
    readonly property int reservedTop: root.barActive ? root.barShownTop : 0
    readonly property int reservedBottom: root.barActive ? root.barShownBottom + (root.dockActive ? root.dockReservedBottom : 0) : 0
    readonly property int reservedLeft: root.barActive ? root.barShownLeft + (root.dockActive ? root.dockReservedLeft : 0) : 0
    readonly property int reservedRight: root.barActive ? root.barShownRight + (root.dockActive ? root.dockReservedRight : 0) : 0

    // Plain loops: the layouts are Qt sequences (list<string>), not JS arrays.
    function listHas(list: var, id: string): bool {
        const n = list?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (list[i] === id)
                return true;
        }
        return false;
    }
    readonly property list<string> separatorItems: ["divisor"]
    function anySupported(list: var): bool {
        const n = list?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (root.listHas(root.supportedItems, list[i]) && !root.listHas(root.separatorItems, list[i]))
                return true;
        }
        return false;
    }
    function layoutsHave(id: string): bool {
        return root.listHas(root.layouts.leftLayout, id) || root.listHas(root.layouts.middleLayout, id)
            || root.listHas(root.layouts.rightLayout, id);
    }

    // ---- fork GlobalStates members the bar and dock read (only these; the rest of end-4-pC's GlobalStates is not used)

    signal requestBluetoothDialog()

    property bool barCenterOnly: false
    // (The fork's osdIndicatorType is not here: each island keeps its own OSD kind, DynamicIsland.qml. Its
    // diSessionOpen is islandSessionScreens below, per screen.)

    // The island is on EVERY preset that gets the end-4 bar (the owner's decision, 2026-12-21), whether or not the
    // preset's layout names it: when the middle layout lacks the id, the bar adds it there at run time (withIsland,
    // read by BarContent; the preset file is never rewritten). Only in a horizontal bar: the fork has no vertical island
    // (its DynamicIsland.qml hides the pill in a vertical bar, and its bar settings never offer it there). A vertical
    // bar gets the island's expanded panel only (Super+M, IslandPanel.qml, at the top centre of the screen). `wanted`
    // keeps it off with no preset bar. Only while its id is one the bar can draw (turning the island off again is that
    // one entry). Read by the island's side widgets, the bar items that step aside for it, and the visualizer below.
    readonly property bool dynamicIslandEnabled: root.listHas(root.supportedItems, "dynamicIsland") && root.wanted
        && !root.vertical

    // The drawn middle of the horizontal bar with the island in it: a plain JS array of ids (BarContent's already
    // filtered list). When the island is on and the list lacks it, it goes in at the centre index (floor(n / 2)),
    // replacing nothing: the fork's settings want the island alone in the middle, but most presets fill the middle
    // (workspaces, the tray, the clock...) and taking those away would be a larger change than adding the island.
    function withIsland(list: var): var {
        const out = [];
        const n = list?.length ?? 0;
        let has = false;
        for (let i = 0; i < n; i++) {
            out.push(list[i]);
            if (list[i] === "dynamicIsland")
                has = true;
        }
        if (root.dynamicIslandEnabled && !has)
            out.splice(Math.floor(out.length / 2), 0, "dynamicIsland");
        return out;
    }
    // The island was added by the bar (the preset's middle layout does not name it). For Nexus' count only.
    readonly property bool islandAdded: root.dynamicIslandEnabled && !root.listHas(root.layouts.middleLayout, "dynamicIsland")

    // ---- the island on screen: holding back Caelestia's own OSD and notification popups
    //
    // The owner's rule: while the island shows volume, brightness and notifications, Caelestia's OSD drawer and its
    // notification popups do not show them a second time; they come back the moment the island is gone. Two levels:
    //
    // islandShown: an island can be seen at all (the same on every screen). Read by the island itself: only then does
    // it show the OSD and notifications (otherwise Caelestia's drawers do, and the island showing them too would be the
    // double). True only while:
    //  - horizontalBarActive: the horizontal end-4 bar is up (not the Caelestia bar, not the vertical bar, which has no
    //    island, and not during a switch gap, when no end-4 bar is loaded);
    //  - dynamicIslandEnabled: the island is in that bar (on every horizontal end-4 bar, added when the preset lacks it);
    //  - not everyBarHidden: Super+J has not hidden the bar on every screen;
    //  - not autoHide: an auto-hiding bar is off screen until the pointer reaches its edge, so the island could not be
    //    relied on to show a volume change; Caelestia's OSD and popups stay then, and the island leaves them out even
    //    while the bar is revealed.
    // The lock is not part of it: the lock screen covers both, and a gate that moved on unlock would flash Caelestia's
    // popups for that moment.
    readonly property bool islandShown: root.horizontalBarActive && root.dynamicIslandEnabled && !root.everyBarHidden
        && !Config.options.end4pc.bar.autoHide.enable

    // islandHoldsOn(screen, overFullscreen): Caelestia's OSD drawer and popups on that screen step aside. The only thing
    // they read for it (modules/caelestia/osd/Wrapper.qml and notifications/Content.qml; end4pc-switch pins that
    // nothing else holds them back). islandShown, and on that screen the island really is in sight:
    //  - its bar is not hidden by Super+J there (with only some screens hidden, the hidden ones have no island, so
    //    Caelestia's OSD and popups stay on those);
    //  - no fullscreen window covers it while Caelestia's drawers would be drawn over that window. The end-4 bar is on
    //    the Top layer, under a fullscreen window; Caelestia's drawer window goes to Overlay with
    //    general.showOverFullscreen, or while a special workspace is open over a fullscreen window
    //    (modules/caelestia/drawers/ContentWindow.qml, WlrLayershell.layer; mirrored here). Then Caelestia's OSD and
    //    popups would be seen and the island not, so they are not held back. Without that setting both are under the
    //    window anyway.
    // `overFullscreen` is the caller's Config.general.showOverFullscreen (Caelestia's config is per screen). With no
    // screen yet (a window still being made) only islandShown counts.
    function islandHoldsOn(screen: var, overFullscreen: bool): bool {
        if (!root.islandShown)
            return false;
        if (!screen)
            return true;
        if (root.isBarHidden(screen.name ?? ""))
            return false;
        const mon = CA.Hypr.monitorFor(screen);
        const drawersOver = (overFullscreen && CA.Hypr.hasFullscreenWindow(mon))
            || (!!CA.Hypr.specialWorkspaceFor(mon) && CA.Hypr.hasFullscreenWindowOnWs(mon?.activeWorkspace ?? null));
        return !drawersOver;
    }
    // The fork held the bar back for 3 s after start while its own lock screen came up. This shell's lock is not the
    // fork's, so nothing waits on it.
    readonly property bool startupLockPending: false
    // The fork's right-click bar style editor writes to config; it is not ported (plan D5), so it is never open.
    readonly property bool barStyleEditorOpen: false
    // The bar window whose focus grab is up (bar/BarPressWatch.qml), else null. StyledPopup keeps its window meanwhile
    property QtObject grabWindow: null
    // The fork's drop shelf and equalizer windows are not ported; their bar and dock entry points read these and stay
    // closed.
    property bool dropShelfOpen: false
    property real dropShelfX: 0
    property real dropShelfY: 0
    property bool equalizerOpen: false

    // ---- Super+J on the end-4 bar (critique E4): hidden on one screen, the way barToggle hides Caelestia's bar on the
    // focused screen only. Screen names; replaced, never changed in place, so the bindings on it update. Read by the
    // end-4 Bar.qml's per-screen loader; written by KeybindBridge's barToggle/barOpen/barClose and the "bar" IPC, and
    // only while barActive (KeybindBridge sends them to Caelestia's ScreenState.barHidden otherwise).
    property var barHiddenScreens: ({})
    function isBarHidden(screenName: string): bool {
        return root.barHiddenScreens[screenName] === true;
    }
    function setBarHidden(screenName: string, hidden: bool): void {
        if (!screenName || root.isBarHidden(screenName) === hidden)
            return;
        const next = Object.assign({}, root.barHiddenScreens);
        if (hidden)
            next[screenName] = true;
        else
            delete next[screenName];
        root.barHiddenScreens = next;
        // The island goes with its bar: an expanded panel or a session strip on that screen closes, and does not come
        // back open with the bar. At once: there is no pill left to shrink into
        if (hidden)
            root.dropIsland(screenName);
    }
    // Forgotten when the end-4 bar goes: a screen hidden under one preset must not come back hidden under the next
    // one (or the next time this preset is applied), long after anyone remembers pressing Super+J.
    onBarActiveChanged: {
        if (!root.barActive) {
            root.barHiddenScreens = ({});
            root.dropIslands();
        }
    }
    // Every screen has its bar hidden (on one monitor: the bar is hidden). Then nothing draws the visualizer, and the
    // bar's own edge is no longer reserved (BarControl.reservedFor). The reserved edges stay one value for all screens
    // (the drawers and desktop widgets read them without a screen, PR4): with several monitors and only some of them
    // hidden, the hidden ones keep the bar's room empty until it comes back. A plain loop: the list is a Qt sequence.
    readonly property bool everyBarHidden: {
        const screens = CA.Screens.screens;
        const n = screens?.length ?? 0;
        if (n === 0)
            return false;
        for (let i = 0; i < n; i++) {
            if (!root.isBarHidden(screens[i]?.name ?? ""))
                return false;
        }
        return true;
    }
    // ---- what Nexus shows of the preset's bar (Panels > Preset bar and Bar in use, the OSD and pop-up notes)
    //
    // Read only by modules/caelestia/nexus (tools/tests/end4pc-switch allows this one member there and nowhere else on
    // the Caelestia side): Nexus never reads options.end4pc itself, so what it shows of the preset's bar is summed up
    // here, read-only. It gates nothing. `active` is `wanted` (the preset's end-4 bar is the one in use), so Nexus says
    // "end-4" exactly when the Caelestia bar goes down for it. Counts are of the items this shell draws in each part (a
    // divisor is only a dot, the island only in a horizontal bar's middle). The four leaves nothing reads
    // (floatStyleShadow, media.alwaysVisible, media.showLyrics, workspaces.showNumberDelay) are left out on purpose.
    // `frame` is the preset's frame in px, 0 for none. `hiddenScreens`: on how many screens Super+J hid the bar.
    // `island` is the island really on screen (islandShown): only then does it hold back Caelestia's OSD and pop-ups.
    // The middle count includes the island the bar adds when the preset's middle layout lacks it (islandAdded).
    readonly property var nexusSummary: {
        const bar = Config.options.end4pc.bar;
        const dock = Config.options.end4pc.dock;
        return {
            active: root.wanted,
            edge: bar.vertical ? (bar.bottom ? "right" : "left") : (bar.bottom ? "bottom" : "top"),
            left: root.drawnCount(root.layouts.leftLayout, false),
            middle: root.drawnCount(root.layouts.middleLayout, !bar.vertical) + (root.islandAdded ? 1 : 0),
            right: root.drawnCount(root.layouts.rightLayout, false),
            dock: root.dockPorted && dock.enable,
            dockEdge: dock.position,
            dockPins: dock.pinnedApps?.length ?? 0,
            islandInBar: root.dynamicIslandEnabled,
            // "bar": in the horizontal bar (always, on every end-4 preset); "panel": a vertical bar, where only
            // Super+M's panel at the top centre shows; "none": no end-4 bar
            islandMode: !root.wanted ? "none" : (bar.vertical ? "panel" : "bar"),
            island: root.islandShown,
            frame: bar.showFrame ? bar.frameThickness : 0,
            autoHide: bar.autoHide.enable,
            hiddenScreens: Object.keys(root.barHiddenScreens).length
        };
    }
    // How many items of one layout part the bar draws: ids this shell has, no divisors, the island only where it can be
    function drawnCount(list: var, islandAllowed: bool): int {
        let count = 0;
        const n = list?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const id = list[i];
            if (root.listHas(root.supportedItems, id) && !root.listHas(root.separatorItems, id)
                    && (id !== "dynamicIsland" || islandAllowed))
                count++;
        }
        return count;
    }

    // KeybindBridge's entry (hidden: true, false or "toggle"), on the screen Hyprland has focused
    function setFocusedBarHidden(hidden: var): void {
        const name = CA.Hypr.focusedMonitor?.name ?? "";
        root.setBarHidden(name, hidden === "toggle" ? !root.isBarHidden(name) : hidden === true);
    }

    // ---- the island expanded, and its session strip (per screen; screen names, replaced and never changed in place)
    //
    // Expanded: the island's full panel (bar/IslandPanel.qml: the media player card, notifications with their actions,
    // the timer, the session buttons) under the island. The fork's island never expands; its Super+M opened the media
    // card under the bar (modules/ii/mediaControls/MediaControls.qml) instead, so this panel is caelestia4's, built from
    // the fork's own parts. Opened by Super+M and the mediaControls IPC (KeybindBridge, only while barActive: the
    // Caelestia dashboard never opens then), a click on the pill and the bar's media item. On a vertical end-4 bar,
    // which has no island, Super+M opens the same panel at the top centre of the screen.
    // Session: the fork's DiSession strip in the pill (Lock, Sleep, Reboot, Shutdown), opened by Ctrl+Alt+Delete while
    // the island is on that screen, as the fork's session shortcut did (its SessionScreen.qml, diSessionOpen).
    // Both are cleared when the end-4 bar goes (onBarActiveChanged), when Super+J hides that screen's bar
    // (setBarHidden) and on the lock (below). Neither opens over a fullscreen window, like the drawers'
    // shortcuts (Shortcuts.qml); closing always works.
    //
    // The panel is the pill grown large (bar/IslandMorph.qml), so closing takes a moment: the shape shrinks back into
    // the pill. Three states per screen: open (islandExpandedOn), closing (islandClosingOn) and neither, and its window
    // exists only in the first two. islandDrawnOn: the shape is on screen in the pill's place, so the bar leaves its own
    // pill undrawn. dropIsland / dropIslands end everything at once, for when the pill or the view of it is gone.
    property var islandExpandedScreens: ({})
    property var islandSessionScreens: ({})
    property var islandClosingScreens: ({})
    property var islandDrawnScreens: ({})
    // What the open card covers of the bar, per screen: { x0, x1 } in that bar window's coordinates, or none. The bar's
    // items under it fade out while the card grows and come back while it shrinks (BarContent.qml): a card laid over
    // them would leave halves of buttons and slivers of groups showing past its corners
    property var islandCovers: ({})
    function islandCoverOn(screenName: string): var {
        return root.islandCovers[screenName] ?? null;
    }
    function setIslandCover(screenName: string, cover: var): void {
        if (!screenName || (!cover && !root.islandCovers[screenName]))
            return;
        const next = Object.assign({}, root.islandCovers);
        if (cover)
            next[screenName] = cover;
        else
            delete next[screenName];
        root.islandCovers = next;
    }
    function islandClosingOn(screenName: string): bool {
        return root.islandClosingScreens[screenName] === true;
    }
    function islandDrawnOn(screenName: string): bool {
        return root.islandDrawnScreens[screenName] === true;
    }
    function setIslandDrawn(screenName: string, drawn: bool): void {
        if (screenName && root.islandDrawnOn(screenName) !== drawn)
            root.islandDrawnScreens = root.nextScreens(root.islandDrawnScreens, screenName, drawn);
    }
    // The shape is back in the pill (or its window went): the window may go
    function islandClosed(screenName: string): void {
        root.setIslandDrawn(screenName, false);
        root.setIslandCover(screenName, null);
        if (root.islandClosingOn(screenName))
            root.islandClosingScreens = root.nextScreens(root.islandClosingScreens, screenName, false);
    }
    function dropIsland(screenName: string): void {
        root.islandClosed(screenName);
        if (root.islandExpandedOn(screenName))
            root.islandExpandedScreens = root.nextScreens(root.islandExpandedScreens, screenName, false);
        root.setIslandSession(screenName, false);
    }
    function dropIslands(): void {
        root.islandDrawnScreens = ({});
        root.islandCovers = ({});
        root.islandClosingScreens = ({});
        root.islandExpandedScreens = ({});
        root.islandSessionScreens = ({});
    }

    // Each bar's island, by screen: the panel's shape starts and ends on its pill, wherever the preset's layout put it
    property var islandItems: ({})
    function islandItemOn(screenName: string): Item {
        return root.islandItems[screenName] ?? null;
    }
    // A screen whose island is another one now (or none: a preset applied rebuilt the bar's items) loses its panel at
    // once: that panel was placed by the old pill, and the new one may be elsewhere
    function registerIsland(screenName: string, item: Item): void {
        const next = {};
        for (const name in root.islandItems) {
            if (root.islandItems[name] !== item)
                next[name] = root.islandItems[name];
        }
        if (screenName)
            next[screenName] = item;
        const was = root.islandItems;
        root.islandItems = next;
        for (const name of Object.keys(Object.assign({}, was, next))) {
            if (was[name] && was[name] !== next[name] && (root.islandExpandedOn(name) || root.islandClosingOn(name)))
                root.dropIsland(name);
        }
    }
    // Only its own entry: after a reload the new island may have registered before the old one goes
    function unregisterIsland(item: Item): void {
        root.registerIsland("", item);
    }
    function islandExpandedOn(screenName: string): bool {
        return root.islandExpandedScreens[screenName] === true;
    }
    function islandSessionOn(screenName: string): bool {
        return root.islandSessionScreens[screenName] === true;
    }
    // Where the island can be opened: the end-4 bar up and shown on that screen, not locked, no fullscreen window
    function islandOpenableOn(screenName: string, monitor: var): bool {
        return root.barActive && !!screenName && !root.isBarHidden(screenName) && !GlobalStates.screenLocked
            && !CA.Hypr.hasFullscreenWindow(monitor ?? null);
    }
    function nextScreens(set: var, screenName: string, open: bool): var {
        const next = Object.assign({}, set);
        if (open)
            next[screenName] = true;
        else
            delete next[screenName];
        return next;
    }
    // open: true, false or "toggle". Returns whether the island took it (false: nothing to open on that screen).
    function setIslandExpanded(screenName: string, open: var): bool {
        if (!screenName)
            return false;
        const want = open === "toggle" ? !root.islandExpandedOn(screenName) : open === true;
        if (want && !root.islandOpenableOn(screenName, root.monitorNamed(screenName)))
            return false;
        if (want === root.islandExpandedOn(screenName))
            return true;
        // Closing is noted before the panel stops being open, and dropped after it is open again: its window must not
        // go for the moment between. A shape not on screen yet has nothing to shrink, so it just goes
        if (!want && root.islandDrawnOn(screenName))
            root.islandClosingScreens = root.nextScreens(root.islandClosingScreens, screenName, true);
        root.islandExpandedScreens = root.nextScreens(root.islandExpandedScreens, screenName, want);
        if (want)
            root.islandClosingScreens = root.nextScreens(root.islandClosingScreens, screenName, false);
        else
            root.setIslandSession(screenName, false); // the strip was the open panel's: not left open in the pill
        return true;
    }
    // The session strip lives in the pill, so only a horizontal bar's island can take it (a vertical bar has no pill:
    // Ctrl+Alt+Delete opens Caelestia's session drawer there, as without a preset).
    function setIslandSession(screenName: string, open: var): bool {
        if (!screenName)
            return false;
        const want = open === "toggle" ? !root.islandSessionOn(screenName) : open === true;
        if (want && !(root.islandShown && root.islandOpenableOn(screenName, root.monitorNamed(screenName))))
            return false;
        if (want !== root.islandSessionOn(screenName))
            root.islandSessionScreens = root.nextScreens(root.islandSessionScreens, screenName, want);
        return true;
    }
    function monitorNamed(screenName: string): var {
        const mon = CA.Hypr.focusedMonitor;
        if (mon && mon.name === screenName)
            return mon;
        const screens = CA.Screens.screens;
        const n = screens?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (screens[i]?.name === screenName)
                return CA.Hypr.monitorFor(screens[i]);
        }
        return null;
    }
    // KeybindBridge's entries (open: true, false or "toggle"), on the screen Hyprland has focused. They return whether
    // the island took the call; KeybindBridge falls back to Caelestia's drawer otherwise (the session drawer; never the
    // dashboard while the end-4 bar is up).
    function setFocusedIslandExpanded(open: var): bool {
        return root.setIslandExpanded(CA.Hypr.focusedMonitor?.name ?? "", open);
    }
    function setFocusedIslandSession(open: var): bool {
        return root.setIslandSession(CA.Hypr.focusedMonitor?.name ?? "", open);
    }
    // The lock closes both: behind it nothing should wait open for the moment it is gone. Hyprlock (lock.useHyprlock)
    // never sets screenLocked: starting it notes the time in hyprlockAt instead (LockScreen.qml)
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked)
                root.dropIslands();
        }
        function onHyprlockAtChanged() {
            root.dropIslands();
        }
    }
    // A monitor that goes takes its panel along: it must not open by itself when the monitor is back
    Connections {
        target: CA.Screens
        function onScreensChanged() {
            const here = {};
            const screens = CA.Screens.screens;
            for (let i = 0; i < (screens?.length ?? 0); i++)
                here[screens[i]?.name ?? ""] = true;
            for (const name of Object.keys(Object.assign({}, root.islandExpandedScreens, root.islandClosingScreens, root.islandSessionScreens))) {
                if (!here[name])
                    root.dropIsland(name);
            }
        }
    }

    // Which screen edges the pointer is on, per screen ("<screen name>:<side>"), for the fork's frame and auto-hide.
    // Replaced, never mutated in place, so bindings on it update.
    property var frameHover: ({})
    function setFrameHover(screenName: string, side: string, hovered: bool): void {
        const key = `${screenName}:${side}`;
        if ((root.frameHover[key] ?? false) === hovered)
            return;
        const next = Object.assign({}, root.frameHover);
        next[key] = hovered;
        root.frameHover = next;
    }
    function isFrameHovered(screenName: string, side: string): bool {
        return root.frameHover[`${screenName}:${side}`] ?? false;
    }

    // ---- visualizer levels

    // The fork ran its own cava process for the bar. Here the levels come from Caelestia's cava (CA.Audio.cava, shared
    // with the desktop visualiser), and only while the end-4 bar is on screen, a layout or the island draws them,
    // something plays, the screen is not locked and at least one screen still shows the bar (Super+J). Otherwise the
    // service is not held and nothing is computed.
    // The island needs levels for the "wave" style, and for "dots" only when it hides its media controls (the fork's
    // rule in mediaControls/MediaControls.qml: with controls shown the dots do not draw levels).
    // An open expanded panel wants them too: its media card draws the wave (the fork ran cava while its media card was
    // open). That panel also shows on a vertical bar, so it does not need the island.
    readonly property bool visualizerWanted: root.barActive && !root.everyBarHidden
        && (root.layoutsHave("visualizer")
            || Object.keys(root.islandExpandedScreens).length > 0
            || (root.dynamicIslandEnabled
                && (Config.options.end4pc.bar.dynamicIsland.visualizerStyle === "wave"
                    || (Config.options.end4pc.bar.dynamicIsland.visualizerStyle === "dots"
                        && !Config.options.end4pc.bar.dynamicIsland.showMediaControls))))
        // The shell's own lock (modules/common/panels/lock/LockScreen.qml, loaded by the Caelestia family through
        // modules/ii/lock) is what sets screenLocked, on main and on the deploy branch alike. Hyprlock
        // (lock.useHyprlock) does not: behind it the levels keep coming, as they did before this port.
        && !GlobalStates.screenLocked
        && (MprisController.activePlayer?.isPlaying ?? false)

    // The fork's scale: 50 bands from 0 to 1000 (CA.Audio.cava gives 0 to 1, as many bands as Caelestia's setting).
    readonly property int visualizerBands: 50
    readonly property list<real> visualizerPoints: root.visualizerWanted
        ? root.resampled(CA.Audio.cava.values, root.visualizerBands, 1000) : []

    function resampled(values: var, count: int, scale: real): var {
        const n = values?.length ?? 0;
        if (n === 0)
            return [];
        const out = new Array(count);
        for (let i = 0; i < count; i++) {
            const pos = count === 1 ? 0 : i * (n - 1) / (count - 1);
            const low = Math.floor(pos);
            const high = Math.min(n - 1, low + 1);
            const mix = pos - low;
            out[i] = (values[low] * (1 - mix) + values[high] * mix) * scale;
        }
        return out;
    }

    // A ServiceRef holding the service is what makes Caelestia's cava run; set to null (the reference released) as soon
    // as nothing wants the levels, and CA.Audio is not even touched until then.
    ServiceRef {
        service: root.visualizerWanted ? CA.Audio.cava : null
    }
}
