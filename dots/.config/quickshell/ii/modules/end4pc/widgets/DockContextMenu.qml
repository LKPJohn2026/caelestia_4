// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/DockContextMenu.qml; caelestia4 changes: launches and actions only through TaskbarApps (AppLauncher, installed desktop entry), no fuzzy entry lookup, pins through DockPins (kept per preset), reads end4pc.bar and End4PcAppearance, PcRippleButton, plain-text labels, the bar's app list uses it too (told its edge and the bar's window), one row for a new window
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.dock
import qs.modules.end4pc.services

// caelestia4: the dock's right-click menu for one app: the desktop entry's actions, a new instance, move its windows
// to a workspace, pin or unpin, close its windows. The bar's app list (bar/DocktoPanel.qml) opens the same menu.
// - Every start goes through TaskbarApps (AppLauncher with the installed desktop entry, uwsm-app); the fork ran the
//   entry's and its actions' own run call, which ignores Terminal=true and lives in the shell's unit. The entry is
//   matched by exact id or StartupWMClass (TaskbarApps.desktopEntryFor), never by a fuzzy name guess: an app with
//   no installed entry offers no actions and no new instance (critique D1).
// - Pin and unpin go through DockPins (qs.modules.end4pc.widgets): shown at once, and kept for the preset in use
//   (preset-import --set-pins; a toast says when it can only change for now). An app with no installed entry cannot
//   be pinned (its pin would be hidden); the item says so instead.
// - Labels (entry and action names) are outside data, drawn as plain text.
// - One row for a new window. "Open new instance" is left out for an app that has an action of its own for it: one
//   with the id "new-window" (as Firefox and the Chromium family name it; GNOME Shell's app menu leaves its own row
//   out by the same id), or one that runs the very command of the app itself under any name (Alacritty's "New
//   Terminal", Thunar's "Home"): that row already starts what this one would. Other actions keep both rows.
Item {
    id: root

    // Screen the dock lives on, used to pick the workspace group to offer.
    property var screen

    // The screen edge the icons are on; the menu opens away from it. The dock's own unless told: a bar can be at the
    // top too
    property string edge: DockStyle.position
    readonly property bool upright: root.edge === "left" || root.edge === "right"
    // The window of the icons, when a press on another of them has to reach it while the menu is open (the bar: see
    // the grab). Null: the grab is for the menu alone, as on the dock
    property var iconsWindow: null

    property string appId: ""
    property alias isOpen: menuLoader.active
    // Button geometry in dock-window coordinates, captured on open. Anchoring to
    // the button item itself would close the menu whenever the dock rebuilds its
    // app list (any window opening/closing destroys the unpinned buttons).
    property rect anchorRect

    // Looked up live so the menu follows windows opening/closing while open.
    // appId is the name of a pin or a TaskbarApps key; keyOf takes both.
    readonly property var appToplevel: {
        if (root.appId === "")
            return null;
        const key = TaskbarApps.keyOf(root.appId);
        return TaskbarApps.apps.find(a => a.appId === key) ?? null;
    }
    readonly property var toplevels: appToplevel?.toplevels ?? []
    readonly property bool hasWindows: toplevels.length > 0

    // Only while the menu is open (appId is cleared on close), and re-read when entries change
    readonly property var desktopEntry: {
        void DesktopEntries.applications.values;
        return root.appId !== "" ? TaskbarApps.desktopEntryFor(root.appId) : null;
    }
    readonly property bool hasDesktopActions: (desktopEntry?.actions.length ?? 0) > 0
    readonly property bool hasOwnNewWindow: {
        const actions = root.desktopEntry?.actions ?? [];
        const own = root.desktopEntry?.command ?? [];
        for (let i = 0; i < actions.length; i++) {
            if (actions[i].id === "new-window" || root.sameCommand(actions[i].command, own))
                return true;
        }
        return false;
    }
    // Two parsed commands (Qt sequences: plain loops), word for word. An empty one is the same as nothing
    function sameCommand(a, b) {
        const n = a?.length ?? 0;
        if (n === 0 || n !== (b?.length ?? 0))
            return false;
        for (let i = 0; i < n; i++) {
            if (a[i] !== b[i])
                return false;
        }
        return true;
    }

    function open(button, appId) {
        // The menu relies on HyprlandFocusGrab to close and on Hyprland window
        // addresses to move windows; elsewhere keep right-click as toggle pin.
        if (WM.compositor !== "hyprland") {
            DockPins.togglePin(appId);
            return;
        }
        menuLoader.active = false;
        const topLeft = root.QsWindow.mapFromItem(button, 0, 0);
        root.anchorRect = Qt.rect(topLeft.x, topLeft.y, button.width, button.height);
        root.appId = appId;
        menuLoader.active = true;
    }

    function close() {
        menuLoader.active = false;
        // Drop the live lookups so closed menus don't track TaskbarApps (desktopEntry follows appId).
        root.appId = "";
    }

    function moveToWorkspace(ws) {
        for (const toplevel of root.toplevels) {
            const address = toplevel.HyprlandToplevel?.address;
            if (address)
                WM.moveWindowToWorkspace(`0x${address}`, ws);
        }
    }

    Loader {
        id: menuLoader
        active: false
        sourceComponent: PopupWindow {
            id: contextPopup
            visible: true

            // Open away from the screen edge the dock is attached to.
            readonly property int side: root.edge === "left" ? Edges.Right
                : root.edge === "right" ? Edges.Left
                : root.edge === "top" ? Edges.Bottom
                : Edges.Top

            readonly property int workspacesShown: Math.max(1, Config.options.end4pc.bar.workspaces.shown)
            readonly property int workspaceGroup: {
                const activeId = WM.activeWorkspaceForMonitor(root.screen?.name)?.id ?? 1;
                return Math.floor((Math.max(activeId, 1) - 1) / workspacesShown);
            }

            anchor {
                window: root.QsWindow.window
                rect: root.anchorRect
                gravity: contextPopup.side
                edges: contextPopup.side
                adjustment: root.upright ? PopupAdjustment.SlideY : PopupAdjustment.SlideX
            }

            // With iconsWindow in it, a press on that window goes to the item there and does not end the grab: whoever
            // set it closes the menu on such a press (DocktoPanel.barPressed). Hyprland gives a press outside a grab to
            // the grab's own window and only then ends it, so without this the pressed button would never hear of it
            HyprlandFocusGrab {
                active: true
                windows: root.iconsWindow ? [contextPopup, root.iconsWindow] : [contextPopup]
                onCleared: root.close()
            }

            color: "transparent"
            // Clicks on the transparent shadow margin should count as outside.
            mask: Region {
                item: menuInputArea
            }
            implicitWidth: menuBackground.implicitWidth + Appearance.sizes.elevationMargin * 2
            implicitHeight: menuBackground.implicitHeight + Appearance.sizes.elevationMargin * 2

            Item {
                id: menuInputArea
                anchors.fill: menuBackground
            }

            StyledRectangularShadow {
                target: menuBackground
            }

            Rectangle {
                id: menuBackground
                WindowGlass {
                    anchors.fill: parent
                    glassEnabled: (parent?.color.a ?? 0) > 0
                    cardRadius: parent?.radius ?? 0
                    tint: parent?.color ?? 'transparent'
                }
                property real padding: 4

                anchors.centerIn: parent
                color: End4PcAppearance.uiBackground === "oled" ? "#000000" : Appearance.m3colors.m3surfaceContainer
                radius: Appearance.rounding.normal
                implicitWidth: menuColumn.implicitWidth + padding * 2
                implicitHeight: menuColumn.implicitHeight + padding * 2
                focus: true
                Keys.onEscapePressed: root.close()

                opacity: 0
                transform: Scale {
                    id: menuScale
                    origin.x: contextPopup.side === Edges.Right ? 0 : contextPopup.side === Edges.Left ? menuBackground.width : menuBackground.width / 2
                    origin.y: contextPopup.side === Edges.Top ? menuBackground.height : contextPopup.side === Edges.Bottom ? 0 : menuBackground.height / 2
                    xScale: root.upright ? 0.01 : 0.8
                    yScale: root.upright ? 0.8 : 0.01
                }

                Component.onCompleted: openAnim.start()

                ParallelAnimation {
                    id: openAnim
                    NumberAnimation {
                        target: menuScale
                        property: root.upright ? "xScale" : "yScale"
                        to: 1
                        duration: 500
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
                    }
                    NumberAnimation {
                        target: menuScale
                        property: root.upright ? "yScale" : "xScale"
                        to: 1
                        duration: Appearance.animationCurves.expressiveDefaultSpatialDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                    NumberAnimation {
                        target: menuBackground
                        property: "opacity"
                        to: 1
                        duration: Appearance.animationCurves.expressiveEffectsDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                    }
                }

                ColumnLayout {
                    id: menuColumn
                    anchors {
                        fill: parent
                        margins: parent.padding
                    }
                    spacing: 0

                    // Desktop entry actions
                    Repeater {
                        model: root.desktopEntry?.actions ?? []
                        delegate: ContextMenuItem {
                            required property var modelData
                            iconSource: modelData.icon ? IconPath.iconPath(modelData.icon, true) : ""
                            iconName: "chevron_right"
                            label: modelData.name
                            onClicked: {
                                TaskbarApps.launchAction(root.appId, modelData);
                                root.close();
                            }
                        }
                    }

                    ContextMenuSeparator {
                        visible: root.hasDesktopActions && !root.hasOwnNewWindow
                    }

                    ContextMenuItem {
                        visible: !root.hasOwnNewWindow
                        iconName: "open_in_new"
                        label: Translation.tr("Open new instance")
                        enabled: root.desktopEntry !== null
                        onClicked: {
                            TaskbarApps.launch(root.appId);
                            root.close();
                        }
                    }

                    ContextMenuSeparator {}

                    ContextMenuItem {
                        visible: root.hasWindows
                        iconName: "move_item"
                        label: Translation.tr("Move to workspace")
                        enabled: false
                        pointingHandCursor: false
                    }

                    RowLayout {
                        visible: root.hasWindows
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        Layout.bottomMargin: 4
                        spacing: 2

                        Repeater {
                            model: contextPopup.workspacesShown
                            delegate: PcRippleButton {
                                id: wsButton
                                required property int index
                                readonly property int workspaceId: contextPopup.workspaceGroup * contextPopup.workspacesShown + index + 1
                                implicitWidth: Appearance.scaled(28)
                                implicitHeight: Appearance.scaled(28)
                                buttonRadius: Appearance.rounding.small
                                contentItem: StyledText {
                                    anchors.centerIn: parent
                                    text: String(wsButton.workspaceId)
                                    textFormat: Text.PlainText
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    horizontalAlignment: Text.AlignHCenter
                                    color: Appearance.m3colors.m3onSurface
                                }
                                onClicked: {
                                    root.moveToWorkspace(wsButton.workspaceId);
                                    root.close();
                                }
                            }
                        }
                    }

                    ContextMenuItem {
                        readonly property bool pinned: DockPins.isPinned(root.appId)
                        // Unpinning always works; pinning needs an installed entry (DockPins.canPin)
                        readonly property bool pinnable: pinned || DockPins.canPin(root.appId)
                        iconName: pinned ? "keep_off" : "keep"
                        label: pinned ? Translation.tr("Unpin")
                            : pinnable ? Translation.tr("Pin to dock") : Translation.tr("Can't pin: no installed app entry")
                        enabled: root.appId !== "" && pinnable
                        pointingHandCursor: enabled
                        onClicked: {
                            DockPins.togglePin(root.appId);
                            root.close();
                        }
                    }

                    ContextMenuSeparator {
                        visible: root.hasWindows
                    }

                    ContextMenuItem {
                        visible: root.hasWindows
                        iconName: "close"
                        label: root.toplevels.length > 1
                            ? Translation.tr("Close all windows") : Translation.tr("Close window")
                        onClicked: {
                            for (const toplevel of root.toplevels) {
                                toplevel.close();
                            }
                            root.close();
                        }
                    }
                }
            }
        }
    }

    component ContextMenuItem: PcRippleButton {
        id: menuItemRoot
        property string iconName
        // Themed icon; falls back to iconName (a Material Symbol) when empty.
        property string iconSource
        property string label
        readonly property color contentColor: enabled ? Appearance.m3colors.m3onSurface : Appearance.m3colors.m3outline
        Layout.fillWidth: true
        implicitHeight: Appearance.scaled(36)
        implicitWidth: Math.max(itemRow.implicitWidth + itemRow.anchors.leftMargin + itemRow.anchors.rightMargin, Appearance.scaled(180))
        buttonRadius: Appearance.rounding.small

        contentItem: RowLayout {
            id: itemRow
            anchors {
                fill: parent
                leftMargin: 10
                rightMargin: 14
            }
            spacing: 8

            IconImage {
                visible: menuItemRoot.iconSource !== ""
                source: menuItemRoot.iconSource
                implicitSize: Appearance.font.pixelSize.normal
                Layout.alignment: Qt.AlignVCenter
            }

            MaterialSymbol {
                text: menuItemRoot.iconName
                iconSize: Appearance.font.pixelSize.normal
                color: menuItemRoot.contentColor
                visible: menuItemRoot.iconSource === "" && menuItemRoot.iconName !== ""
                Layout.alignment: Qt.AlignVCenter
            }

            StyledText {
                Layout.fillWidth: true
                text: menuItemRoot.label
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignLeft
                font.pixelSize: Appearance.font.pixelSize.small
                color: menuItemRoot.contentColor
                elide: Text.ElideRight
            }
        }
    }

    component ContextMenuSeparator: Item {
        Layout.fillWidth: true
        implicitHeight: 9

        Rectangle {
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 10
                rightMargin: 10
            }
            implicitHeight: 1
            color: ColorUtils.transparentize(Appearance.m3colors.m3outline, 0.7)
        }
    }
}
