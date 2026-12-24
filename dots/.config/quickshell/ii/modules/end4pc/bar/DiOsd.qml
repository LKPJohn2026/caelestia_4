// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiOsd.qml; caelestia4 changes: the icon and value come from the island (Caelestia's audio and brightness adapters for this bar's screen, never the focused monitor's name), the island is reached through `di`, the value in the island's contentColor
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc.widgets

// caelestia4: the island's OSD: volume, microphone, brightness or gamma, whichever changed last (DynamicIsland.showOsd)
RowLayout {
    id: diOsdRoot
    required property Item di
    anchors {
        fill: parent
        leftMargin: diOsdRoot.di.isMaterial ? 0 : Appearance.scaled(4)
        rightMargin: Appearance.scaled(10)
    }
    spacing: Appearance.scaled(6)

    MaterialShapeWrappedMaterialSymbol {
        Layout.alignment: Qt.AlignVCenter
        wrappedShape: MaterialShape.Shape.Cookie12Sided
        color: Appearance.colors.colPrimary
        colSymbol: Appearance.colors.colOnPrimary
        text: diOsdRoot.di.osdIcon()
        iconSize: diOsdRoot.di.isMaterial ? Appearance.scaled(20) : Appearance.scaled(16)
        fill: 1
        padding: Appearance.scaled(4)
    }

    Item {
        Layout.fillWidth: true
    }

    StyledText {
        Layout.alignment: Qt.AlignVCenter
        text: diOsdRoot.di.osdValueText()
        textFormat: Text.PlainText
        font.pixelSize: diOsdRoot.di.isMaterial ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.small
        font.features: {
            "tnum": 1
        }
        color: diOsdRoot.di.contentColor
    }
}
