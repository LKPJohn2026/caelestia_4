pragma Singleton

import Quickshell

// Test-only stand-in for nexus/PageRegistry.qml (see the Nexus stand-in beside it): the popout wrapper asks it which
// page a detached panel opens on.
Singleton {
    function indexOf(id: string): int {
        return 0;
    }
}
