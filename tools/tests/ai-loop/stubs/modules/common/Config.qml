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
                "model": "gem", "requires_key": false, "api_format": "gemini" }]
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
            property QtObject acp: QtObject {
                property string agent: "Claude"
                property var agents: []
                property bool shellTools: true
                property int maxLineKiB: 4096
            }
        }
        property QtObject bar: QtObject {
            property bool borderless: false
        }
    }
}
