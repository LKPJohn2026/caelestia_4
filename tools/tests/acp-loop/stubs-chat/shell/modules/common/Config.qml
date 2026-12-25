pragma Singleton
import QtQuick
import Quickshell

// The options AcpClient.qml, Dictation.qml and AiChat.qml read in acp-loop's chat run (chat.qml changes them as the
// user would in Nexus). The agent "Stub" is the stub agent; dictation's command is the stub voxtype by its full path
Singleton {
    property bool ready: true
    property QtObject options: QtObject {
        property QtObject policies: QtObject {
            property int ai: 1
        }
        property QtObject language: QtObject {
            property QtObject translator: QtObject {
                property string targetLanguage: "auto"
            }
        }
        property QtObject interactions: QtObject {
            property QtObject scrolling: QtObject {
                property real touchpadScrollFactor: 1
                property real mouseScrollFactor: 1
            }
        }
        property QtObject ai: QtObject {
            property QtObject review: QtObject { property bool enabled: false }
            property int toolOutputLimit: 400
            property string backend: "acp"
            property QtObject acp: QtObject {
                property string agent: "Stub"
                property var agents: [{ "name": "Stub", "command": "/usr/bin/env python3 -I " + Quickshell.env("STUB_AGENT"),
                    "cwd": "", "startMode": "default", "local": false }]
                property bool shellTools: true
                property int maxLineKiB: 256
                property bool computerUse: false
                property var handsServers: []
                property bool panicStopsYdotool: true
                property bool barIndicator: true
                property bool terminalHandoff: true
                property QtObject usage: QtObject {
                    property bool showLimits: true
                    property bool showCost: true
                }
            }
            property QtObject handoff: QtObject {
                property int maxChars: 6000
            }
            property QtObject dictation: QtObject {
                property bool enabled: false
                property string command: Quickshell.env("VOXSTUB_CMD")
                property int timeoutSec: 120
                property int maxChars: 4000
                property bool cancelOnClose: true
                property bool holdToTalk: false
            }
        }
    }
}
