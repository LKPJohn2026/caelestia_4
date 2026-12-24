// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/UtilButton.qml; caelestia4 changes: its own vertical property (the fork read an unbound name), this shell's animation curve
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.models
import qs.modules.common.functions

Item {
    id: root
    signal clicked(event: var)
    property alias iconText: symbol.text
    property bool isActive: false
    property bool forceHovered: false
    // caelestia4: the fork read `vertical` from the caller's scope, which a separate file cannot see; UtilButtons sets it
    property bool vertical: false

    implicitWidth: root.vertical ? Appearance.scaled(26) : (hovered ? Appearance.scaled(54) : Appearance.scaled(26))
    implicitHeight: root.vertical ? (hovered ? Appearance.scaled(54) : Appearance.scaled(26)) : Appearance.scaled(26)

    property bool hovered: mouseArea.containsMouse || forceHovered

    // caelestia4: this shell's Appearance names the curve `type` (with its bezierCurve), not the fork's `easing`
    Behavior on implicitWidth {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    Behavior on implicitHeight {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    Rectangle {
        anchors.fill: parent
        radius: Appearance.rounding.full
        color: root.hovered ? Appearance.colors.colPrimary : ColorUtils.transparentize(Appearance.colors.colLayer0, 0.8)

        Behavior on color {
            ColorAnimation { duration: Appearance.animation.elementMoveFast.duration }
        }
        Behavior on opacity {
            NumberAnimation { duration: Appearance.animation.elementMoveFast.duration }
        }

        MaterialSymbol {
            id: symbol
            anchors.centerIn: parent
            iconSize: Appearance.font.pixelSize.large
            color: root.hovered ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary

            Behavior on color {
                ColorAnimation { duration: Appearance.animation.elementMoveFast.duration }
            }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        onClicked: (e) => root.clicked(e)
    }
}