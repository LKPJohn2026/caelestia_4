pragma Singleton
import QtQuick
import Quickshell

// The options services/Dictation.qml reads; shell.qml changes them as the user would in Nexus
Singleton {
    property bool ready: true
    property QtObject options: QtObject {
        property QtObject ai: QtObject {
            property QtObject dictation: QtObject {
                property bool enabled: false
                // The stub by its full path, never a name the real Voxtype could answer to
                property string command: Quickshell.env("VOXSTUB_CMD")
                property int timeoutSec: 120
                property int maxChars: 4000
                property bool cancelOnClose: true
                property bool holdToTalk: false
            }
        }
    }
}
