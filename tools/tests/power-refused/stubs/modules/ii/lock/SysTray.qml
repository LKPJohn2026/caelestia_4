import QtQuick

// Stands in for the lock screen's tray (the input method's icon), whose popups need a compositor. Only what
// LockSurface.qml sets
Item {
    property bool showSeparator
    property bool showOverflowMenu
    property list<var> pinnedItems
}
