// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/ButtonMouseArea.qml; caelestia4 changes: none
pragma ComponentBehavior: Bound
import QtQuick

// MouseArea that contains good defaults for buttons
MouseArea {
    id: root
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
}
