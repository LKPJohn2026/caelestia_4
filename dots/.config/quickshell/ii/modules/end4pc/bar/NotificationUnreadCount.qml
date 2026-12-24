// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/NotificationUnreadCount.qml; caelestia4 changes: reads end4pc.bar, counts from Caelestia's notifications (End4PcNotifications), no glass
import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.modules.end4pc.services

// caelestia4: the bell with an unread dot or count, shown inside systemIcons (not a layout id of its own: presets
// cannot name it). Do not disturb and the count come from Caelestia's notification service through End4PcNotifications,
// never from end-4's own (which would start a second notification server); "unread" there is the notifications not yet
// dismissed. The fork's glass look is not ported, so the Material colours always take its plain branch.
MaterialSymbol {
    id: root
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false
    readonly property bool showUnreadCount: Config.options.end4pc.bar.indicators.notifications.showUnreadCount
    readonly property bool isDi: End4PcState.dynamicIslandEnabled && Config.options.end4pc.bar.dynamicIsland.rightWidget === "systemIcons"
    readonly property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4

    text: End4PcNotifications.silent ? "notifications_paused" : "notifications"
    iconSize: Appearance.font.pixelSize.larger
    color: root.contentColorOverridden ? root.contentColor : (root.isDi ? Appearance.colors.colOnLayer1 : (root.isMaterial ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1))

    Rectangle {
        id: notifPing
        visible: !End4PcNotifications.silent && End4PcNotifications.unread > 0
        anchors {
            right: parent.right
            top: parent.top
            rightMargin: root.showUnreadCount ? 0 : 1
            topMargin: root.showUnreadCount ? 0 : Appearance.scaled(3)
        }
        radius: Appearance.rounding.full
        color: root.isDi ? Appearance.colors.colOnLayer1 : (root.isMaterial ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer0)
        z: 1

        implicitHeight: root.showUnreadCount ? Math.max(notificationCounterText.implicitWidth, notificationCounterText.implicitHeight) : Appearance.scaled(8)
        implicitWidth: implicitHeight

        StyledText {
            id: notificationCounterText
            textFormat: Text.PlainText
            visible: root.showUnreadCount
            anchors.centerIn: parent
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: root.isDi ? Appearance.colors.colOnPrimary : (root.isMaterial ? Appearance.colors.colPrimary : Appearance.colors.colLayer0)
            text: End4PcNotifications.unread
        }
    }
}
