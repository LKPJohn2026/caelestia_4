pragma Singleton
import Quickshell

// What KeybindBridge.qml reads and writes of the shell's GlobalStates
Singleton {
    property bool assistantDetached: false
    property bool sidebarLeftOpen: false
    property bool superReleaseMightTrigger: true
}
