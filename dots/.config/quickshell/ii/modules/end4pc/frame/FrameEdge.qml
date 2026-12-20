// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/frame/ScreenFrame.qml; caelestia4 changes: one edge of the frame, drawn inside Caelestia's own exclusion window for that edge (no windows of its own), reads end4pc.bar/end4pc.dock, visibility shared with the bar (BarControl), hover state in End4PcState
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.end4pc
import qs.modules.end4pc.bar

// caelestia4: one edge of the preset's own screen frame (end4pc.bar.showFrame): a solid strip on that screen edge, with
// the bar's edge left to the bar's own background under Hug. Caelestia's frame is hidden while the end-4 bar is up.
//
// The fork gives each edge its own layer-shell window; four more windows per screen cost about 80 MB here (each mapped
// window has its own GL state and buffers, whatever it draws). Caelestia already keeps one small window per screen edge
// for its exclusive zones (caelestia/drawers/Exclusions.qml), mapped at start and reserving nothing while the end-4 bar
// is up. So that window loads this item while End4PcState.caelestiaHidden, and takes from it its exclusive zone
// (`zone`), its size across the edge (`drawn`, only while `shown`) and its input region (`inputItem`). Those windows are
// mapped before any end-4 bar or dock, and Hyprland stacks exclusive zones in mapping order, so the frame always stays
// outermost without the bar waiting for it. BarControl reports the same edges to End4PcState, so the Caelestia drawers
// sit inside the frame. The strip takes input only where the fork's auto-hide bar or hover-to-reveal dock needs the
// edge hover (End4PcState.setFrameHover).
Item {
    id: root

    required property string side
    required property ShellScreen screen

    readonly property var conf: Config.options.end4pc.bar
    readonly property string screenName: root.screen?.name ?? ""
    readonly property bool horizontal: root.side === "top" || root.side === "bottom"
    // The window holding this item outlives the end-4 bar by End4PcState's switch gap (caelestiaHidden), so the
    // frame also needs barActive: it comes and goes with the bar, as the fork's frame window did
    readonly property bool shown: End4PcState.barActive && BarControl.frameVisibleFor(root.side)
    readonly property real zone: root.shown ? root.conf.frameThickness : 0
    readonly property real drawn: root.shown ? Math.max(1, root.conf.frameThickness) : 1
    readonly property bool needsInput: {
        if (!root.shown)
            return false;
        const dock = Config.options.end4pc.dock;
        const dockWants = End4PcState.dockActive && dock.hoverToReveal && dock.position === root.side;
        const barWants = root.conf.autoHide.enable && BarControl.barEdge === root.side;
        return dockWants || barWants;
    }
    // The window's input region: the strip only while an edge hover is wanted, otherwise none (clicks go through)
    readonly property Item inputItem: root.needsInput ? strip : null

    Rectangle {
        id: strip
        anchors.fill: parent
        color: Appearance.getColorFromName(root.conf.frameColor)
        visible: root.shown
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        enabled: root.needsInput
        onContainsMouseChanged: End4PcState.setFrameHover(root.screenName, root.side, containsMouse)
        // An edge that stops wanting input, or goes with the pointer on it, never reports the pointer leaving; a stale
        // "hovered" would keep an auto-hiding bar or a hover-to-reveal dock out
        onEnabledChanged: {
            if (!enabled)
                End4PcState.setFrameHover(root.screenName, root.side, false);
        }
    }
    Component.onDestruction: End4PcState.setFrameHover(root.screenName, root.side, false)
}
