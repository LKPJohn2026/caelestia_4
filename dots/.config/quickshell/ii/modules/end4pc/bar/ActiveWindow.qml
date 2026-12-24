// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/ActiveWindow.qml; caelestia4 changes: End4PcAppearance sizes, IconPath for the fork's SystemAppearance, no debug logging
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.modules.end4pc.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

// caelestia4: the focused window's app and title (layout id "activeWindow"). On a screen that is not focused, or with
// nothing focused, it shows the biggest window of that screen's workspace, or "Desktop" / "Workspace N". The fork logged
// the app id and icon on every load; that is gone.
Item {
    id: root
    property color contentColor: Appearance.colors.colOnLayer0
    property bool contentColorOverridden: false
    property bool vertical: false
    readonly property var barScreen: root.QsWindow?.window?.screen ?? null
    readonly property var monitor: root.barScreen ? WM.monitorFor(root.barScreen) : null
    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel
    property bool focusingThisMonitor: WM.focusedMonitor?.name === monitor?.name
    property var biggestWindow: WM.biggestWindowForWorkspace(WM.activeWorkspaceForMonitor(monitor?.name ?? "")?.id ?? 1)

    property string activeAppClass: {
        if (!root.focusingThisMonitor || !root.activeWindow?.activated)
            return root.biggestWindow?.class ?? "";
        return root.activeWindow?.appId ?? root.biggestWindow?.class ?? "";
    }

    // Only the vertical layout shows the icon (in modules/end4pc/verticalBar); the horizontal one shows app and title
    property var mainAppIconSource: {
        if (!root.vertical)
            return "";
        if (!root.activeAppClass)
            return IconPath.iconPath("user-desktop", "image-missing");
        return IconPath.iconPath(AppSearch.guessIcon(root.activeAppClass), IconPath.iconPath("user-desktop", "image-missing"));
    }

    implicitWidth: vertical ? End4PcAppearance.verticalBarWidth : Math.min(colLayout.implicitWidth + Appearance.scaled(12), Appearance.scaled(280))
    implicitHeight: vertical ? iconItem.implicitHeight : End4PcAppearance.barHeight

    // Vertical
    Item {
        id: iconItem
        visible: root.vertical
        anchors.centerIn: parent
        implicitWidth: Appearance.scaled(22)
        implicitHeight: Appearance.scaled(22)

        IconImage {
            anchors.centerIn: parent
            source: root.mainAppIconSource
            implicitSize: Appearance.scaled(18)
            visible: root.mainAppIconSource !== ""
        }
    }

    // Horizontal
    ColumnLayout {
        id: colLayout
        visible: !root.vertical
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Appearance.scaled(6)
        spacing: -Appearance.scaled(4)

        StyledText {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.contentColorOverridden ? Qt.alpha(root.contentColor, 0.7) : Appearance.colors.colSubtext
            elide: Text.ElideRight
            text: root.focusingThisMonitor && root.activeWindow?.activated && root.biggestWindow
                ? (root.activeWindow?.appId ?? "")
                : (root.biggestWindow?.class ?? Translation.tr("Desktop"))
        }
        StyledText {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            font.pixelSize: Appearance.font.pixelSize.small
            color: root.contentColor
            elide: Text.ElideRight
            text: root.focusingThisMonitor && root.activeWindow?.activated && root.biggestWindow
                ? (root.activeWindow?.title ?? "")
                : (root.biggestWindow?.title ?? Translation.tr("Workspace %1").arg(WM.activeWorkspaceForMonitor(root.monitor?.name ?? "")?.id ?? 1))
        }
    }
}
