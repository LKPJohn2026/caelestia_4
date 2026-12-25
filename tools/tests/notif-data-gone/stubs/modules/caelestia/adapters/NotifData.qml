import QtQuick
import Quickshell.Services.Notifications

// Stands in for adapters/NotifData.qml with the fields the popup reads and the real lock, unlock and close (less
// Notifs.list): a closed one is destroyed once nothing holds it. The real one holds a PanelWindow (for image
// caching) and reads Hyprland, neither of which the offscreen test has
QtObject {
    id: notif

    property bool popup
    property bool closed
    property var locks: new Set()
    property date time: new Date()
    property string timeStr: "now"
    property int repeats: 1
    property string countStr
    property string whenStr: timeStr
    property var notification: null
    property string notificationId
    property string summary
    property string body
    property string appIcon
    property string appName
    property string image
    property var hints: ({})
    property real expireTimeout: 5000
    property int urgency: NotificationUrgency.Normal
    property bool resident
    property bool hasActionIcons
    property list<var> actions
    readonly property Timer timer: Timer {
        interval: 5000
    }

    function lock(item: Item): void {
        locks.add(item);
    }
    function unlock(item: Item): void {
        locks.delete(item);
        if (closed)
            close();
    }
    function close(): void {
        closed = true;
        if (locks.size === 0)
            destroy();
    }
}
