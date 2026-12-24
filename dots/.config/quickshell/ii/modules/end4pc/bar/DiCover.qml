// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiMedia.qml; caelestia4 changes: the pill's cover art as a picture of any size, for the panel's shape to carry from the pill into the player card
import QtQuick
import Qt5Compat.GraphicalEffects
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// caelestia4: the playing track's cover while the island is (or grows into) its panel: one picture from the pill's 24 or
// 32 px to the player's 114 px (IslandMorph.qml gives it its place and radius). At the pill's size it must look exactly
// like DiMedia's, whose picture it stands in for: the same request to Qt's image cache, so it is there at once, and no
// fade when it loads. The sharper picture for the large size comes over it when it is ready.
Item {
    id: root
    property string source: ""
    property real radius: 0
    // The pill's cover size, the one Qt already holds the picture for
    property real pillSize: Appearance.scaled(24)
    property real fullSize: Appearance.scaled(114)
    // 0 in the pill, 1 in the card
    property real progress: 0
    // Nothing more to wait for before this can stand in for the pill's cover
    readonly property bool settled: root.source === "" || small.status === Image.Ready || small.status === Image.Error

    Rectangle {
        id: face
        anchors.fill: parent
        radius: root.radius
        color: Appearance.colors.colLayer1

        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: face.width
                height: face.height
                radius: face.radius
            }
        }

        Image {
            id: small
            anchors.fill: parent
            source: root.source
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            sourceSize: WidgetScale.sourceSize(small, root.pillSize, root.pillSize)
            visible: root.source !== "" && (status === Image.Ready || (kept && status === Image.Loading))
            // The next track's cover comes over the last one, not over a bare square
            property bool kept: false
            onStatusChanged: kept = status === Image.Ready || (kept && status === Image.Loading)
        }
        Image {
            id: large
            anchors.fill: parent
            source: root.source
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            // Its own copy: kept in Qt's cache it would stay after the panel is gone
            cache: false
            sourceSize: WidgetScale.sourceSize(large, root.fullSize, root.fullSize)
            opacity: Math.max(0, Math.min(1, root.progress * 4))
            visible: small.visible && status === Image.Ready && opacity > 0
        }
        MaterialSymbol {
            anchors.centerIn: parent
            text: "music_note"
            iconSize: Appearance.scaled(14) + Math.max(0, root.progress) * Appearance.scaled(26)
            color: Appearance.colors.colOnLayer1
            visible: !small.visible
        }
    }
}
