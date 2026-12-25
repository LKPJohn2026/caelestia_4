pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in for adapters/Wallpapers.qml, which needs a compositor: a wallpaper is being looked at in the launcher
Singleton {
    property bool showPreview: false
}
