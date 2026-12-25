pragma Singleton
import QtQuick
import Quickshell

// The built-in assistant as AiChat.qml and AcpClient.qml reach it in acp-loop's chat run: every sendUserMessage (its
// text and reason), addMessage and taintTurn is noted, and nothing is sent anywhere
Singleton {
    id: root
    property string chatToken: "fake-builtin"
    readonly property string interfaceRole: "interface"
    property int stops: 0
    property var sent: []
    property bool refuses: false // sendUserMessage takes nothing, as while the policy forbids the model
    property var lines: []
    property var taints: []
    property bool busy: false
    property bool stoppable: busy
    property bool turnTainted: false
    property real temperature: 0.5
    property bool currentModelHasApiKey: false
    property var tokenCount: ({ "total": 0, "input": 0, "output": 0 })
    property string pendingFilePath: ""
    property string currentTool: "none"
    property var messageIDs: []
    property var messageByID: ({})
    property var modelList: []
    property var models: ({})
    property var promptFiles: []
    property var savedChats: []
    property var availableTools: []
    property var toolDescriptions: ({})
    function getModel() {
        return { "name": "Stub model" };
    }
    function sendUserMessage(text, reason) {
        if (root.refuses)
            return false;
        root.sent = root.sent.concat([{ "text": text, "reason": reason === undefined ? null : reason }]);
        return true;
    }
    function addMessage(text, role) {
        root.lines = root.lines.concat([text]);
    }
    function taintTurn(reason) {
        root.taints = root.taints.concat([reason]);
    }
    function stopTurn() {
        root.stops += 1;
    }
    function clearMessages() {}
    function attachFile(path) {
        root.pendingFilePath = path;
    }
}
