pragma Singleton
import QtQuick
import Quickshell

// Stands in for services/CrashWatch.qml (part J): owns(id) is true for the ids in `own` (its live crash
// notifications). log.asked notes every id it was asked about (a plain array, pushed to without a change signal, so
// the bindings that call this don't depend on it), so the test sees it is only asked about caelestia4's
Singleton {
    property var own: []
    readonly property var log: ({ "asked": [] })
    function owns(id) {
        log.asked.push(String(id));
        return own.indexOf(String(id)) >= 0;
    }
}
