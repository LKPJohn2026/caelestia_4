import QtQuick
import Quickshell
import Quickshell.Hyprland

// Test-only stand-in for windowinfo/WindowInfo.qml, copied over the shell copy by run.sh (see the Nexus stand-in): the
// popout wrapper names it for its detached window-info panel. Only the members bar/popouts/Wrapper.qml sets.
Item {
    required property ShellScreen screen
    required property HyprlandToplevel client

    implicitWidth: 500
    implicitHeight: 300
}
