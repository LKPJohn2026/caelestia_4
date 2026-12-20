// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/DockAppButton.qml; caelestia4 changes: launches only through TaskbarApps (AppLauncher, installed desktop entry), entry found by id or StartupWMClass instead of the fuzzy heuristicLookup, DockStyle from qs.modules.end4pc.dock, icons through IconPath
import qs.services
import qs.modules.common
import qs.modules.end4pc.dock
import qs.modules.end4pc.services
import QtQuick
import QtQuick.Layouts
import Quickshell

// caelestia4: one app in the dock's open-apps row (DockActiveApps), or the separator between pinned and open apps.
// Click: focus the app's next window, or start the app when it has none. Middle click: a new instance. Right click:
// the context menu. Starting an app is only ever TaskbarApps.launch: AppLauncher with the app's installed desktop
// entry. An app with no entry (a window whose app id names none) can still be focused, and starting it does nothing;
// the fork's own run-the-entry call is not used anywhere (it ignores Terminal=true and runs inside the shell's unit).
DockButton {
    id: root
    property var appToplevel
    property var appListRoot
    property var contextMenu
    property real iconSize: DockStyle.iconSize
    property bool appIsActive: appToplevel.toplevels.find(t => (t.activated == true)) !== undefined

    readonly property bool isSeparator: appToplevel.appId === "SEPARATOR"

    magnifiable: !root.isSeparator
    // Re-read when entries load or change (they arrive after the shell starts). Only an installed entry, matched by
    // exact id or StartupWMClass (TaskbarApps.desktopEntryFor), never a fuzzy guess.
    readonly property var desktopEntry: {
        void DesktopEntries.applications.values;
        return root.isSeparator ? null : TaskbarApps.desktopEntryFor(root.appToplevel.appId);
    }
    enabled: !isSeparator
    implicitWidth: isSeparator ? 1 : naturalWidth

    Loader {
        active: isSeparator
        anchors {
            fill: parent
            topMargin: DockStyle.separatorInset
            bottomMargin: DockStyle.separatorInset
        }
        sourceComponent: DockSeparator {}
    }

    hoverOwner: appListRoot
    // The first click focuses the most recent window.
    onHoverEntered: root.cycleIndex = appToplevel.toplevels.length - 1
    windows: appToplevel.toplevels
    onClicked: {
        if (!root.focusNextWindow())
            TaskbarApps.launch(root.appToplevel.appId);
    }

    middleClickAction: () => {
        TaskbarApps.launch(root.appToplevel.appId);
    }

    altAction: () => {
        root.contextMenu?.open(root, appToplevel.appId);
    }

    DockTooltip {
        text: root.desktopEntry?.name || root.appToplevel.appId
        show: root.hovered && !root.isSeparator
        app: root.appToplevel
        contextMenu: root.contextMenu
    }

    contentItem: Loader {
        active: !isSeparator
        sourceComponent: DockAppIcon {
            anchors.centerIn: parent
            iconSource: IconPath.appIconPath(root.appToplevel.appId)
            iconSize: root.iconSize
            windowCount: root.appToplevel.toplevels.length
            active: root.appIsActive
        }
    }
}
