pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in for adapters/Weather.qml (no request): what DesktopClock.qml shows of it
Singleton {
    readonly property string icon: "cloud"
    readonly property string temp: "20°C"
    readonly property string description: "Cloudy"
    readonly property string city: "City"

    function reload(): void {
    }
}
