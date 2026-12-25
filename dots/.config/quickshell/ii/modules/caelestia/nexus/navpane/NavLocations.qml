pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.adapters
import Caelestia.I18n
import qs.modules.caelestia.nexus

VerticalFadeFlickable {
    id: root

    required property NexusState nState
    // caelestia4: NavPane's mode: "full", "medium" (descriptions on the current and hovered items only), "rail"
    // (icons only, labels in tooltips) or "single"
    property string mode: "full"
    readonly property bool rail: mode === "rail"
    // The item Up/Down moved to (keyboard only; Enter opens it). -1: none
    property int keyIdx: -1
    // caelestia4: the settings search (set by Nexus.qml): its live values give each page's changed dot. Null: no dots
    property SearchIndex searchIndex

    function focusList(): void {
        keyIdx = nState.currentPageIdx;
        forceActiveFocus(Qt.TabFocusReason);
    }

    function moveKey(delta: int): void {
        const n = PageRegistry.pages.length;
        const from = keyIdx < 0 ? nState.currentPageIdx : keyIdx;
        keyIdx = Math.max(0, Math.min(n - 1, from + delta));
        ensureVisible(keyIdx);
    }

    function openKey(): void {
        if (keyIdx >= 0)
            open(keyIdx);
    }

    function open(idx: int): void {
        nState.currentPageIdx = idx;
        nState.navShown = false; // single-pane: show the page
    }

    // caelestia4: scrolls so the item at idx is fully in view (the current page was often below the fold)
    function ensureVisible(idx: int): void {
        const entry = list.itemAt(idx);
        // The page's own card, without the outline under it, which can be longer than the list is high
        if (entry)
            ensureSpan(entry.y + entry.card.y, entry.card.height);
    }

    function ensureItemVisible(item: Item): void {
        if (item)
            ensureSpan(item.mapToItem(contentItem, 0, 0).y, item.height);
    }

    // The outline's current section, as the page is scrolled. Not under the mouse, which would then be over another one
    function ensureSectionVisible(): void {
        if (!listHover.hovered)
            ensureItemVisible(list.itemAt(nState.currentPageIdx)?.outline?.currentEntry ?? null);
    }

    function ensureSpan(y: real, h: real): void {
        if (height <= 0)
            return;
        // Clear of the edge fades, so the item is not shown faded
        const margin = Math.max(Tokens.spacing.medium, Math.min(height * fadeAmount, (height - h) / 2));
        let target = contentY;
        if (y - margin < contentY)
            target = y - margin;
        else if (y + h + margin > contentY + height)
            target = y + h + margin - height;
        target = Math.max(-topMargin, Math.min(target, contentHeight + bottomMargin - height));
        if (Math.abs(target - contentY) > 0.5) {
            scrollAnim.to = target;
            scrollAnim.restart();
        }
    }

    function ensureCurrentVisible(): void {
        ensureVisible(nState.currentPageIdx);
    }

    // caelestia4: a page's card moved or changed its height. Not the list's own height: that also changes with the outline
    // under the card, and the list would scroll away from the section just clicked or reached by keyboard.
    // Medium mode: not while the pointer is over the list, as a hovered item grows (its description shows) and scrolling
    // back to the current page then would move the list under the mouse
    function cardChanged(idx: int): void {
        if (idx === nState.currentPageIdx && (mode !== "medium" || !listHover.hovered))
            Qt.callLater(ensureCurrentVisible);
    }

    topMargin: Tokens.padding.large
    bottomMargin: Tokens.padding.large
    contentHeight: content.implicitHeight

    activeFocusOnTab: true
    Accessible.role: Accessible.List
    Accessible.name: Tr.tr("Pages")

    onActiveFocusChanged: {
        if (!activeFocus)
            keyIdx = -1;
    }
    Keys.onUpPressed: moveKey(-1)
    Keys.onDownPressed: moveKey(1)
    Keys.onReturnPressed: openKey()
    Keys.onEnterPressed: openKey()
    Keys.onSpacePressed: openKey()

    onHeightChanged: Qt.callLater(ensureCurrentVisible)
    Component.onCompleted: Qt.callLater(ensureCurrentVisible)

    HoverHandler {
        id: listHover
    }

    Connections {
        function onCurrentPageIdxChanged(): void {
            Qt.callLater(root.ensureCurrentVisible);
        }

        target: root.nState
    }

    Connections {
        function onOutlineIndexChanged(): void {
            Qt.callLater(root.ensureSectionVisible);
        }

        target: root.nState.activePage
        ignoreUnknownSignals: true
    }

    Anim {
        id: scrollAnim

        target: root
        property: "contentY"
        type: Anim.DefaultEffects
    }

    TapHandler {
        onTapped: root.focus = true
    }

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.extraSmall

        Repeater {
            id: list

            model: PageRegistry.pages

            // caelestia4: a page's card and, under the open page's, its outline
            ColumnLayout {
                id: entry

                required property var modelData
                required property int index
                readonly property alias card: item
                readonly property PageOutline outline: outlineLoader.item as PageOutline

                Layout.fillWidth: true
                Layout.topMargin: index !== 0 && item.isCategoryStart ? Tokens.spacing.medium : 0
                spacing: 0
                onYChanged: root.cardChanged(index)

                StyledRect {
                    id: item

                    readonly property var modelData: entry.modelData
                    readonly property int index: entry.index

                    readonly property bool isCurrentPage: index === root.nState.currentPageIdx
                    readonly property bool fullBadge: root.mode === "full" || root.mode === "single"
                    readonly property bool isKeyItem: index === root.keyIdx && root.activeFocus
                    // caelestia4: medium mode shows the description only on the current and hovered items
                    readonly property bool showDesc: root.mode === "full" || root.mode === "single" || (root.mode === "medium" && (isCurrentPage || stateLayer.containsMouse || isKeyItem))
                    readonly property bool isCategoryStart: index === 0 || PageRegistry.pages[index - 1].category !== modelData.category
                    readonly property bool isCategoryEnd: index === list.model.length - 1 || PageRegistry.pages[index + 1].category !== modelData.category
                    // caelestia4: how many settings on this page differ from their defaults (the dot)
                    readonly property int changedCount: root.searchIndex?.changedByPage[modelData.id] ?? 0
                    readonly property string changedText: changedCount > 0 ? Tr.trN("%n changed setting", "%n changed settings", changedCount) : ""

                    Layout.fillWidth: true
                    implicitHeight: {
                        const h = layout.implicitHeight + layout.anchors.margins * 2;
                        return h % 2 === 0 ? h : h + 1;
                    }
                    onHeightChanged: root.cardChanged(index)

                    color: isCurrentPage ? Colours.palette.m3secondaryContainer : Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)

                    topLeftRadius: stateLayer.pressed ? Tokens.rounding.medium : isCurrentPage ? Tokens.rounding.extraLargeIncreased : isCategoryStart ? Tokens.rounding.extraLarge : Tokens.rounding.extraSmall
                    topRightRadius: stateLayer.pressed ? Tokens.rounding.medium : isCurrentPage ? Tokens.rounding.extraLargeIncreased : isCategoryStart ? Tokens.rounding.extraLarge : Tokens.rounding.extraSmall
                    bottomLeftRadius: stateLayer.pressed ? Tokens.rounding.medium : isCurrentPage ? Tokens.rounding.extraLargeIncreased : isCategoryEnd ? Tokens.rounding.extraLarge : Tokens.rounding.extraSmall
                    bottomRightRadius: stateLayer.pressed ? Tokens.rounding.medium : isCurrentPage ? Tokens.rounding.extraLargeIncreased : isCategoryEnd ? Tokens.rounding.extraLarge : Tokens.rounding.extraSmall

                    RadiusBehavior on topLeftRadius {}
                    RadiusBehavior on topRightRadius {}
                    RadiusBehavior on bottomLeftRadius {}
                    RadiusBehavior on bottomRightRadius {}

                    StateLayer {
                        id: stateLayer

                        anchors.fill: parent
                        topLeftRadius: parent.topLeftRadius
                        topRightRadius: parent.topRightRadius
                        bottomLeftRadius: parent.bottomLeftRadius
                        bottomRightRadius: parent.bottomRightRadius

                        onClicked: root.open(item.index)
                    }

                    // caelestia4: Up/Down in the list moves this ring; Enter opens the item
                    Rectangle {
                        anchors.fill: parent
                        z: 10
                        visible: item.isKeyItem
                        color: "transparent"
                        border.width: 2
                        border.color: Colours.palette.m3primary
                        topLeftRadius: parent.topLeftRadius
                        topRightRadius: parent.topRightRadius
                        bottomLeftRadius: parent.bottomLeftRadius
                        bottomRightRadius: parent.bottomRightRadius
                    }

                    Accessible.role: Accessible.PageTab
                    Accessible.name: item.modelData.label
                    Accessible.description: item.changedText ? Tr.trCtx("%1. %2", "two sentences").arg(item.modelData.description).arg(item.changedText) : item.modelData.description
                    Accessible.selected: item.isCurrentPage

                    // caelestia4: the rail shows the label as a tooltip
                    ToolTip.visible: root.rail && (stateLayer.containsMouse || item.isKeyItem)
                    ToolTip.delay: stateLayer.containsMouse ? 300 : 0
                    ToolTip.text: item.changedText ? item.modelData.label + "\n" + item.changedText : item.modelData.label

                    RowLayout {
                        id: layout

                        anchors.fill: parent
                        anchors.margins: root.rail ? Tokens.padding.small : Tokens.padding.large
                        anchors.topMargin: root.mode === "medium" ? Tokens.padding.medium : anchors.margins
                        anchors.bottomMargin: root.mode === "medium" ? Tokens.padding.medium : anchors.margins
                        spacing: Tokens.spacing.medium

                        StyledRect {
                            id: badge

                            // caelestia4: full mode: as high as the label and description; the other modes: a fixed size,
                            // as an item may have no description line
                            Layout.fillHeight: item.fullBadge
                            Layout.alignment: root.rail ? Qt.AlignHCenter : Qt.AlignVCenter
                            Layout.topMargin: item.fullBadge ? -1 : 0
                            Layout.bottomMargin: item.fullBadge ? -1 : 0
                            implicitWidth: item.fullBadge ? height : implicitHeight
                            implicitHeight: item.fullBadge ? 0 : badgeIcon.implicitHeight + (root.rail ? Tokens.padding.small : Tokens.padding.extraSmall) * 2

                            radius: Tokens.rounding.full
                            color: item.isCurrentPage ? Colours.palette.m3primary : Colours.palette.m3secondaryContainer

                            MaterialIcon {
                                id: badgeIcon

                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: 1

                                text: item.modelData.icon
                                color: item.isCurrentPage ? Colours.palette.m3onPrimary : Colours.palette.m3onSecondaryContainer
                                fontStyle: Tokens.font.icon.builders.medium.weight(Font.Medium).build()
                                grade: 25
                                fill: item.modelData.noFill ? 0 : 1
                            }

                            // caelestia4: the rail's changed dot, on the badge's top right corner (ringed in the item's
                            // colour, so it shows on the current page's badge too)
                            Rectangle {
                                visible: root.rail && item.changedCount > 0
                                x: parent.width - width + 2
                                y: -2
                                implicitWidth: 10
                                implicitHeight: 10
                                radius: 5
                                color: Colours.palette.m3primary
                                border.width: 2
                                border.color: item.color
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: !root.rail
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                text: item.modelData.label
                                font: Tokens.font.body.medium
                                wrapMode: Text.WordWrap // caelestia4: wrap, not elide, at narrow widths
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: item.showDesc
                                text: item.modelData.description
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                                wrapMode: Text.WordWrap
                            }
                        }

                        // caelestia4: the changed dot (as a row's modified dot), with its count as a tooltip
                        Item {
                            Layout.alignment: Qt.AlignVCenter
                            visible: !root.rail && item.changedCount > 0
                            implicitWidth: 16
                            implicitHeight: 16

                            ToolTip.visible: dotHover.hovered
                            ToolTip.delay: 300
                            ToolTip.text: item.changedText

                            HoverHandler {
                                id: dotHover
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: 3
                                color: Colours.palette.m3primary
                            }
                        }
                    }
                }

                Item {
                    id: outlineSlot

                    // The rail has no room for it and the single layout shows the page or this list, not both: there
                    // the page has a button for it (common/OutlineButton.qml)
                    readonly property bool wanted: item.isCurrentPage && (root.mode === "full" || root.mode === "medium") && (root.nState.activePage?.outlineShown ?? false)

                    Layout.fillWidth: true
                    implicitHeight: wanted && entry.outline ? entry.outline.implicitHeight + Tokens.spacing.extraSmall : 0
                    clip: true

                    Behavior on implicitHeight {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    Loader {
                        id: outlineLoader

                        anchors.left: parent.left
                        anchors.right: parent.right
                        y: Tokens.spacing.extraSmall
                        active: outlineSlot.wanted
                        sourceComponent: PageOutline {
                            nState: root.nState
                            onKeyMoved: section => root.ensureItemVisible(section)
                        }
                    }
                }
            }
        }
    }

    component RadiusBehavior: Behavior {
        Anim {
            type: Anim.DefaultEffects
        }
    }
}
