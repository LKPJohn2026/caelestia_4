pragma Singleton
import Quickshell

// What AcpClient.qml and AiChat.qml read of the shell's GlobalStates: the lock, agentStarted, whether the sidebar is open
// and whether the Assistant is detached (Ctrl+D in the field)
Singleton {
    property bool screenLocked: false
    property real hyprlockAt: 0
    property bool agentStarted: false
    property bool sidebarLeftOpen: true
    property bool assistantDetached: false
}
