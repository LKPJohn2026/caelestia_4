import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters
import qs.modules.caelestia.nexus.common

// caelestia4: a preset in Nexus > Wallpaper & style > Presets: a WallItem with a badge on its picture (Community,
// Installed) and, for an installed one, Update and Uninstall buttons over it while hovered, plus Reset dock pins when
// pins changed on the dock are kept for it. Uninstall asks for a
// second click (the label says so for a few seconds). A quieter tag at the picture's bottom says which bar the preset
// gives (end-4 bar or Caelestia bar), so nobody is surprised when applying it swaps the bar
Item {
    id: root

    property alias source: wall.source
    property string text
    property string badge
    property string barTag // "end-4 bar" / "Caelestia bar"; empty when not known (a preset not installed yet)
    property bool actions // the Update and Uninstall buttons
    property bool ownPins // dock pins changed on the dock are kept for this preset: the Reset dock pins button
    property bool confirming

    signal clicked
    signal updateClicked
    signal resetPinsClicked
    signal uninstallClicked

    Layout.fillWidth: true
    implicitHeight: wall.implicitHeight

    WallItem {
        id: wall

        anchors.left: parent.left
        anchors.right: parent.right

        imgHeight: width * 9 / 16
        // the card's caption says what the pin button does while it is hovered (icon buttons here have no tooltip)
        text: root.confirming ? Tr.tr("Uninstall? Click again") : resetHover.hovered ? Tr.tr("Reset dock pins") : root.text
        onClicked: root.clicked()
    }

    HoverHandler {
        id: hover
    }

    StyledRect {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: Tokens.padding.small

        visible: root.badge
        implicitWidth: badgeText.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: badgeText.implicitHeight + Tokens.padding.extraSmall * 2
        radius: Tokens.rounding.full
        color: Colours.palette.m3secondaryContainer

        StyledText {
            id: badgeText

            anchors.centerIn: parent
            text: root.badge
            color: Colours.palette.m3onSecondaryContainer
            font: Tokens.font.label.small
        }
    }

    // At the picture's bottom left, away from the badge and the hover buttons: the bar is worth knowing but not the
    // first thing read, so it takes muted surface colours (a little see-through) rather than the badge's accent
    StyledRect {
        x: Tokens.padding.small
        y: wall.imgHeight - height - Tokens.padding.small

        visible: root.barTag
        implicitWidth: barText.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: barText.implicitHeight + Tokens.padding.extraSmall * 2
        radius: Tokens.rounding.full
        color: Qt.alpha(Colours.palette.m3surfaceContainer, 0.85)

        StyledText {
            id: barText

            anchors.centerIn: parent
            text: root.barTag
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
        }
    }

    Row {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.small
        spacing: Tokens.spacing.extraSmall

        visible: root.actions && root.enabled && (hover.hovered || root.confirming)

        IconButton {
            icon: "cloud_sync"
            type: IconButton.Tonal
            isRound: true
            onClicked: root.updateClicked()
        }

        // the preset's own dock pins again (and at once, when it is the preset in use: PresetSelect.resetPins)
        IconButton {
            visible: root.ownPins
            icon: "keep_off"
            type: IconButton.Tonal
            isRound: true
            Accessible.name: Tr.tr("Reset dock pins")
            onClicked: root.resetPinsClicked()

            HoverHandler {
                id: resetHover
            }
        }

        IconButton {
            icon: root.confirming ? "delete_forever" : "delete"
            type: IconButton.Tonal
            isRound: true
            inactiveColour: root.confirming ? Colours.palette.m3errorContainer : Colours.palette.m3secondaryContainer
            inactiveOnColour: root.confirming ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSecondaryContainer
            onClicked: {
                if (root.confirming) {
                    root.confirming = false;
                    confirmTimer.stop();
                    root.uninstallClicked();
                } else {
                    root.confirming = true;
                    confirmTimer.restart();
                }
            }
        }
    }

    Timer {
        id: confirmTimer

        interval: 4000
        onTriggered: root.confirming = false
    }
}
