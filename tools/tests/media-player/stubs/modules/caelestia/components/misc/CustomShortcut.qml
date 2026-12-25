import QtQuick
import qs

// Instead of a GlobalShortcut, which only Hyprland can press: the same handlers, pressed by shell.qml
QtObject {
    id: shortcut

    property string name
    property string description

    signal pressed

    Component.onCompleted: Shortcuts.all[name] = shortcut
}
