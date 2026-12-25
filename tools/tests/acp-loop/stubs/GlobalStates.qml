pragma Singleton
import Quickshell

// What AcpClient.qml reads and writes of the shell's GlobalStates: whether the screen is locked and when the shell
// last started Hyprlock (hands.qml sets both), agentStarted, and the limits a chat tells (claudeLimits)
Singleton {
    property bool screenLocked: false
    property real hyprlockAt: 0
    property bool agentStarted: false
    property var claudeLimits: null
}
