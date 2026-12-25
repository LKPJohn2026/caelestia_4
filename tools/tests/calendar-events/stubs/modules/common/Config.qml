pragma Singleton
import QtQuick
import Quickshell

// The options services/CalendarEvents.qml reads; shell.qml changes them as the user would in Nexus
Singleton {
    property bool ready: true
    property QtObject options: QtObject {
        property QtObject calendar: QtObject {
            property string holidays: "auto"
            property int remindMinutes: Number(Quickshell.env("CE_MINUTES") || 10)
        }
    }
}
