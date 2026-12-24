// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/PowerButton.qml; caelestia4 changes: reads end4pc.bar, PcRippleButton, opens Caelestia's session drawer on this screen
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc.widgets

// caelestia4: the bar's power button (layout id "powerButton"). The fork toggled its own session screen
// (GlobalStates.sessionOpen); here it toggles Caelestia's session drawer on the bar's screen, the way a shortcut does
// (BarControl.toggleDrawer: shortcut mode, and nothing opens over a fullscreen window, like Shortcuts.qml).
PcRippleButton {
    id: root
    property color contentColor: Appearance.colors.colOnLayer0
    property bool contentColorOverridden: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property real buttonPadding: 5
    readonly property var barScreen: root.QsWindow?.window?.screen ?? null

    implicitWidth: isMaterial ? Appearance.scaled(32) : Appearance.scaled(22)
    implicitHeight: implicitWidth

    buttonRadius: Appearance.rounding.full
    colBackground: isMaterial ? Appearance.colors.colPrimary : "transparent"
    colBackgroundHover: isMaterial ? Appearance.colors.colPrimaryHover : Appearance.colors.colLayer1Hover
    colRipple: isMaterial ? Appearance.colors.colPrimaryActive : Appearance.colors.colLayer1Active

    onPressed: BarControl.toggleDrawer(root.barScreen, "session")

    MaterialSymbol {
        anchors.centerIn: parent
        visible: !root.isMaterial
        text: "power_settings_new"
        iconSize: Appearance.scaled(18)
        color: root.contentColor
    }

    MaterialShapeWrappedMaterialSymbol {
        anchors.centerIn: parent
        visible: root.isMaterial
        text: "power_settings_new"
        iconSize: Appearance.font.pixelSize.normal
        color: Appearance.colors.colOnPrimary
        colSymbol: Appearance.colors.colPrimary
        wrappedShape: MaterialShape.Shape.Cookie12Sided
        padding: Appearance.scaled(2)
    }
}
