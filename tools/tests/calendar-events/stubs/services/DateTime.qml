pragma Singleton
import QtQuick
import Quickshell

// A clock that stands still until shell.qml sets it: 26 April 2026, 09:00
Singleton {
    property QtObject clock: QtObject {
        property date date: new Date(2026, 3, 26, 9, 0)
    }
}
