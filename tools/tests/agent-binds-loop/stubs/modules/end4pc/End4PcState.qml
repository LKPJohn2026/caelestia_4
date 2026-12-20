pragma Singleton
import QtQuick
import Quickshell

// Which bar is up and the end-4 bar's per-screen hide, as KeybindBridge.qml reads and calls them (the switch itself is
// tools/tests/end4pc-switch and end4pc-load). The test sets barActive; each hide call is recorded
Singleton {
    property bool barActive: false
    property var calls: []
    function setFocusedBarHidden(hidden: var): void {
        calls = calls.concat([hidden]);
    }
}
