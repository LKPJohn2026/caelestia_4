pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in for services/Weather.qml: the real one asks wttr.in, and the test makes no request
Singleton {
    property var data: ({})
}
