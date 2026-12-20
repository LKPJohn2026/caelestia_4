// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/dock/DockActiveApps.qml; caelestia4 changes: reads end4pc.dock, plain loop over the app list
pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.end4pc.services
import qs.modules.end4pc.widgets
import QtQuick
import QtQuick.Layouts

// caelestia4: the dock's second part: the media card (end4pc.dock.showMedia) and one button per app that has a window
// open but is not pinned. The apps come from TaskbarApps (pins first, then open windows).
Item {
    id: root

    property bool requestDockShow: false
    property var contextMenu: null
    // Owner of the shared hover state; the preview popup lives in DragApps.
    property var appListRoot: null
    property alias media: dockMedia
    // A plain loop: TaskbarApps.apps is a list<var> property (a Qt sequence), so no JS array methods on it
    readonly property var activeUnpinned: {
        const apps = TaskbarApps.apps;
        const out = [];
        for (let i = 0; i < apps.length; i++) {
            const a = apps[i];
            if (!a.pinned && a.appId !== "SEPARATOR" && a.toplevels.length > 0)
                out.push(a);
        }
        return out;
    }
    readonly property bool hasActive: activeUnpinned.length > 0 || dockMedia.visible

    Layout.fillHeight: !DockStyle.vertical
    Layout.fillWidth: DockStyle.vertical
    implicitWidth: DockStyle.vertical ? parent.width : activeRow.implicitWidth
    implicitHeight: DockStyle.vertical ? activeRow.implicitHeight : parent.height

    Behavior on implicitWidth {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    Behavior on implicitHeight {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    GridLayout {
        id: activeRow
        anchors.fill: parent
        columns: DockStyle.vertical ? 1 : -1
        rowSpacing: DockStyle.activeSpacing + DockStyle.iconSpacing
        columnSpacing: DockStyle.activeSpacing + DockStyle.iconSpacing

        DockMedia {
            id: dockMedia
            visible: Config.options.end4pc.dock.showMedia && dockMedia.hasTrack
            Layout.fillHeight: !DockStyle.vertical
            Layout.fillWidth: DockStyle.vertical
            Layout.topMargin: DockStyle.mTop(DockStyle.mediaInnerMargin, DockStyle.mediaOuterMargin)
            Layout.bottomMargin: DockStyle.mBottom(DockStyle.mediaInnerMargin, DockStyle.mediaOuterMargin)
            Layout.leftMargin: DockStyle.mLeft(DockStyle.mediaInnerMargin, DockStyle.mediaOuterMargin)
            Layout.rightMargin: DockStyle.mRight(DockStyle.mediaInnerMargin, DockStyle.mediaOuterMargin)
            buttonPadding: DockStyle.padding
        }

        Repeater {
            model: root.activeUnpinned
            delegate: DockAppButton {
                required property var modelData
                appToplevel: modelData
                Layout.topMargin: DockStyle.mTop(DockStyle.pinnedInnerMargin, 0)
                Layout.bottomMargin: DockStyle.mBottom(DockStyle.pinnedInnerMargin, 0)
                Layout.leftMargin: DockStyle.mLeft(DockStyle.pinnedInnerMargin, 0)
                Layout.rightMargin: DockStyle.mRight(DockStyle.pinnedInnerMargin, 0)
                appListRoot: root.appListRoot ?? appListBridge
                contextMenu: root.contextMenu
                innerInset: DockStyle.iconInset
                outerInset: DockStyle.iconInset
            }
        }
    }

    // Stands in for DragApps' hover state when the dock has no pinned row to own it
    QtObject {
        id: appListBridge
        property Item lastHoveredButton: null
        property bool buttonHovered: false
    }
}
