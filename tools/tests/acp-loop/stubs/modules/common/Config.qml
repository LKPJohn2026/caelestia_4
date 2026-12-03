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
            property QtObject acp: QtObject {
                property string agent: "Stub"
                property var agents: [{ "name": "Stub", "command": "/usr/bin/env python3 -I " + Quickshell.env("STUB_AGENT"),
                    "cwd": "", "startMode": "default", "local": false, "login": "LOGIN-TEXT", "install": "INSTALL-TEXT" },
                    { "name": "Missing", "command": "/nonexistent/agent", "cwd": "", "install": "INSTALL-TEXT" }]
                property bool shellTools: true
                property int maxLineKiB: 256
            }
        }
    }
}
