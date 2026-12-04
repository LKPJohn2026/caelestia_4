pragma Singleton
import Quickshell

// A staged hand-off (part G) only as far as KeybindBridge.qml sees it: openRequested()
Singleton {
    signal openRequested()
}
