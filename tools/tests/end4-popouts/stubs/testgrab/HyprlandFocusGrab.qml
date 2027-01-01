import QtQuick

// Test-only stand-in for Quickshell's HyprlandFocusGrab, which does nothing without Hyprland (run.sh points the end-4
// side's grabs at it): tells Compositor.qml when it starts and ends
QtObject {
    id: root

    property bool active: false
    property var windows: []
    signal cleared

    property bool up: false
    function follow(now: bool): void {
        if (now === root.up)
            return;
        root.up = now;
        if (now)
            Compositor.started(root);
        else
            Compositor.ended(root);
    }
    onActiveChanged: root.follow(root.active)
    Component.onCompleted: root.follow(root.active)
    Component.onDestruction: root.follow(false)
}
