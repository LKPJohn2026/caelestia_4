// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Bar.qml (its window's input); caelestia4 changes: new helper: notes a press anywhere on the bar, for Caelestia's popouts, the tray's menus and the app list's menu, and holds the focus grab and Escape of those menus
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.modules.end4pc

// caelestia4: put once in each end-4 bar window, over everything in it. That window is part of the drawers' focus grab,
// so that a click on one of its buttons reaches the button; the other side of that is that such a click never counts as
// "outside" there, and the Wi-Fi password step of Caelestia's popout stayed up for good. It is part of the grab of the
// bar's own menus too, for the same reason (below).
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
            root.held = press.active && root.openItem !== null;
            if (press.active)
                PopoutControl.pressed(root.screen, root.QsWindow.window, press.point.scenePosition);
        }
    }

    // ---- the focus grab of what the tray or the app list has open on this bar (PopoutControl.openTray). A press
    // outside its windows closes that. The bar's window is one of them: Hyprland gives a press outside a grab to the
    // grab's own window and only then ends the grab, so a pressed button of the bar would never hear of it.
    // The press closes what is open, but the grab stays until the button is let go. Were it to end with the press,
    // Hyprland would take the keyboard from the bar's window, and Qt drops a press in a window that loses it: a tray
    // icon under it would never get its click
    readonly property var win: root.QsWindow?.window ?? null
    readonly property Item openItem: root.win && PopoutControl.openTray?.QsWindow?.window === root.win ? PopoutControl.openTray : null
    property bool held: false
    readonly property bool grabbing: root.openItem !== null || root.held
    onGrabbingChanged: {
        if (root.grabbing)
            End4PcState.grabWindow = root.win;
        else if (End4PcState.grabWindow === root.win)
            End4PcState.grabWindow = null;
    }
    HyprlandFocusGrab {
        active: root.grabbing
        windows: [root.win].concat(root.openItem?.menuWindows ?? [])
        onCleared: root.openItem?.closeOpen()
    }

    // Escape closes it as well. Which of the grab's windows has the keyboard is the compositor's choice, and a tray icon's
    // menu and the overflow popup have no handler of their own, so the key counts in every window of the shell
    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        enabled: root.openItem !== null
        onActivated: root.openItem?.closeOpen()
    }
}
