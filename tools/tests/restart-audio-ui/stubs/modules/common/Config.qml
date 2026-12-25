pragma Singleton
import QtQuick
import Quickshell

// Test-only: the two options BackgroundMute.qml reads
Singleton {
    property QtObject options: QtObject {
        property QtObject caelestia: QtObject {
            property QtObject backgroundMute: QtObject {
                property bool enable: true
                property string classes: "^steam_app_\\d+$"
            }
        }
    }
}
