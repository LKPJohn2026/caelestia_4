pragma Singleton

import Quickshell
import Caelestia.Config

Singleton {
    // caelestia4: both grow with the text size (Nexus), so as much of a name fits
    readonly property real textScale: Math.max(1, GlobalConfig.appearance.font.scale)
    property int itemWidth: Math.round(103 * textScale)
    property int sidebarWidth: Math.round(230 * textScale)
}
