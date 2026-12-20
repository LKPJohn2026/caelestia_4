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

    // Stays false until the horizontal bar is ported and wired in. A change that lands before that cannot hide the
    // Caelestia bar while no end-4 bar exists to replace it. Turning the whole feature off again is this one constant.
    readonly property bool ported: false

    // The bar ids this shell can draw. Must stay equal to preset-import's SUPPORTED_ITEMS and to the bar's id-to-file
    // map (a test pins the three together once the bar lands). Empty until then, like SUPPORTED_ITEMS.
    readonly property list<string> supportedItems: []

    readonly property var layouts: Config.options.end4pc.bar.layouts

    // Re-checked here although preset-import already filtered the ids: a stale or hand-edited config.json must not turn
    // the end-4 bar on with nothing it can draw.
    readonly property bool hasItems: root.anySupported(root.layouts.leftLayout)
        || root.anySupported(root.layouts.middleLayout)
        || root.anySupported(root.layouts.rightLayout)

    // The decision (plan D1): does the applied preset get the end-4 bar? presetsEnabled is part of it so turning presets
    // off always brings back the Caelestia bar, whatever panelFamily the last apply left behind.
    readonly property bool wanted: root.ported && Config.ready && Config.options.background.presetsEnabled
        && Config.options.panelFamily === "ii" && root.hasItems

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
    readonly property bool dockActive: root.barActive && Config.options.end4pc.dock.enable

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
    function anySupported(list: var): bool {
        const n = list?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (root.listHas(root.supportedItems, list[i]))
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
    readonly property bool dynamicIslandEnabled: root.layoutsHave("dynamicIsland")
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
    // something plays and the screen is not locked. Otherwise the service is not held and nothing is computed.
    // The island needs levels for the "wave" style, and for "dots" only when it hides its media controls (the fork's
    // rule in mediaControls/MediaControls.qml: with controls shown the dots do not draw levels).
    readonly property bool visualizerWanted: root.barActive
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
