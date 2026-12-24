// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/SysTrayItem.qml; caelestia4 changes: reads end4pc.bar for the menu and tooltip side, no style editor, its tooltip held back and its menu opened over Caelestia's tray popout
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

// caelestia4: one tray icon of the end-4 bar. Left click activates the item, right click opens its menu (SysTrayMenu)
// on the side away from the bar's edge. The icon tint is the owner's tray.monochromeIcons.
MouseArea {
    id: root
    required property SystemTrayItem item
    property bool targetMenuOpen: false
    readonly property var barConfig: Config.options.end4pc.bar
    // caelestia4: Caelestia's tray menu popout stands in for this icon's tooltip (SysTray sets it, for pinned icons
    // only: this file is also the icon in the overflow popup, another window, where hover opens nothing of Caelestia's)
    property bool popoutHold: false
    // The icon's own end-4 menu (a right click) is open: no Caelestia menu beside it
    readonly property bool menuShown: menu.active

    signal menuOpened(qsWindow: var)
    signal menuClosed()

    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    implicitWidth: Appearance.scaled(20)
    implicitHeight: Appearance.scaled(20)
    onPressed: (event) => {
        switch (event.button) {
        case Qt.LeftButton:
            item.activate();
            break;
        }
        event.accepted = true;
    }
    onClicked: (event) => {
        if (event.button !== Qt.RightButton || !item.hasMenu) return;
        if (menu.active && menu.item && typeof menu.item.close === "function")
            menu.item.close();
        else {
            // caelestia4: the menu Caelestia's popout showed on hover makes way for this one
            PopoutControl.closeOn(root.QsWindow.window?.screen ?? null);
            menu.open();
        }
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
                root.menuClosed();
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
        extraVisibleCondition: root.containsMouse && !root.popoutHold
        alternativeVisibleCondition: extraVisibleCondition
        anchorEdges: (!root.barConfig.bottom && !root.barConfig.vertical) ? Edges.Bottom : Edges.Top
    }
}
