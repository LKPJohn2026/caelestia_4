import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.modules.caelestia.components
import qs.services as E4S // caelestia4: RedrawWatch

// qmllint disable uncreatable-type
PanelWindow {
    // qmllint enable uncreatable-type
    id: styledWindow

    required property string name

    // caelestia4: the screen's name for the per-screen config, kept while Qt has the window on its nameless placeholder
    // screen (the output went; see ScreenName). Popups of this window use it too.
    readonly property string configScreen: configScreenName.name
    readonly property ScreenName configScreenName: ScreenName {
        window: styledWindow
    }

    WlrLayershell.namespace: `caelestia-${name}`
    color: "transparent"

    contentItem.Config.screen: configScreen
    contentItem.Tokens.screen: configScreen

    // caelestia4: this window's frames, for the warning about a window that keeps redrawing while idle (RedrawWatch)
    // (PanelWindow has no _backingWindow: the QQuickWindow is its content item's attached Window.window)
    readonly property string redrawName: `${name} (screen ${Quickshell.screens.indexOf(screen) + 1})`

    Connections {
        target: styledWindow.contentItem.Window.window

        function onAfterAnimating(): void {
            E4S.RedrawWatch.frame(styledWindow.redrawName);
        }
    }
}
