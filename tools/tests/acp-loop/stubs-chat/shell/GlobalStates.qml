pragma Singleton
import Quickshell

// What AcpClient.qml and AiChat.qml read of the shell's GlobalStates: the lock, agentStarted, and whether the sidebar is open
Singleton {
    property bool screenLocked: false
    property real hyprlockAt: 0
    property bool agentStarted: false
    property bool sidebarLeftOpen: true
}
