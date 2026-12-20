// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/frame/ScreenFrame.qml; caelestia4 changes: reads end4pc.bar/end4pc.dock, one per Caelestia screen, visibility shared with the bar (BarControl), hover state in End4PcState
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.modules.end4pc
import qs.modules.end4pc.bar
import qs.modules.caelestia.adapters as CA

// caelestia4: the preset's own screen frame (end4pc.bar.showFrame): a solid strip on each screen edge, with the bar's
// edge left to the bar's own background under Hug. It replaces Caelestia's frame, which is hidden while the end-4 bar
// is up (End4PcState.caelestiaHidden). Loaded with the bar, by the panel family's loader, only while
// End4PcState.barActive and showFrame; each strip reserves its own thickness (exclusive zone), and BarControl reports
// the same edges to End4PcState so the Caelestia drawers sit inside the frame. A strip takes input only where the
// fork's auto-hide bar or hover-to-reveal dock needs the edge hover (End4PcState.setFrameHover).
Scope {
    id: root
    readonly property var conf: Config.options.end4pc.bar
    readonly property real frameThickness: root.conf.frameThickness
    readonly property color frameColor: Appearance.getColorFromName(root.conf.frameColor)

    // The bar's loader waits for End4PcState.frameReady (CaelestiaFamily: exclusive zones stack in mapping order, and
    // the frame must be outside the bar). The strips below are made with this Scope; the short wait gives them time to
    // be configured and mapped by the compositor before the bar's window is even created. On the way out the flag and
    // the edge hover are cleared, so a later showFrame waits again and no edge stays "hovered".
    Timer {
        running: true
        interval: 50
        onTriggered: End4PcState.frameReady = true
    }
    Component.onDestruction: {
        End4PcState.frameReady = false;
        End4PcState.clearFrameHover();
    }

    function frameVisibleFor(side: string): bool {
        return BarControl.frameVisibleFor(side);
    }

    function edgeNeedsInput(side: string): bool {
        if (!root.frameVisibleFor(side))
            return false;
        const dock = Config.options.end4pc.dock;
        const dockWants = End4PcState.dockActive && dock.hoverToReveal && dock.position === side;
        const barWants = root.conf.autoHide.enable && BarControl.barEdge === side;
        return dockWants || barWants;
    }

    component FrameHoverArea: MouseArea {
        required property string side
        required property string screenName
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        enabled: root.edgeNeedsInput(side)
        onContainsMouseChanged: End4PcState.setFrameHover(screenName, side, containsMouse)
    }

    // One strip per edge, as the fork has it
    component FrameStrip: PanelWindow {
        id: strip
        required property string side
        required property ShellScreen frameScreen
        readonly property bool horizontal: strip.side === "top" || strip.side === "bottom"
        screen: strip.frameScreen
        // caelestia4: every strip stays mapped, even on an edge with no frame (the bar's own edge under Hug): there it is
        // 1 px, transparent, takes no input (empty mask) and reserves nothing. Layer-shell stacks exclusive zones in
        // mapping order, so a strip mapped later (say a per-workspace preset leaving Hug while the bar stays up) would
        // sit between the bar and the screen edge. Mapped from the start, the frame always stays outermost.
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: root.frameVisibleFor(strip.side) ? root.frameThickness : 0
        WlrLayershell.namespace: "quickshell:screenframe"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        color: "transparent"
        readonly property int drawn: root.frameVisibleFor(strip.side) ? Math.max(1, root.frameThickness) : 1
        implicitHeight: strip.horizontal ? strip.drawn : 0
        implicitWidth: strip.horizontal ? 0 : strip.drawn
        anchors {
            top: strip.side !== "bottom"
            bottom: strip.side !== "top"
            left: strip.side !== "right"
            right: strip.side !== "left"
        }
        mask: Region {
            item: root.edgeNeedsInput(strip.side) ? stripRect : null
        }

        Rectangle {
            id: stripRect
            anchors.fill: parent
            color: root.frameColor
            visible: root.frameVisibleFor(strip.side)
        }

        FrameHoverArea {
            side: strip.side
            screenName: strip.frameScreen?.name ?? ""
        }
    }

    Variants {
        model: CA.Screens.screens

        Scope {
            id: frameGroup
            required property ShellScreen modelData

            FrameStrip {
                side: "top"
                frameScreen: frameGroup.modelData
            }
            FrameStrip {
                side: "bottom"
                frameScreen: frameGroup.modelData
            }
            FrameStrip {
                side: "left"
                frameScreen: frameGroup.modelData
            }
            FrameStrip {
                side: "right"
                frameScreen: frameGroup.modelData
            }
        }
    }
}
