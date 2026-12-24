import QtQuick
import Quickshell
import qs.modules.common
import Caelestia.Config // caelestia4: after end-4's, so Config is Caelestia's
import qs.modules.caelestia.overlay

StyledOverlayWidget {
    id: root
    title: "MangoHud FPS"
    minimumWidth: Math.round(275 * Math.max(1, Config.appearance.font.scale)) // caelestia4: with the text size set in Nexus
    minimumHeight: Math.round(100 * Math.max(1, Config.appearance.font.scale))
    contentItem: FpsLimiterContent {
        radius: root.contentRadius
    }
}
