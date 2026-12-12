pragma Singleton
import QtQuick
import Quickshell

Singleton {
    readonly property int value: 1
    readonly property real token: Math.random()
}
