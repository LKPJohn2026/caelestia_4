pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import qs.modules.end4pc as E4PC // caelestia4: keep (the end-4 bar switch: the frame is hidden while it is up)
import qs.modules.caelestia.components

Item {
    id: root

    // caelestia4 (plan PR4): the frame as drawn on this screen (critique A6: Caelestia's Config is per screen): 0 while
    // a preset's end-4 bar replaces the Caelestia bar and frame. border.thickness itself stays the owner's setting.
    readonly property real frameThickness: Config.border.thickness * (E4PC.End4PcState.caelestiaHidden ? 0 : 1)

    required property ScreenState screenState
    readonly property Props props: Props {}

    readonly property bool shouldBeActive: screenState.sidebar && Config.sidebar.enabled
    property real offsetScale: shouldBeActive ? 0 : 1
    readonly property int panelWidth: Math.round(Tokens.sizes.sidebar.width * Math.max(1, Config.appearance.font.scale)) // caelestia4: wider with a larger text (Nexus)

    visible: offsetScale < 1
    anchors.rightMargin: (-implicitWidth - 5) * offsetScale
    implicitWidth: panelWidth
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    Loader {
        id: content

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.leftMargin: Tokens.padding.large
        anchors.margins: CUtils.clamp(anchors.leftMargin - root.frameThickness, 0, anchors.leftMargin)
        anchors.bottomMargin: 0

        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            implicitWidth: root.panelWidth - content.anchors.leftMargin - content.anchors.margins
            props: root.props
            screenState: root.screenState
        }
    }
}
