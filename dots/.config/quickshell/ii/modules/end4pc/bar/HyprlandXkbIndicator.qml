// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/HyprlandXkbIndicator.qml; caelestia4 changes: Hyprland only (no Niri branch)
import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// caelestia4: the keyboard layout code (layout id "hyprlandXkbIndicator"), from this shell's HyprlandXkb, which reads it
// from Hyprland's events (no polling here). This shell runs on Hyprland only, so the fork's Niri source is gone.
Loader {
    id: root
    property color contentColor: Appearance.colors.colOnLayer0
    property bool contentColorOverridden: false
    property bool vertical: false
    property color color: Appearance.colors.colOnSurfaceVariant

    sourceComponent: Item {
        implicitWidth: root.vertical ? 0 : rowLayout.implicitWidth + Appearance.scaled(8)
        implicitHeight: root.vertical ? rowLayout.implicitHeight + Appearance.scaled(6) : 0

        RowLayout {
            id: rowLayout
            anchors.centerIn: parent
            spacing: Appearance.scaled(5)

            StyledText {
                id: layoutCodeText
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                text: HyprlandXkb.currentLayoutCode
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.contentColor
                animateChange: true
            }
        }
    }
}
