// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Bar.qml (its window's input); caelestia4 changes: new helper: notes a press anywhere on the bar, for Caelestia's popouts, the tray's menus and the app list's menu
import QtQuick
import Quickshell

// caelestia4: put once in each end-4 bar window, over everything in it. That window is part of the drawers' focus grab,
// so that a click on one of its buttons reaches the button; the other side of that is that such a click never counts as
// "outside" there, and the Wi-Fi password step of Caelestia's popout stayed up for good. It is part of the tray's own
// grab too, and of the app list's menu's, for the same reason (SysTray.qml, DocktoPanel.qml).
// It only watches: an item that accepts no button and no hover, with a PointHandler, which never takes a press from the
// button under it (tools/tests/end4-popouts presses real ones). On top and not under the buttons: a press that a button
// has taken goes no further down, and a handler there never heard of it
Item {
    id: root

    required property var screen

    anchors.fill: parent
    z: 1000

    PointHandler {
        id: press

        acceptedButtons: Qt.AllButtons
        onActiveChanged: {
            if (press.active)
                PopoutControl.pressed(root.screen, root.QsWindow.window, press.point.scenePosition);
        }
    }
}
