// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/SysTray.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, PcRippleButton and the fork's StyledPopup, no style editor, says which pinned icon opens Caelestia's tray menu popout on hover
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
    property var activeMenu: null
    readonly property var barConfig: Config.options.end4pc.bar
    readonly property bool isOnLeft: End4PcState.listHas(root.barConfig.layouts.leftLayout, "sysTray")
    readonly property bool isMaterial: root.barConfig.cornerStyle === 3 || root.barConfig.cornerStyle === 4

    visible: SystemTray.items.values.length > 0
    implicitWidth: vertical ? End4PcAppearance.verticalBarWidth : (isMaterial ? pill.implicitWidth - Appearance.scaled(4) : gridLayout.implicitWidth)
    implicitHeight: vertical ? gridLayout.implicitHeight + Appearance.scaled(6) : End4PcAppearance.barHeight

    property list<var> pinnedItems: TrayService.pinnedItems

    // caelestia4: Caelestia's tray menu popout for the pinned icon under (x, y), for the group's hover hook
    // (CaelestiaPopoutHover): only an icon Caelestia has a menu for (PopoutControl.trayMapped, Caelestia's own rule), and
    // not while its end-4 menu is open. The overflow button and the icons behind it open nothing on hover.
    property bool caelestiaPopoutHold: false
    function caelestiaPopoutAt(x: real, y: real): var {
        for (let i = 0; i < pinnedIcons.count; i++) {
            const icon = pinnedIcons.itemAt(i);
            if (!icon || !icon.visible)
                continue;
            const at = root.mapToItem(icon, x, y);
            if (!icon.contains(at))
                continue;
            return PopoutControl.trayMapped(icon.item) && !icon.menuShown ? {
                name: PopoutControl.trayName(icon.item),
                anchor: icon
            } : null;
        }
        return null;
    }
    property list<var> unpinnedItems: TrayService.unpinnedItems
    onUnpinnedItemsChanged: {
        if (unpinnedItems.length == 0) root.closeOverflowMenu()
    }

    function grabFocus() { focusGrab.active = true }
    function setExtraWindowAndGrabFocus(window) {
        if (root.activeMenu && root.activeMenu !== window) {
            if (typeof root.activeMenu.close === "function")
                root.activeMenu.close()
            root.activeMenu = null
        }
        root.activeMenu = window
        root.grabFocus()
    }
    function releaseFocus() { focusGrab.active = false }
    function closeOverflowMenu() { focusGrab.active = false }

    onTrayOverflowOpenChanged: {
        if (root.trayOverflowOpen) root.grabFocus()
    }

    // A click outside the overflow popup and the open menu closes both
    HyprlandFocusGrab {
        id: focusGrab
        active: false
        windows: [trayOverflowLayout.QsWindow?.window, root.activeMenu]
        onCleared: {
            root.trayOverflowOpen = false
            if (root.activeMenu) {
                root.activeMenu.close()
                root.activeMenu = null
            }
        }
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
                        model: root.unpinnedItems
                        delegate: SysTrayItem {
                            required property SystemTrayItem modelData
                            item: modelData
                            Layout.fillHeight: !root.vertical
                            Layout.fillWidth: root.vertical
                            onMenuClosed: root.releaseFocus()
                            onMenuOpened: (qsWindow) => root.setExtraWindowAndGrabFocus(qsWindow)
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
                popoutHold: root.caelestiaPopoutHold && PopoutControl.trayMapped(modelData)
                Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
                Layout.fillHeight: !root.vertical
                Layout.fillWidth: root.vertical
                Layout.leftMargin:  Appearance.scaled(6)
                Layout.rightMargin: Appearance.scaled(6)
                onMenuClosed: root.releaseFocus()
                onMenuOpened: (qsWindow) => root.setExtraWindowAndGrabFocus(qsWindow)
            }
        }
    }
}
