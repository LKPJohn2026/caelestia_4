// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/SysTray.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, PcRippleButton and the fork's StyledPopup, no style editor, a click on the bar reaches it while a menu or the overflow popup is open, the grab ends with them, the popup closes when an icon in it opens its app, and no tooltip shows over the app list's menu
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.modules.end4pc.widgets

// caelestia4: the fork's tray (bar id "sysTray"). Pinned items sit in the bar, the rest behind the overflow button.
// Which items are pinned is the owner's tray setting (Config.options.tray, through TrayService), never a preset's.
Item {
    id: root
    property color contentColor: Appearance.colors.colOnLayer2
    property bool contentColorOverridden: false
    property bool vertical: false
    property bool invertSide: false
    property bool trayOverflowOpen: false
    property bool showSeparator: true
    property bool showOverflowMenu: true
    readonly property var barConfig: Config.options.end4pc.bar
    readonly property bool isOnLeft: End4PcState.listHas(root.barConfig.layouts.leftLayout, "sysTray")
    readonly property bool isMaterial: root.barConfig.cornerStyle === 3 || root.barConfig.cornerStyle === 4

    visible: SystemTray.items.values.length > 0
    implicitWidth: vertical ? End4PcAppearance.verticalBarWidth : (isMaterial ? pill.implicitWidth - Appearance.scaled(4) : gridLayout.implicitWidth)
    implicitHeight: vertical ? gridLayout.implicitHeight + Appearance.scaled(6) : End4PcAppearance.barHeight

    property list<var> pinnedItems: TrayService.pinnedItems
    property list<var> unpinnedItems: TrayService.unpinnedItems
    onUnpinnedItemsChanged: {
        if (unpinnedItems.length == 0) root.trayOverflowOpen = false
    }

    // caelestia4: one thing is open at a time: a pinned icon's menu, or the overflow popup with at most one menu of the
    // icons in it. The grab is there just as long. A menu whose icon went away with it (unpinned from that very menu, or
    // the app ended) has said nothing, but activeMenu turns null with it, and that ends the grab, which takes the keyboard
    // too
    property QtObject activeMenu: null
    // No tooltip of an icon over an open menu: the tray's own, or one of another item of the bar (the app list's)
    readonly property bool quiet: root.activeMenu !== null || (PopoutControl.openTray !== null && PopoutControl.openTray !== root)
    readonly property bool grabbing: root.trayOverflowOpen || root.activeMenu !== null
    onGrabbingChanged: {
        if (root.grabbing) PopoutControl.openTray = root
        else if (PopoutControl.openTray === root) PopoutControl.openTray = null
    }
    function menuOpened(window) {
        const last = root.activeMenu
        root.activeMenu = window
        if (last && last !== window) last.close()
    }
    function menuClosed(window) {
        if (root.activeMenu === window) root.activeMenu = null
    }
    function closeMenu() {
        if (root.activeMenu) root.activeMenu.close()
    }

    // The popup took the place of a pinned icon's menu, or it went, and the menu of an icon in it goes too
    onTrayOverflowOpenChanged: root.closeMenu()

    // A press outside the bar, the overflow popup and the open menu closes both. The bar's window is in the grab because
    // Hyprland gives a press outside one to the grab's own window and only then ends the grab: a click on another icon
    // would never reach it, and only close the menu. So a press on the bar is for barPressed
    HyprlandFocusGrab {
        active: root.grabbing
        windows: [root.QsWindow?.window, trayOverflowLayout.QsWindow?.window, root.activeMenu]
        onCleared: {
            root.trayOverflowOpen = false
            root.closeMenu()
        }
    }

    // The bar was pressed at that place of its window (PopoutControl.pressed, before the item there hears of it) while
    // something of the tray is open. What is open closes, as with a press outside, but the overflow button and the icon
    // whose menu it is close their own: closed here, their click would open it again
    function barPressed(window, x, y) {
        if (window !== root.QsWindow?.window || root.isAt(trayOverflowButton, x, y)) return
        root.trayOverflowOpen = false
        for (let i = 0; i < pinnedIcons.count; i++) {
            const icon = pinnedIcons.itemAt(i)
            if (icon?.menuShown && root.isAt(icon, x, y)) return
        }
        root.closeMenu()
    }
    function isAt(item, x, y) {
        return item.visible && item.contains(item.mapFromItem(null, x, y))
    }

    Rectangle {
        id: pill
        visible: false
        anchors.centerIn: parent
        color: "transparent"
        radius: Appearance.rounding.full
        implicitWidth: root.vertical ? Appearance.scaled(32) : gridLayout.implicitWidth
        implicitHeight: root.vertical ? gridLayout.implicitHeight + Appearance.scaled(12) : Appearance.scaled(32)
    }

    GridLayout {
        id: gridLayout
        columns: root.vertical ? 1 : -1
        anchors.centerIn: parent
        rowSpacing: Appearance.scaled(4)
        columnSpacing: -Appearance.scaled(6)

        PcRippleButton {
            id: trayOverflowButton
            visible: root.showOverflowMenu && root.unpinnedItems.length > 0
            toggled: root.trayOverflowOpen
            downAction: () => root.trayOverflowOpen = !root.trayOverflowOpen

            Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
            background.implicitWidth: Appearance.scaled(24)
            background.implicitHeight: Appearance.scaled(24)
            background.anchors.centerIn: this
            colBackgroundToggled: Appearance.colors.colSecondaryContainer
            colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
            colRippleToggled: Appearance.colors.colSecondaryContainerActive

            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                iconSize: Appearance.font.pixelSize.larger
                text: root.barConfig.bottom ? "keyboard_control_key" : "expand_more"
                horizontalAlignment: Text.AlignHCenter
                color: root.trayOverflowOpen ? Appearance.colors.colOnSecondaryContainer : root.contentColor
                rotation: (root.trayOverflowOpen ? 180 : 0) - (90 * root.vertical) + (180 * root.invertSide)
                Behavior on rotation {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            // What the popup reads as its hover target. The popup opens on click, not on hover, and a Button has no
            // containsMouse (the fork's popup read undefined there): this stand-in fills the button, so the popup sits
            // where the button is, and "hovered" means open, so closing plays the popup's close animation.
            Item {
                id: overflowAnchor
                anchors.fill: parent
                readonly property bool containsMouse: root.trayOverflowOpen && root.unpinnedItems.length > 0
            }

            StyledPopup {
                id: overflowPopup
                hoverTarget: overflowAnchor
                active: overflowAnchor.containsMouse || overflowPopup.closing

                GridLayout {
                    id: trayOverflowLayout
                    anchors.centerIn: parent
                    columns: Math.ceil(Math.sqrt(root.unpinnedItems.length))
                    columnSpacing: Appearance.scaled(6)
                    rowSpacing: Appearance.scaled(6)

                    Repeater {
                        // (kept icon by icon: a plain list makes all of them again when one app comes or goes, and the
                        // open menu went with its icon)
                        model: ScriptModel { values: root.unpinnedItems }
                        delegate: SysTrayItem {
                            required property SystemTrayItem modelData
                            item: modelData
                            quiet: root.quiet
                            // The app's window comes up: the popup would stay over it, and its grab keep the keyboard
                            onActivated: root.trayOverflowOpen = false
                            Layout.fillHeight: !root.vertical
                            Layout.fillWidth: root.vertical
                            onMenuClosed: (qsWindow) => root.menuClosed(qsWindow)
                            onMenuOpened: (qsWindow) => root.menuOpened(qsWindow)
                        }
                    }
                }
            }
        }

        Repeater {
            id: pinnedIcons
            model: ScriptModel { values: root.pinnedItems }
            delegate: SysTrayItem {
                required property SystemTrayItem modelData
                item: modelData
                quiet: root.quiet
                Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
                Layout.fillHeight: !root.vertical
                Layout.fillWidth: root.vertical
                Layout.leftMargin:  Appearance.scaled(6)
                Layout.rightMargin: Appearance.scaled(6)
                onMenuClosed: (qsWindow) => root.menuClosed(qsWindow)
                onMenuOpened: (qsWindow) => root.menuOpened(qsWindow)
            }
        }
    }
}
