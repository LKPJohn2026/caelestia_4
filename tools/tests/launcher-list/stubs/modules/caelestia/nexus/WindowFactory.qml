pragma Singleton
import Quickshell

// Test-only stand-in for nexus/WindowFactory.qml: where Nexus would open is noted, no window is made
Singleton {
    property var calls: []
    function create() {
        calls = calls.concat(["open"]);
    }
    function openAt(route) {
        calls = calls.concat([route]);
    }
}
