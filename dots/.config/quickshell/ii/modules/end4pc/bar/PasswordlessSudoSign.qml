// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/UpdatesCount.qml (the shape of a bar item); caelestia4 changes: new item: sudo asks for no password for now, and for how long still; not a layout id
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.modules.caelestia.adapters as CA

// caelestia4: the red icon Caelestia's own bar shows while Passwordless sudo is on (modules/caelestia/adapters/
// PasswordlessSudo.qml), for the end-4 bars that stand in for it. A click ends it, which asks nothing. No preset can name
// or leave out this item: both bar contents place it themselves, beside the preset's items, and only while it is on.
MouseArea {
    id: root
    property bool vertical: false
    readonly property color contentColor: Appearance.colors.colOnError

    implicitWidth: vertical ? End4PcAppearance.verticalBarWidth : content.implicitWidth
    implicitHeight: vertical ? content.implicitHeight : End4PcAppearance.barHeight

    cursorShape: Qt.PointingHandCursor
    onClicked: CA.PasswordlessSudo.turnOff()

    GridLayout {
        id: content
        anchors.centerIn: parent
        columns: root.vertical ? 1 : 2
        columnSpacing: Appearance.scaled(4)
        rowSpacing: 0

        MaterialSymbol {
            Layout.alignment: Qt.AlignCenter
            text: "lock_open"
            fill: 1
            iconSize: Appearance.font.pixelSize.larger
            color: root.contentColor
        }

        // Empty until restart. In a vertical bar smaller where a language's unit is too long for it
        StyledText {
            Layout.alignment: Qt.AlignCenter
            Layout.maximumWidth: root.vertical ? End4PcAppearance.verticalBarWidth - Appearance.scaled(12) : -1
            visible: text.length > 0
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: root.vertical ? Text.HorizontalFit : Text.FixedSize
            minimumPixelSize: 7
            font.pixelSize: root.vertical ? Appearance.font.pixelSize.smallest : Appearance.font.pixelSize.small
            color: root.contentColor
            text: CA.PasswordlessSudo.remaining
        }
    }
}
