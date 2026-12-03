pragma Singleton
import QtQuick
import Quickshell

Singleton {
    property QtObject font: QtObject {
        property QtObject family: QtObject { property string monospace: "monospace" }
        property QtObject pixelSize: QtObject { property int small: 12 }
    }
}
