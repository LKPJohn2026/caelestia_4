// caelestia4: one user of the sound visualiser (a ServiceRef on a CavaProvider, as the desktop, the bar and the media
// player have), which run.sh turns on and off over IPC. See run.sh
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Services

ShellRoot {
    id: root

    property bool shown: true

    CavaProvider {
        id: cava
        bars: 8
    }

    Loader {
        active: root.shown
        sourceComponent: Item {
            ServiceRef { service: cava }
        }
    }

    IpcHandler {
        target: "visualiser"

        function turnOn(): void {
            root.shown = true;
        }

        function turnOff(): void {
            root.shown = false;
            console.log("HIDDEN");
        }
    }
}
