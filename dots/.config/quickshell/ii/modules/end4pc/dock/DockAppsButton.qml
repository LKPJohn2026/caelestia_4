// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/dock/DockAppsButton.qml; caelestia4 changes: reads end4pc.dock
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc.widgets
import QtQuick
import QtQuick.Layouts

// caelestia4: the dock's last button (end4pc.dock.showAppsButton). Dock.qml toggles end-4's overview with it, as the
// bar's Workspaces item does on right click.
DockButton {
    id: root
    visible: Config.options.end4pc.dock.showAppsButton
    Layout.topMargin: 0
    Layout.leftMargin: 0
    innerInset: DockStyle.appsButtonInnerInset
    outerInset: DockStyle.appsButtonOuterInset

    DockTooltip {
        text: Translation.tr("Overview")
        show: root.hovered
    }

    contentItem: MaterialSymbol {
        anchors.fill: parent
        horizontalAlignment: Text.AlignHCenter
        iconSize: DockStyle.buttonBase / 2
        text: "apps"
        color: Appearance.colors.colOnLayer0
    }
}
