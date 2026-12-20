pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in for services/Hyprsunset.qml, copied over the shell copy by run.sh: the real one asks hyprctl for
// its state through a shell the moment it loads, and the test runs nothing. Only the members the dynamic island reads;
// shell.qml emits gammaChangeAttempt to drive the island's OSD.
Singleton {
    signal gammaChangeAttempt()
    property bool temperatureActive: false
    property int gamma: 100
}
