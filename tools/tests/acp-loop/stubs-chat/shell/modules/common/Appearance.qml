pragma Singleton
import QtQuick
import Quickshell

// What AiChat.qml reads of end-4's Appearance: two font sizes and the animations it makes
Singleton {
    id: root
    property QtObject font: QtObject {
        property QtObject family: QtObject {
            property string monospace: "monospace"
        }
        property QtObject pixelSize: QtObject {
            property int small: 12
            property int huge: 20
        }
    }
    property Component numberAnim: Component {
        NumberAnimation {
            duration: 1
        }
    }
    property Component colorAnim: Component {
        ColorAnimation {
            duration: 1
        }
    }
    property QtObject animation: QtObject {
        property QtObject elementMoveFast: QtObject {
            property Component numberAnimation: root.numberAnim
            property Component colorAnimation: root.colorAnim
        }
        property QtObject elementMove: QtObject {
            property Component numberAnimation: root.numberAnim
        }
    }
}
