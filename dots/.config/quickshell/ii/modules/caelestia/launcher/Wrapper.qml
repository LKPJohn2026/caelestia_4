pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.end4pc as E4PC // caelestia4: keep (the end-4 bar switch: the frame is hidden while it is up)
import qs.modules.caelestia.components
import qs.modules.caelestia.launcher.services
import qs.modules.common as E4C // caelestia4: keep

Item {
    id: root

    // caelestia4 (plan PR4): the frame as drawn on this screen (critique A6: Caelestia's Config is per screen): 0 while
    // a preset's end-4 bar replaces the Caelestia bar and frame. border.thickness itself stays the owner's setting.
    readonly property real frameThickness: Config.border.thickness * (E4PC.End4PcState.caelestiaHidden ? 0 : 1)

    required property ShellScreen screen
    required property ScreenState screenState
    required property var panels

    readonly property bool shouldBeActive: screenState.launcher && Config.launcher.enabled

    readonly property real maxHeight: {
        let max = (screen?.height ?? 0) - root.frameThickness * 2 - E4PC.End4PcState.reservedTop - E4PC.End4PcState.reservedBottom + Tokens.padding.extraLarge; // caelestia4: + the end-4 edges
        if (screenState.dashboard)
            max -= panels.dashboard.nonAnimHeight;
        return max;
    }

    property real offsetScale: shouldBeActive ? 0 : 1

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            implicitHeight = Qt.binding(() => content.implicitHeight);
        else
            implicitHeight = implicitHeight; // Break binding during close anim
    }

    // caelestia4: the settings' index, for the mixed list, once the launcher has slid in: it takes a moment to make
    onOffsetScaleChanged: {
        const unified = E4C.Config.options.search.unified;
        if (offsetScale === 0 && shouldBeActive && unified.enable && unified.settings)
            Qt.callLater(NexusSettings.prepare);
    }

    visible: offsetScale < 1
    anchors.bottomMargin: (-implicitHeight - 5) * offsetScale
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 630 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    Component.onCompleted: Qt.callLater(() => Apps) // Load apps on init

    Behavior on offsetScale {
        Anim {}
    }

    Loader {
        id: content

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter

        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            screenState: root.screenState
            panels: root.panels
            maxHeight: root.maxHeight
        }
    }
}
