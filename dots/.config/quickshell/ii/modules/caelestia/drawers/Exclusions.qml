pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.bar as Bar
import qs.modules.end4pc as E4PC // caelestia4: keep (the one switch between the Caelestia and the end-4 bar)

Scope {
    id: root

    required property ShellScreen screen
    required property Bar.BarWrapper bar
    // caelestia4 (plan D1, PR4): while a preset's end-4 bar is up, the Caelestia bar and frame reserve nothing on any
    // edge: the end-4 bar and dock reserve their own room, and windows reach the screen edges elsewhere.
    readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden

    ExclusionZone {
        anchors.left: true
        exclusiveZone: root.end4BarActive ? 0 : root.bar.exclusiveZone
    }

    ExclusionZone {
        anchors.top: true
    }

    ExclusionZone {
        anchors.right: true
    }

    ExclusionZone {
        anchors.bottom: true
    }

    component ExclusionZone: StyledWindow {
        screen: root.screen
        name: "border-exclusion"
        exclusiveZone: root.end4BarActive ? 0 : contentItem.Config.border.thickness
        mask: Region {}
        implicitWidth: 1
        implicitHeight: 1
    }
}
