pragma Singleton
import Quickshell

// What AcpClient.qml reads and writes of the shell's GlobalStates: whether the screen is locked (hands.qml sets it),
// and agentStarted
Singleton {
    property bool screenLocked: false
    property bool agentStarted: false
}
