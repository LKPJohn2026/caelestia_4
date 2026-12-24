// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiTimers.qml; caelestia4 changes: the glyph button the fork repeated in its timer, recording and media views as one file, with a hit area larger than the glyph
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// caelestia4: one button inside the island's pill. The glyph keeps the fork's size; what takes the pointer is this whole
// item, 24 px wide or more (at text size 100 %) and as tall as the pill (its row gives it the height). The fork's took 16 to 22 px, and a miss
// opened the panel or hit the button beside it. Rows place these edge to edge, so no two targets overlap.
Item {
    id: root
    property string icon: ""
    property real iconSize: Appearance.scaled(16)
    property color color: "white"
    // The button's name for assistive tools
    property string label: ""
    signal clicked()

    implicitWidth: Appearance.scaled(24)
    implicitHeight: Appearance.scaled(32)

    MaterialSymbol {
        anchors.centerIn: parent
        text: root.icon
        fill: 1
        iconSize: root.iconSize
        color: root.color
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: root.label
        onClicked: root.clicked()
    }
}
