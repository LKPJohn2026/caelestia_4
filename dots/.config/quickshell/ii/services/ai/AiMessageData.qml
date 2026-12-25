import QtQuick;

/**
 * Represents a message in an AI conversation. (Kind of) follows the OpenAI API message structure.
 */
QtObject {
    property string role
    property string content
    property string rawContent
    property string fileMimeType
    property string fileUri
    property string localFilePath
    property string model
    property bool thinking: true
    property bool done: false
    property var annotations: []
    property var annotationSources: []
    property list<string> searchQueries: []
    property string functionName
    property var functionCall
    property string functionResponse
    property bool functionPending: false
    property bool approvalExpired: false
    property bool visibleToUser: true
    property bool ephemeral: false // caelestia4: shown, never saved with the chat (the API key from /key get)
    property var providerSteps: [] // caelestia4: raw model steps from the Gemini Interactions API, resent unchanged
    property bool shellNote: false // caelestia4: a tool result the shell wrote itself (a refusal, "not run"), not a command's output
    // caelestia4: a user message sent with a hand-off's text in it (notification, crash-log, clipboard, selection): its
    // chat is content from outside (Turn.messageTaint)
    property string handoffTaint: ""
    // caelestia4: what links a final answer to its question (services/ai/link.js); the role cannot say it, as tool
    // output has the user role and an agent's thoughts and plans the assistant role. part: question, answer, tool,
    // thought, plan or note ("" in a chat saved before these fields). turnId: the user turn it belongs to. outcome:
    // how the reply ended: complete, partial, stopped or error ("" while it runs, and when its end was never seen).
    // revision: +1 each time the user edits the text
    property string part: ""
    property string turnId: ""
    property string outcome: ""
    property int revision: 0
    // caelestia4: every end reason the provider gave for this reply (finish_reason, finishReason, an interaction's
    // status), as the strategies read them; Link.cleanEnd judges them. Not saved: the outcome is
    property var endReasons: []
    // caelestia4: the strategy added answer text that is not blank. Reasoning shown in a think block, a tool call's
    // line and text that could not be read do not count: a reply of only those is not a complete answer. Not saved
    property bool sawAnswer: false
}
