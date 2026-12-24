// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/LauncherButton.qml; caelestia4 changes: reads end4pc.bar, PcRippleButton, opens Caelestia's launcher drawer on this screen
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc.widgets

// caelestia4: the bar's search button (layout id "launcherButton"). In end-4 it opened the search overview; this shell's
// search key (searchToggle in KeybindBridge) opens Caelestia's launcher, so the button toggles that drawer on the bar's
// screen, the way a shortcut does (BarControl.toggleDrawer: shortcut mode, nothing over a fullscreen window).
PcRippleButton {
    id: root
    property color contentColor: Appearance.colors.colOnLayer0
    property bool contentColorOverridden: false
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    readonly property var barScreen: root.QsWindow?.window?.screen ?? null

    implicitWidth: Appearance.scaled(22)
    implicitHeight: Appearance.scaled(22)

    buttonRadius: Appearance.rounding.full
    colBackground: isMaterial ? Appearance.colors.colPrimaryContainer : "transparent"
    colBackgroundHover: isMaterial ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active
    colBackgroundToggled: "transparent"
    colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
    colRippleToggled: Appearance.colors.colSecondaryContainerActive
    toggled: BarControl.drawerOpen(root.barScreen, "launcher")

    onPressed: BarControl.toggleDrawer(root.barScreen, "launcher")

    MaterialSymbol {
        anchors.centerIn: parent
        iconSize: Appearance.scaled(18)
        text: "search"
        color: root.contentColor
    }
}
