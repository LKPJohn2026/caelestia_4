pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.bar as Bar
import qs.modules.end4pc as E4PC // caelestia4: keep (the one switch between the Caelestia and the end-4 bar)
import qs.modules.end4pc.frame as E4PCFrame // caelestia4: the end-4 frame's edges, drawn in these windows

Scope {
    id: root

    required property ShellScreen screen
    required property Bar.BarWrapper bar
    // caelestia4 (plan D1, PR4): while a preset's end-4 bar is up, the Caelestia bar and frame reserve nothing on any
    // edge: the end-4 bar and dock reserve their own room, and windows reach the screen edges elsewhere.
    readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden

    ExclusionZone {
        side: "left"
        caelestiaZone: root.bar.exclusiveZone
    }

    ExclusionZone {
        side: "top"
    }

    ExclusionZone {
        side: "right"
    }

    ExclusionZone {
        side: "bottom"
    }

    component ExclusionZone: StyledWindow {
        id: zoneWindow

        required property string side
        // What this edge reserves with the Caelestia bar up: the frame, or on the bar's edge the bar
        property int caelestiaZone: contentItem.Config.border.thickness
        // caelestia4: while the end-4 bar is up, this window also carries the preset's screen frame on its edge. A
        // window of its own per edge cost about 20 MB each (4 per screen); this one is mapped at start anyway, which
        // also keeps the frame's exclusive zone outside the end-4 bar's and dock's (Hyprland stacks them in mapping
        // order). E4PCFrame.FrameEdge decides everything about the strip (whether it shows, its thickness, colour and
        // edge hover); the window only reserves its zone, stretches along the edge while it shows and takes input
        // where it asks. With the Caelestia bar up it is the 1 px, input-less window it always was.
        readonly property Item frameEdge: frameLoader.item
        readonly property bool frameShown: root.end4BarActive && (zoneWindow.frameEdge?.shown ?? false)
        readonly property bool horizontal: zoneWindow.side === "top" || zoneWindow.side === "bottom"

        screen: root.screen
        name: "border-exclusion"
        exclusiveZone: root.end4BarActive ? (zoneWindow.frameEdge?.zone ?? 0) : zoneWindow.caelestiaZone
        mask: Region {
            item: root.end4BarActive ? (zoneWindow.frameEdge?.inputItem ?? null) : null
        }
        anchors {
            left: zoneWindow.side === "left" || (zoneWindow.horizontal && zoneWindow.frameShown)
            right: zoneWindow.side === "right" || (zoneWindow.horizontal && zoneWindow.frameShown)
            top: zoneWindow.side === "top" || (!zoneWindow.horizontal && zoneWindow.frameShown)
            bottom: zoneWindow.side === "bottom" || (!zoneWindow.horizontal && zoneWindow.frameShown)
        }
        implicitWidth: !zoneWindow.horizontal && zoneWindow.frameShown ? zoneWindow.frameEdge.drawn : 1
        implicitHeight: zoneWindow.horizontal && zoneWindow.frameShown ? zoneWindow.frameEdge.drawn : 1

        Loader {
            id: frameLoader
            anchors.fill: parent
            active: root.end4BarActive
            sourceComponent: E4PCFrame.FrameEdge {
                side: zoneWindow.side
                screen: root.screen
            }
        }
    }
}
