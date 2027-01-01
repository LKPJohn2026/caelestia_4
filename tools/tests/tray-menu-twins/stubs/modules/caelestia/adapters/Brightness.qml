pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in for adapters/Brightness.qml, copied over the shell copy by run.sh: the real one runs ddcutil
// (which probes the machine's display buses) and asdbctl as soon as a screen appears. As end4pc-load's stand-in, one
// made-up monitor for every screen, but of the type Caelestia's bar names for its window title (Brightness.Monitor).
Singleton {
    id: root
    readonly property Monitor testMonitor: Monitor {}
    function getMonitorForScreen(screen: var): Monitor {
        return root.testMonitor;
    }

    component Monitor: QtObject {
        property real brightness: 0.5
        function setBrightness(value: real): void {
            brightness = Math.max(0, Math.min(1, value));
        }
    }
}
