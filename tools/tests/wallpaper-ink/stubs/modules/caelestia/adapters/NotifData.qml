import QtQuick

// Stands in for adapters/NotifData.qml so that the adapters module loads offscreen: the real one holds a PanelWindow,
// which needs a compositor. Only what the end-4 side reads of a notification (End4PcNotifications, the island's
// DiNotifs): shell.qml makes a few of these and puts them in CA.Notifs.list to check which popup the island shows.
QtObject {
    property bool popup
    property bool popupShown
    property bool closed
    property int urgency: 1 // NotificationUrgency.Normal
    property string summary
    property string body
    property string appIcon
    property string appName
    property string timeStr: "now"
    property int repeats: 1
    property string countStr
    property string whenStr: timeStr
    property list<var> actions
    property date time: new Date()
    // the real one's expiry; long here, so it never fires during the run
    readonly property Timer timer: Timer {
        interval: 600000
    }
}
