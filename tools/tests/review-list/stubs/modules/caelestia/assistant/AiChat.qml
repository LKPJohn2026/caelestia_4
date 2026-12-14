import QtQuick
import QtQuick.Controls
import qs.services
import qs.services.team

// The chat page, reduced to what making and destroying the real AiChat.qml does to the rest of the shell (see
// services/Probe.qml here), plus a draft and a running turn to find again, and an input that behaves as the real
// one: focus given to the page goes to the input, Enter sends, and focus requests go through focusInput()
Item {
    id: root
    objectName: "stubAiChat"
    property alias draft: input.text
    property string turn: ""
    property var reasons: []
    readonly property alias inputField: input

    function focusInput() { // as AiChat.qml
        if (TeamController.page === "reviews")
            return;
        input.forceActiveFocus();
    }
    function insertDictation(text) { input.insert(input.cursorPosition, text); root.focusInput(); }
    onFocusChanged: if (focus) root.focusInput()

    TextArea {
        id: input
        objectName: "stubChatInput"
        anchors.fill: parent
        Keys.onReturnPressed: Probe.submits += 1
    }

    Component.onCompleted: {
        Probe.chats += 1;
        Probe.agentStarts += 1;
        draft += Probe.takeHandoff();
        draft += Probe.takeTranscript();
    }
    Component.onDestruction: {
        Probe.destroyed += 1;
        if (Probe.recording) Probe.dictationCancels += 1; // the real page cancels its dictation when it goes
    }
}
