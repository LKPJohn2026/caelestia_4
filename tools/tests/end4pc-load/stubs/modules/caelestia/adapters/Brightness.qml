pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in for adapters/Brightness.qml, copied over the shell copy by run.sh: the real one runs ddcutil
// (which probes the machine's display buses) and asdbctl as soon as a screen appears. One made-up monitor for every
// screen; shell.qml changes its brightness to drive the dynamic island's OSD. Only what the island reads.
Singleton {
    id: root
    readonly property QtObject testMonitor: QtObject {
        property real brightness: 0.5
    }
    function getMonitorForScreen(screen: var): var {
        return root.testMonitor;
    }
}
