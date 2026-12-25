pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.components.effects
import qs.modules.caelestia.adapters
import qs.modules.caelestia.drawers

MouseArea {
    id: root

    enum Side {
        Top,
        Bottom,
        Left,
        Right
    }

    required property Item attachTo
    property int attachSideX: Menu.Right
    property int attachSideY: Menu.Bottom
    property int thisSideX: Menu.Right
    property int thisSideY: Menu.Top
    property real marginX
    property real marginY

    property list<MenuItem> items
    property MenuItem active: items[0] ?? null
    property bool expanded

    // caelestia4: open on the other side when this one has too little room and the other more, and keep the menu
    // inside its window: a long menu (Nexus' minute lists) under a low row went past the window's bottom, where it
    // can't be clicked or scrolled to
    readonly property real spaceBelow: {
        if (!visible || !parent) // only while shown: read while the menu moves to its window, it looped
            return 0;
        watcher.transform;
        return parent.height - attachTo.mapToItem(parent, 0, attachTo.height).y;
    }
    readonly property real spaceAbove: {
        if (!visible || !parent) // only while shown: read while the menu moves to its window, it looped
            return 0;
        watcher.transform;
        return attachTo.mapToItem(parent, 0, 0).y;
    }
    readonly property bool opensDown: thisSideY === Menu.Top
    readonly property bool flipY: {
        const need = fullHeight + Math.abs(marginY);
        return opensDown ? spaceBelow < need && spaceAbove > spaceBelow : spaceAbove < need && spaceBelow > spaceAbove;
    }
    readonly property int effAttachSideY: flipY ? (attachSideY === Menu.Top ? Menu.Bottom : Menu.Top) : attachSideY
    readonly property int effThisSideY: flipY ? (thisSideY === Menu.Top ? Menu.Bottom : Menu.Top) : thisSideY
    // A menu taller than the room on its side scrolls (the room left in the window; when that's too little, the window's
    // height, with the menu moved up to fit)
    readonly property real padding: Tokens.padding.extraSmall
    readonly property real fullHeight: column.implicitHeight + padding * 2
    readonly property real maxHeight: {
        const edge = Tokens.padding.small;
        const room = (effThisSideY === Menu.Top ? spaceBelow : spaceAbove) - Math.abs(marginY) - edge;
        return room >= Math.min(fullHeight, 240) ? room : (parent ? parent.height - edge * 2 : fullHeight);
    }

    // Open on the picked item when the list scrolls
    onExpandedChanged: {
        if (!expanded || flick.contentHeight <= flick.height)
            return;
        const row = repeater.itemAt(items.indexOf(active));
        flick.contentY = row ? Math.max(0, Math.min(row.y + row.height / 2 - flick.height / 2, flick.contentHeight - flick.height)) : 0;
    }

    signal itemSelected(item: MenuItem)

    parent: {
        const win = QsWindow.window;
        const contentWin = win as ContentWindow; // If inside the drawer content window, put it inside the interaction wrapper so hover works
        return contentWin ? contentWin.interactionWrapper : (win as QsWindow)?.contentItem ?? attachTo; // (no window yet while it is made)
    }
    anchors.fill: parent

    enabled: expanded
    hoverEnabled: expanded
    cursorShape: expanded ? Qt.ArrowCursor : undefined
    onClicked: expanded = false

    opacity: expanded ? 1 : 0
    // caelestia4: hidden once faded out. A closed menu is only transparent and scaled down, and the wheel blocker in it
    // stayed enabled, so it ate the clicks on the rows under the row that owns it (Nexus > Power: only the first of
    // three select rows could be clicked)
    visible: opacity > 0
    layer.enabled: opacity < 1

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    TransformWatcher {
        id: watcher

        a: root.parent
        b: root.attachTo
    }

    Elevation {
        id: menu

        x: {
            watcher.transform; // mapToItem is not reactive so this forces updates
            const item = root.attachTo;
            let off = root.attachSideX === Menu.Left ? 0 : item.width;
            if (root.thisSideX === Menu.Right)
                off -= width;
            return item.mapToItem(root.parent, off, 0).x + root.marginX;
        }
        y: {
            watcher.transform; // mapToItem is not reactive so this forces updates
            const item = root.attachTo;
            let off = root.effAttachSideY === Menu.Top ? 0 : item.height;
            if (root.effThisSideY === Menu.Bottom)
                off -= height;
            const y = item.mapToItem(root.parent, 0, off).y + (root.flipY ? -root.marginY : root.marginY);
            return Math.max(0, Math.min(y, root.parent.height - height));
        }

        radius: Tokens.rounding.large
        level: 2

        implicitWidth: Math.max(200, column.implicitWidth + root.padding * 2 + (flick.interactive ? scrollBar.width : 0))
        implicitHeight: Math.min(root.fullHeight, root.maxHeight)

        transform: Scale {
            yScale: root.expanded ? 1 : 0.1
            origin.y: root.effThisSideY === Menu.Bottom ? menu.height : 0

            Behavior on yScale {
                Anim {}
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.expanded
            hoverEnabled: true
            onWheel: e => e.accepted = true
        }

        StyledRect {
            anchors.fill: parent
            radius: parent.radius
            color: Colours.palette.m3surfaceContainerLow

            StyledFlickable {
                id: flick

                anchors.fill: parent
                anchors.margins: root.padding
                contentHeight: column.implicitHeight
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                StyledScrollBar.vertical: StyledScrollBar {
                    id: scrollBar

                    flickable: flick
                }

                ColumnLayout {
                    id: column

                    width: flick.width - (flick.interactive ? scrollBar.width : 0)
                    spacing: 0

                    Repeater {
                        id: repeater

                        model: root.items

                        StyledRect {
                            id: item

                            required property int index
                            required property MenuItem modelData
                            readonly property bool active: modelData === root?.active

                            Layout.fillWidth: true
                            implicitWidth: menuOptionRow.implicitWidth + Tokens.padding.medium * 2
                            implicitHeight: menuOptionRow.implicitHeight + Tokens.padding.medium * 2

                            radius: active ? Tokens.rounding.medium : Tokens.rounding.extraSmall
                            topLeftRadius: index === 0 ? Tokens.rounding.medium : radius
                            topRightRadius: index === 0 ? Tokens.rounding.medium : radius
                            bottomLeftRadius: index === repeater?.count - 1 ? Tokens.rounding.medium : radius
                            bottomRightRadius: index === repeater?.count - 1 ? Tokens.rounding.medium : radius

                            color: Qt.alpha(Colours.palette.m3tertiaryContainer, active ? 1 : 0)

                            Behavior on radius {
                                Anim {}
                            }

                            StateLayer {
                                topLeftRadius: parent.topLeftRadius
                                topRightRadius: parent.topRightRadius
                                bottomLeftRadius: parent.bottomLeftRadius
                                bottomRightRadius: parent.bottomRightRadius

                                color: item.active ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurface
                                disabled: !root.expanded
                                onClicked: {
                                    root.itemSelected(item.modelData);
                                    root.active = item.modelData;
                                    item.modelData.clicked();
                                    root.expanded = false;
                                }
                            }

                            RowLayout {
                                id: menuOptionRow

                                anchors.fill: parent
                                anchors.margins: Tokens.padding.medium
                                spacing: Tokens.spacing.small

                                MaterialIcon {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: item.modelData?.icon ?? ""
                                    color: item.active ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.fillWidth: true
                                    text: item.modelData?.text ?? ""
                                    color: item.active ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurface
                                }

                                Loader {
                                    asynchronous: true
                                    Layout.alignment: Qt.AlignVCenter
                                    active: item.modelData?.trailingIcon.length > 0
                                    visible: active

                                    sourceComponent: MaterialIcon {
                                        text: item.modelData.trailingIcon
                                        color: item.active ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
