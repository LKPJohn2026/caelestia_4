pragma Singleton
import Quickshell

// Test-only stand-in for services/HyprlandData.qml: the open windows, set by shell.qml
Singleton {
    property var windowList: []
}
