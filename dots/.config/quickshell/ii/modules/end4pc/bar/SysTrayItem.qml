// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/SysTrayItem.qml; caelestia4 changes: reads end4pc.bar for the menu and tooltip side, no style editor, says when it activated, no tooltip while a menu of its tray is open
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import Qt5Compat.GraphicalEffects
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

// caelestia4: one tray icon of the end-4 bar, in the bar or in the overflow popup. Its one menu (SysTrayMenu) opens on
// the side away from the bar's edge, by a right click, and the same click closes it again. A left click activates the item
// (opens the app's window), as in the fork and on Caelestia's own bar (the owner's choice, 2027-01-01). An item with no
// menu is activated by both buttons, one that is only a menu opens it by both. The icon tint is the owner's
// tray.monochromeIcons.
MouseArea {
    id: root
    required property SystemTrayItem item
    property bool targetMenuOpen: false
    readonly property var barConfig: Config.options.end4pc.bar
    readonly property bool menuShown: menu.active
    // A menu of this tray is open, this icon's or another's: no tooltip, which would be drawn over it
    property bool quiet: false

    signal menuOpened(qsWindow: var)
    signal menuClosed(qsWindow: var)
    signal activated()

    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    implicitWidth: Appearance.scaled(20)
    implicitHeight: Appearance.scaled(20)
    onClicked: (event) => {
        const wantsMenu = item.hasMenu && (event.button === Qt.RightButton || item.onlyMenu);
        const wasShown = root.menuShown;
        if (wasShown) menu.item.close();
        if (!wantsMenu) {
            item.activate();
            root.activated();
        } else if (!wasShown) menu.open();
    }
    onEntered: {
        tooltip.text = TrayService.getTooltipForItem(root.item);
    }

    Loader {
        id: menu
        function open() {
            menu.active = true;
        }
        active: false
        sourceComponent: SysTrayMenu {
            Component.onCompleted: this.open();
            trayItemMenuHandle: root.item.menu
            trayItemId: root.item.id
            anchor {
                window: root.QsWindow.window
                item: root
                gravity: root.barConfig.vertical
                    ? (root.barConfig.bottom ? Edges.Left : Edges.Right)
                    : (root.barConfig.bottom ? Edges.Top : Edges.Bottom)
                edges: root.barConfig.vertical
                    ? (root.barConfig.bottom ? Edges.Left : Edges.Right)
                    : (root.barConfig.bottom ? Edges.Top : Edges.Bottom)
            }
            onMenuOpened: (window) => root.menuOpened(window);
            onMenuClosed: {
                root.menuClosed(menu.item);
                menu.active = false;
            }
        }
    }

    IconImage {
        id: trayIcon
        visible: !Config.options.tray.monochromeIcons
        source: root.item.icon
        anchors.centerIn: parent
        width: parent.width
        height: parent.height
    }

    Loader {
        active: Config.options.tray.monochromeIcons
        anchors.fill: trayIcon
        sourceComponent: Item {
            Desaturate {
                id: desaturatedIcon
                visible: false // There's already color overlay
                anchors.fill: parent
                source: trayIcon
                desaturation: 0.8 // 1.0 means fully grayscale
            }
            ColorOverlay {
                anchors.fill: desaturatedIcon
                source: desaturatedIcon
                color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.9)
            }
        }
    }

    PopupToolTip {
        id: tooltip
        textFormat: Text.PlainText
        extraVisibleCondition: root.containsMouse && !root.quiet
        alternativeVisibleCondition: extraVisibleCondition
        anchorEdges: (!root.barConfig.bottom && !root.barConfig.vertical) ? Edges.Bottom : Edges.Top
    }
}
