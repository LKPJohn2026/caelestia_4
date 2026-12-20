// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), GlobalStates.qml; caelestia4 changes: only the bar's and dock's extra states, plus the one gate that picks the end-4 or the Caelestia bar
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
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

    // The bar ids this shell can draw. Must stay equal to preset-import's SUPPORTED_ITEMS and to BarContent's itemFiles
    // map (tools/tests/preset-import pins the three together).
    readonly property list<string> supportedItems: ["activeWindow", "avatar", "batteryIndicator", "bluetooth",
        "clockWidget", "divisor", "docktoPanel", "hyprlandXkbIndicator", "launcherButton", "leftSidebarButton", "media",
        "networkSpeed", "powerButton", "resources", "sysTray", "systemIcons", "updatesCount", "utilButtons", "visualizer",
        "weatherBar", "workspaces"]

    readonly property var layouts: Config.options.end4pc.bar.layouts

    // Re-checked here although preset-import already filtered the ids: a stale or hand-edited config.json must not turn
    // the end-4 bar on with nothing it can draw. A divisor draws only a dot between items, so a layout of divisors alone
    // is an empty bar (preset-import's SEPARATOR_ITEMS, the same ids). The tray counts although it may be empty: it can
    // fill at any moment, and the bar must not come and go with it.
    readonly property bool hasItems: root.anySupported(root.layouts.leftLayout)
        || root.anySupported(root.layouts.middleLayout)
        || root.anySupported(root.layouts.rightLayout)

    // The decision (plan D1): does the applied preset get the end-4 bar? presetsEnabled is part of it so turning presets
    // off always brings back the Caelestia bar, whatever panelFamily the last apply left behind.
    // The vertical bar is not ported (PR8): the importer never writes panelFamily "ii" for a vertical preset, and a
    // stale or hand-edited vertical config must not hide the Caelestia bar while no end-4 bar loads (the loaders need
    // !vertical too), so it counts here as no end-4 bar.
    readonly property bool wanted: root.ported && Config.ready && Config.options.background.presetsEnabled
        && Config.options.panelFamily === "ii" && root.hasItems && !Config.options.end4pc.bar.vertical

    // The two sides never share a frame (the owner's rule: strictly one bar). Flipping both from `wanted` at once is not
    // enough: a window that goes away is unmapped some frames after its loader lets go, while the other side draws at
    // once, so in the VM both bars showed together for up to ~150 ms. So the side that leaves goes at once and the side
    // that comes waits switchGap ms: for that moment there is no bar at all, never two.
    //  - barActive: the end-4 side is up. Every end-4 loader reads it; true only switchGap ms after `wanted` turned on
    //    (the Caelestia side has been gone that long), false the moment `wanted` turns off.
    //  - caelestiaHidden: the Caelestia bar, frame, edges and zones are down. Every Caelestia hide point reads it; true
    //    the moment `wanted` turns on, false only switchGap ms after the end-4 side went.
    readonly property int switchGap: 200
    property bool end4Up: false
    property bool caelestiaHeld: false
    readonly property bool barActive: root.end4Up && root.wanted
    readonly property bool caelestiaHidden: root.wanted || root.end4Up || root.caelestiaHeld

    onWantedChanged: root.followWanted()
    Component.onCompleted: root.followWanted()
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
    readonly property int reservedTop: root.barActive ? root.barReservedTop : 0
    readonly property int reservedBottom: root.barActive ? root.barReservedBottom + (root.dockActive ? root.dockReservedBottom : 0) : 0
    readonly property int reservedLeft: root.barActive ? root.barReservedLeft + (root.dockActive ? root.dockReservedLeft : 0) : 0
    readonly property int reservedRight: root.barActive ? root.barReservedRight + (root.dockActive ? root.dockReservedRight : 0) : 0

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
    property bool diSessionOpen: false
    property string osdIndicatorType: "volume"
    // Only an island the bar can draw (it is not ported until PR9): a hand-edited layout naming it changes nothing.
    readonly property bool dynamicIslandEnabled: root.listHas(root.supportedItems, "dynamicIsland")
        && root.layoutsHave("dynamicIsland")
    // The fork held the bar back for 3 s after start while its own lock screen came up. This shell's lock is not the
    // fork's, so nothing waits on it.
    readonly property bool startupLockPending: false
    // The fork's right-click bar style editor writes to config; it is not ported (plan D5), so it is never open.
    readonly property bool barStyleEditorOpen: false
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
    }
    // Forgotten when the end-4 bar goes: a screen hidden under one preset must not come back hidden under the next
    // one (or the next time this preset is applied), long after anyone remembers pressing Super+J.
    onBarActiveChanged: {
        if (!root.barActive)
            root.barHiddenScreens = ({});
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
    // KeybindBridge's entry (hidden: true, false or "toggle"), on the screen Hyprland has focused
    function setFocusedBarHidden(hidden: var): void {
        const name = CA.Hypr.focusedMonitor?.name ?? "";
        root.setBarHidden(name, hidden === "toggle" ? !root.isBarHidden(name) : hidden === true);
    }

    // ---- the frame maps before the bar (CaelestiaFamily): Hyprland stacks exclusive zones in mapping order, so the
    // bar's loader waits for this while end4pc.bar.showFrame is on. Written only by ScreenFrame: true a moment after
    // its windows are made, false when it goes. Turning showFrame on while the bar is up therefore drops the bar for
    // that moment and brings it back outside-in (no bar for a frame or two, never the Caelestia one: that side reads
    // caelestiaHidden, which does not look at this).
    property bool frameReady: false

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
    // ScreenFrame on its way out: a strip destroyed under the pointer never reports the pointer leaving, and a stale
    // "hovered" would keep an auto-hiding bar revealed after the frame is gone
    function clearFrameHover(): void {
        root.frameHover = ({});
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
    readonly property bool visualizerWanted: root.barActive && !root.everyBarHidden
        && (root.layoutsHave("visualizer")
            || (root.dynamicIslandEnabled
                && (Config.options.end4pc.bar.dynamicIsland.visualizerStyle === "wave"
                    || (Config.options.end4pc.bar.dynamicIsland.visualizerStyle === "dots"
                        && !Config.options.end4pc.bar.dynamicIsland.showMediaControls))))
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
