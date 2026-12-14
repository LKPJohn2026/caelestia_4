pragma Singleton
import QtQuick
import Quickshell

Singleton {
    property QtObject palette: QtObject {
        property color m3surfaceContainerHighest: "#333333"
        property color m3onSurface: "#eeeeee"
        property color m3onSurfaceVariant: "#cccccc"
        property color m3outline: "#999999"
        property color m3error: "#ff5555"
    }
    property QtObject tPalette: QtObject {
        property color m3surfaceContainer: "#222222"
        property color m3surfaceContainerHigh: "#2a2a2a"
    }
}
