pragma Singleton
import QtQuick
import Quickshell

// The options KeybindBridge.qml reads; shell.qml changes them as the user would in Nexus
Singleton {
    property bool ready: true
    property QtObject options: QtObject {
        property QtObject search: QtObject {
            property QtObject prefix: QtObject {
                property string clipboard: ";"
                property string emojis: ":"
            }
        }
        property QtObject ai: QtObject {
            property string backend: "builtin"
            property QtObject dictation: QtObject {
                property bool enabled: false
                property bool holdToTalk: false
            }
        }
    }
}
