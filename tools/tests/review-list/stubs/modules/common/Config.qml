pragma Singleton
import QtQuick
import Quickshell

// The options SidebarLeftContent.qml, TeamController.qml and AssistantReview.qml read
Singleton {
    property QtObject options: QtObject {
        property QtObject policies: QtObject {
            property int ai: 1
            property int weeb: 0
        }
        property QtObject sidebar: QtObject {
            property QtObject translator: QtObject { property bool enable: false }
        }
        property QtObject ai: QtObject {
            property string backend: "builtin"
            property QtObject review: QtObject { property bool enabled: true }
        }
    }
}
