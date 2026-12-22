pragma Singleton

import Quickshell

// Test-only stand-in for adapters/Screens.qml, copied over the shell copy by run.sh. The real one leaves out a screen
// with no name (a placeholder while no output is there), and the offscreen platform's one screen has no name: with
// it left out ShellState would keep no per-screen slots, and the end-4 side could not reach the test's drawers
// stand-in the way it reaches the real drawers window.
Singleton {
    readonly property list<ShellScreen> real: Quickshell.screens
    readonly property list<ShellScreen> screens: real

    function isExcluded(screen: ShellScreen): bool {
        return false;
    }
}
