pragma Singleton
import Quickshell

// The agent client (part F) as the binds call it: each call is logged, no agent runs. handOffToTerminal() answers
// `handoffAnswer` (false: a refusal, whose line is in the chat)
Singleton {
    readonly property string interfaceRole: "interface"
    property bool handoffAnswer: true
    property var calls: []
    property var lines: []
    function handOffToTerminal() {
        calls = calls.concat(["handOffToTerminal"]);
        return handoffAnswer;
    }
    function panic(runScript) {
        calls = calls.concat(["panic(" + runScript + ")"]);
        return true;
    }
    function addMessage(text, role) {
        lines = lines.concat([role + ": " + text]);
    }
}
