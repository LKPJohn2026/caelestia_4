// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Divisor.qml; caelestia4 changes: reads end4pc.bar
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// caelestia4: the bar's divider (layout id "divisor", the one id besides visualizer a layout may repeat): a line, a dot
// or plain space, per the preset's end4pc.bar.divider.
Item {
    id: root
    property color contentColor: Appearance.colors.colOnLayer0
    property bool contentColorOverridden: false
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property real btnSize: Appearance.scaled(40)
    property real btnSpacing: Appearance.scaled(2)
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    property string style: Config.options.end4pc.bar.divider.style // "rect" - "dot" - "space"
    property int dividerSpacing: Appearance.scaled(Config.options.end4pc.bar.divider.spacing)

    width: vertical ? btnSize : (root.style === "space" ? root.dividerSpacing : root.style === "dot" ? dotText.implicitWidth + Appearance.scaled(10) : (1 + btnSpacing * 3))
    height: vertical ? (root.style === "space" ? root.dividerSpacing : root.style === "dot" ? dotText.implicitHeight - Appearance.scaled(4) : (1 + btnSpacing * 3)) : btnSize

    Rectangle {
        visible: root.style === "rect"
        anchors.centerIn: parent
        width: root.vertical ? Math.round(root.btnSize * 0.6) : 1
        height: root.vertical ? 1 : Math.round(root.btnSize * 0.6)
        color: root.isMaterial ? Appearance.colors.colPrimary : (root.contentColorOverridden ? Qt.alpha(root.contentColor, 0.4) : Appearance.colors.colOutlineVariant)
    }

    StyledText {
        id: dotText
        visible: root.style === "dot"
        anchors.centerIn: parent
        text: "• "
        color: root.isMaterial ? Appearance.colors.colPrimary : root.contentColor
        font.pixelSize: Appearance.font.pixelSize.normal
    }
}
