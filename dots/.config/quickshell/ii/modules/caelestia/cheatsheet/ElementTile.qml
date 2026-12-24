import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters

// caelestia4: periodic table tile (end-4 cheatsheet ElementTile) in Caelestia style
StyledRect {
    id: root

    required property var modelData // { number, symbol, name, weight, type }
    readonly property bool empty: modelData.type === "empty"
    // The tile grows with its texts (the text size set in Nexus). The table makes it smaller, texts too, where the page
    // has no room for that
    readonly property int naturalSize: Math.round(66 * Math.max(1, Config.appearance.font.scale))
    property int size: naturalSize
    readonly property real fit: size / naturalSize
    readonly property font labelFont: Tokens.font.label.builders.small.size(Math.round(Tokens.font.label.small.pointSize * root.fit)).build()

    implicitWidth: size
    implicitHeight: size
    radius: Tokens.rounding.small
    color: empty ? "transparent" : Colours.tPalette.m3surfaceContainer

    StyledText {
        visible: !root.empty
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: 4
        text: root.modelData.number ?? ""
        font: root.labelFont
        color: Colours.palette.m3onSurfaceVariant
    }

    StyledText {
        visible: !root.empty
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 4
        text: root.modelData.weight ?? ""
        font: root.labelFont
        color: Colours.palette.m3outline
    }

    StyledText {
        visible: !root.empty
        anchors.centerIn: parent
        text: root.modelData.symbol ?? ""
        font: Tokens.font.title.builders.medium.size(Math.round(Tokens.font.title.medium.pointSize * root.fit)).build()
        color: Colours.palette.m3primary
    }

    StyledText {
        visible: !root.empty
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        width: parent.width - 6
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        // Long names (Rutherfordium, マグネシウム) shrink before they are cut
        fontSizeMode: Text.HorizontalFit
        minimumPointSize: 6
        text: root.modelData.name ? Tr.trCtx(root.modelData.name, "chemical element") : ""
        font: root.labelFont
        color: Colours.palette.m3onSurfaceVariant
    }
}
