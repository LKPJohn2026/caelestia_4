pragma Singleton
import QtQuick
import Quickshell

// The options services/CrashWatch.qml reads; shell.qml changes them as the user would in Nexus
Singleton {
    property bool ready: true
    property QtObject options: QtObject {
        property QtObject policies: QtObject {
            property int ai: 1
        }
        property QtObject ai: QtObject {
            property QtObject handoff: QtObject {
                property bool crashes: false
                property string crashScope: "shell"
                property int crashPollMin: 10
                property int maxChars: 6000
            }
        }
    }
}
