pragma Singleton
import Quickshell

// A staged hand-off (part G) only as far as KeybindBridge.qml sees it: openRequested() and what is staged
Singleton {
    property var staged: null
    signal openRequested()
}
