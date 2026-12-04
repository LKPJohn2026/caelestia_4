pragma Singleton
import Quickshell

// The built-in assistant: its chat lines are kept
Singleton {
    readonly property string interfaceRole: "interface"
    property var lines: []
    function addMessage(text, role) {
        lines = lines.concat([role + ": " + text]);
    }
}
