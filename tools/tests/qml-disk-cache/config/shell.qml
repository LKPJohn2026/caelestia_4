//@ pragma DiskCache
// caelestia4: tools/tests/qml-disk-cache: a small config for the QML disk cache (run.sh copies it and may drop the
// pragma above for its control run). Imports a module (qs.lib, with a singleton and a JS library) and a directory
// (widgets), and logs what each part gives, so run.sh can see an edit and check one singleton instance.
import "widgets"
import QtQuick
import Quickshell
import qs.lib

ShellRoot {
    Widget { id: widget }

    Component.onCompleted: {
        console.log(`DC VALUE ${Store.value}`);
        console.log(`DC SAME ${Store.token === widget.token}`);
        console.log(`DC SUM ${widget.sum}`);
        console.log(`DC ASSET ${Qt.resolvedUrl("assets/note.txt")}`);
        console.log(`DC SELF ${Qt.resolvedUrl("shell.qml")}`);
    }

    // Qt.quit() is only connected once the config has loaded, so not from onCompleted
    Timer {
        running: Quickshell.env("DC_QUIT") === "1"
        interval: 50
        onTriggered: Qt.quit()
    }
}
