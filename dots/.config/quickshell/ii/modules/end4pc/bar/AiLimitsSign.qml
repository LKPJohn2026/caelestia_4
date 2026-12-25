// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/UpdatesCount.qml (the shape of a bar item); caelestia4 changes: new item: how much of the Claude and Codex plans' limits is used; not a layout id
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.modules.caelestia.adapters as CA

// caelestia4: the AI limits icon of Caelestia's own bar (modules/caelestia/adapters/AiLimits.qml) for the end-4 bars that
// stand in for it: the highest percent used of any limit, coloured as the updates counter is when it warns. Hovering it
// opens Caelestia's popout (PopoutControl); a click does nothing. No preset can name or leave out this item: both bar
// contents place it themselves, and only while its setting is on and a number is known.
Item {
    id: root
    property bool vertical: false
    readonly property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    readonly property color contentColor: CA.AiLimits.level === "high" ? Appearance.m3colors.m3error
        : CA.AiLimits.level === "warn" ? Appearance.colors.colTertiary
        : root.isMaterial ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1

    implicitWidth: vertical ? End4PcAppearance.verticalBarWidth : content.implicitWidth
    implicitHeight: vertical ? content.implicitHeight : End4PcAppearance.barHeight

    GridLayout {
        id: content
        anchors.centerIn: parent
        columns: root.vertical ? 1 : 2
        columnSpacing: Appearance.scaled(4)
        rowSpacing: 0

        MaterialSymbol {
            Layout.alignment: Qt.AlignCenter
            text: "data_usage"
            iconSize: Appearance.font.pixelSize.larger
            color: root.contentColor
        }

        StyledText {
            Layout.alignment: Qt.AlignCenter
            textFormat: Text.PlainText
            font.pixelSize: root.vertical ? Appearance.font.pixelSize.smallest : Appearance.font.pixelSize.small
            font.features: {
                "tnum": 1
            }
            color: root.contentColor
            text: `${Math.max(0, CA.AiLimits.percent)}%`
        }
    }
}
