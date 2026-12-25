pragma Singleton
import QtQuick
import Quickshell

Singleton {
    property bool ready: true
    property var sets: []
    function setNestedValue(key, value) {
        sets.push([key, value]);
    }
    property QtObject options: QtObject {
        property QtObject policies: QtObject {
            property int ai: 1
        }
        property QtObject ai: QtObject {
            property string systemPrompt: "SYS app={WINDOWCLASS} distro={DISTRO}"
            property string tool: "functions"
            property var extraModels: [{ "name": "Test", "endpoint": "http://127.0.0.1:" + Quickshell.env("STUB_PORT") + "/v1/chat/completions",
                "model": "test", "requires_key": false, "api_format": "openai" },
                { "name": "Gem", "endpoint": "http://127.0.0.1:" + Quickshell.env("STUB_PORT") + "/gemini",
                "model": "gem", "requires_key": false, "api_format": "gemini" },
                // For local models only: one elsewhere, and one a local server passes on
                { "name": "Online", "endpoint": "http://localhost.example:" + Quickshell.env("STUB_PORT") + "/v1/chat/completions",
                "model": "online", "requires_key": false, "api_format": "openai" },
                { "name": "Far", "endpoint": "http://127.0.0.1:" + Quickshell.env("STUB_PORT") + "/v1/chat/completions",
                "model": "far:cloud", "requires_key": false, "api_format": "openai" }]
            property int maxSteps: 3
            property int maxTurnTokens: 0
            property int commandTimeout: 3
            property int toolOutputLimit: 400
            property QtObject sandbox: QtObject {
                property bool enable: false
            }
            property QtObject context: QtObject {
                property bool desktop: true
            }
            // The agent backend's keys (services/acp/AcpClient.qml reads them; Ai.qml does not)
            property string backend: "builtin"
            property QtObject review: QtObject {
                property bool enabled: false // as shipped: no Review control
            }
            property QtObject acp: QtObject {
                property string agent: "Claude"
                property var agents: []
                property bool shellTools: true
                property int maxLineKiB: 4096
                // Phase 3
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
        property QtObject bar: QtObject {
            property bool borderless: false
        }
    }
}
