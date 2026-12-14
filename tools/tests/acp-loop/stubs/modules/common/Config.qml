pragma Singleton
import QtQuick
import Quickshell

// The options AcpClient.qml reads. The agent "Stub" is the stub agent (tools/tests/acp-stub); shell.qml changes its
// command (stubCommand) to start it with other STUB_* settings, and changes policies.ai
Singleton {
    property bool ready: true
    function stubCommand(env: string): string {
        return "/usr/bin/env " + env + " python3 -I " + Quickshell.env("STUB_AGENT");
    }
    property QtObject options: QtObject {
        property QtObject policies: QtObject {
            property int ai: 1
        }
        property QtObject ai: QtObject {
            property int toolOutputLimit: 400
            property string backend: "acp"
            property QtObject review: QtObject { property bool enabled: false }
            property QtObject acp: QtObject {
                property string agent: "Stub"
                property var agents: [{ "name": "Stub", "command": "/usr/bin/env python3 -I " + Quickshell.env("STUB_AGENT"),
                    "cwd": "", "startMode": "default", "local": false, "login": "LOGIN-TEXT", "install": "INSTALL-TEXT" },
                    { "name": "Missing", "command": "/nonexistent/agent", "cwd": "", "install": "INSTALL-TEXT" }]
                property bool shellTools: true
                property int maxLineKiB: 256
                // Phase 3 (the real ones are in Config.qml's ai.acp block)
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
            // Phase 3 (the real ones are in Config.qml's ai block)
            property QtObject handoff: QtObject {
                property bool notifications: true
                property var blockApps: ["KeePassXC", "Bitwarden", "1Password", "Proton Pass", "KDE Connect"]
                property bool crashes: false // on in Config.qml; off here, these tests run no crash watch
                property string crashScope: "shell"
                property int crashPollMin: 10
                property int maxChars: 6000
            }
            property QtObject dictation: QtObject {
                property bool enabled: false
                property string command: "voxtype"
                property int timeoutSec: 120
                property int maxChars: 4000
                property bool cancelOnClose: true
                property bool holdToTalk: false
            }
        }
    }
}
