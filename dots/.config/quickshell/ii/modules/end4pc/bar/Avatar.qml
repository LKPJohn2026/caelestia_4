// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Avatar.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import QtQuick
import Quickshell

// caelestia4: the user's avatar (layout id "avatar"); a click opens the profile card with the avatar picker
// (AvatarPopup). The picture is the owner's profile (Config.options.profile / ~/.face), never a preset value.
Item {
    id: root
    property bool vertical: false
    readonly property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4

    implicitWidth: vertical ? End4PcAppearance.verticalBarWidth : avatar.width + (root.isMaterial ? 0 : Appearance.scaled(8))
    implicitHeight: vertical ? avatar.height + Appearance.scaled(8) : End4PcAppearance.barHeight

    UserAvatar {
        id: avatar
        anchors.centerIn: parent
        width: root.isMaterial ? Appearance.scaled(32) : Appearance.scaled(24)
        height: root.isMaterial ? Appearance.scaled(32) : Appearance.scaled(24)
        iconSize: Appearance.font.pixelSize.larger
        scale: clickArea.pressed ? 0.92 : (clickArea.containsMouse ? 1.1 : 1)

        Behavior on scale {
            NumberAnimation {
                duration: 220
                easing.type: Easing.OutBack
                easing.overshoot: 2
            }
        }
    }

    MouseArea {
        id: clickArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (popup.active && popup.item)
                popup.item.close();
            else
                popup.active = true;
        }
    }

    // Made on the first click and destroyed when it closes: nothing of the card lives while it is shut
    Loader {
        id: popup
        active: false
        sourceComponent: AvatarPopup {
            anchor {
                window: root.QsWindow?.window ?? null
                item: root
                gravity: Config.options.end4pc.bar.vertical
                    ? (Config.options.end4pc.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.end4pc.bar.bottom ? Edges.Top : Edges.Bottom)
                edges: Config.options.end4pc.bar.vertical
                    ? (Config.options.end4pc.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.end4pc.bar.bottom ? Edges.Top : Edges.Bottom)
            }
            onPopupClosed: popup.active = false
        }
    }
}
