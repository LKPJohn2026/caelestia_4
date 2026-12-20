import QtQuick

// Stands in for adapters/NotifData.qml so that the adapters module loads offscreen: the real one holds a PanelWindow,
// which needs a compositor. End4PcNotifications only reads Notifs' lists, which stay empty here
QtObject {}
