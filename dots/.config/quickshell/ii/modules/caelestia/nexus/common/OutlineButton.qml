pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters

// caelestia4: the page's outline as a menu, for the narrow layouts, where the sidebar has no room for it
// (navpane/PageOutline.qml). Enter or Space opens the menu; Up and Down go to the section before and after
IconButton {
    id: root

    // The PageBase it is on (as an Item: PageBase makes this, and two types can't name each other)
    required property Item page
    property Menu menu

    function openMenu(): void {
        if (root.menu)
            root.menu.expanded = false;
        else
            root.menu = menuComp.createObject(root);
    }

    icon: "toc"
    font: Tokens.font.icon.medium
    type: IconButton.Text
    defaultRadius: Tokens.rounding.extraLarge // (round; isRound reads its own height, a loop with the ring below)
    inactiveOnColour: Colours.palette.m3onSurfaceVariant
    onClicked: openMenu()

    activeFocusOnTab: true
    Accessible.role: Accessible.ButtonMenu
    Accessible.name: Tr.tr("On this page")
    Accessible.onPressAction: root.openMenu()
    ToolTip.visible: (hovered || ring.show) && !root.menu
    ToolTip.delay: 500
    ToolTip.text: Tr.tr("On this page")
    Keys.onSpacePressed: openMenu()
    Keys.onReturnPressed: openMenu()
    Keys.onEnterPressed: openMenu()
    Keys.onUpPressed: root.page.jumpToSection(root.page.outlineIndex - 1)
    Keys.onDownPressed: root.page.jumpToSection(root.page.outlineIndex + 1)

    FocusRing {
        id: ring

        focusItem: root
    }

    Component {
        id: itemComp

        MenuItem {
            required property int section

            onClicked: root.page.jumpToSection(section)
        }
    }

    // Made when it opens, with the sections of that moment, and destroyed once it has faded out
    Component {
        id: menuComp

        Menu {
            id: menu

            attachTo: root
            marginY: Tokens.spacing.small

            Component.onCompleted: {
                items = root.page.outline.map((e, i) => itemComp.createObject(menu, {
                        text: e.text,
                        icon: e.depth > 0 ? "subdirectory_arrow_right" : "",
                        section: i
                    }));
                active = items[root.page.outlineIndex] ?? null;
                expanded = true;
            }
            onExpandedChanged: {
                if (!expanded)
                    closeTimer.start();
            }

            Shortcut {
                sequence: "Escape"
                enabled: menu.expanded
                onActivated: menu.expanded = false
            }

            Timer {
                id: closeTimer

                interval: 500
                onTriggered: menu.destroy()
            }
        }
    }
}
