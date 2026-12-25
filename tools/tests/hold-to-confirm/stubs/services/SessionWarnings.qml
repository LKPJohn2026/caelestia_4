pragma Singleton
import Quickshell

// Test-only stand-in: the real one looks for running package managers
Singleton {
    property bool packageManagerRunning: false
    property bool downloadRunning: false
    function refresh() {}
}
