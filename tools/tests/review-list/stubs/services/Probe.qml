pragma Singleton
import Quickshell

// What the stub chat page (assistant/AiChat.qml here) does when it is made, as the real one does in its
// Component.onCompleted: start the selected agent, take a staged hand-off, take a dictated text. Counted here, so
// the test can see whether a chat page was made at all and what it spent
Singleton {
    property int chats: 0
    property int destroyed: 0
    property int agentStarts: 0
    property string handoff: ""     // a staged hand-off, until a chat page takes it
    property string transcript: ""  // a dictated text that waits, until a chat page takes it
    property bool recording: false  // a dictation in progress that a chat page owns
    property int dictationCancels: 0
    property int submits: 0         // Enter pressed in the chat input

    function takeHandoff(): string { const t = handoff; handoff = ""; return t; }
    function takeTranscript(): string { const t = transcript; transcript = ""; return t; }
}
