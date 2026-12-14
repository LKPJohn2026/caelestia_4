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
    // caelestia4: a user message sent with a hand-off's text in it (notification, crash-log, clipboard): its chat is
    // content from outside (Turn.messageTaint)
    property string handoffTaint: ""
}
