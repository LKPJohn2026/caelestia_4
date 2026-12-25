pragma Singleton
import QtQuick
import Quickshell

// The options SelectionAsk.qml and AssistantHandoff.qml read; shell.qml changes them as the user would in Nexus
Singleton {
    property bool ready: true
    property QtObject options: QtObject {
        property QtObject policies: QtObject {
            property int ai: 1
        }
        property QtObject ai: QtObject {
            property QtObject acp: QtObject {
                property int maxLineKiB: 4096
            }
            property QtObject handoff: QtObject {
                property bool selection: true
                property var blockApps: ["KeePassXC", "Bitwarden", "1Password", "Proton Pass", "KDE Connect"]
                property int maxChars: 6000
            }
        }
    }
}
