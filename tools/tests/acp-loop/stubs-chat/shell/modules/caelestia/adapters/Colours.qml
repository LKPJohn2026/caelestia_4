pragma Singleton
import QtQuick
import Quickshell

// The colours AiChat.qml reads (chat.qml compares the usage pill's and the hands chip's colour with these)
Singleton {
    property QtObject palette: QtObject {
        property color m3surfaceContainerHigh: "#2a2a2a"
        property color m3surfaceContainerHighest: "#333333"
        property color m3onSurface: "#eeeeee"
        property color m3onSurfaceVariant: "#cccccc"
        property color m3outline: "#999999"
        property color m3outlineVariant: "#777777"
        property color m3secondaryContainer: "#224466"
        property color m3onSecondaryContainer: "#ddeeff"
        property color m3tertiary: "#55aa77"
        property color m3errorContainer: "#662222"
        property color m3error: "#ff5555"
        property color m3onError: "#330000"
        property color m3onErrorContainer: "#ffdddd"
        property color m3primary: "#4466aa"
        property color m3onPrimary: "#ffffff"
        property color m3surfaceContainerLow: "#1e1e1e"
        property color m3tertiaryContainer: "#225533"
        property color m3onTertiaryContainer: "#ddffee"
        property color m3scrim: "#000000"
    }
    property QtObject tPalette: QtObject {
        property color m3surfaceContainerHigh: "#2a2a2a"
        property color m3surfaceContainerHighest: "#333333"
    }
}
