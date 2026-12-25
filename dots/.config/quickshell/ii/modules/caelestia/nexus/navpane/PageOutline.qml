pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.nexus
import qs.modules.caelestia.nexus.common

// caelestia4: the open page's sections under its name in the sidebar, with the one being read marked. A click goes
// there. One Tab stop: Up and Down move in it, Enter or Space goes to the section. PageBase makes the outline
Column {
    id: root

    required property NexusState nState
    readonly property PageBase page: nState.activePage as PageBase
    readonly property Item currentEntry: entries.count > 0 ? entries.itemAt(page?.outlineIndex ?? -1) : null
    property int keyIdx: -1

    // The keyboard moved to this entry (the list scrolls to it)
    signal keyMoved(entry: Item)

    function moveKey(delta: int): void {
        const from = keyIdx < 0 ? (page?.outlineIndex ?? 0) : keyIdx;
        keyIdx = Math.max(0, Math.min(entries.count - 1, from + delta));
        keyMoved(entries.itemAt(keyIdx));
    }

    function openKey(): void {
        if (keyIdx >= 0)
            page?.jumpToSection(keyIdx);
    }

    activeFocusOnTab: true
    Accessible.role: Accessible.List
    Accessible.name: Tr.tr("On this page")
    onActiveFocusChanged: keyIdx = activeFocus ? (page?.outlineIndex ?? 0) : -1
    Keys.onUpPressed: moveKey(-1)
    Keys.onDownPressed: moveKey(1)
    Keys.onReturnPressed: openKey()
    Keys.onEnterPressed: openKey()
    Keys.onSpacePressed: openKey()

    // A sub-page has no line of its own in the sidebar, so its sections come under its title
    StyledText {
        anchors.left: parent.left
        anchors.right: parent.right
        leftPadding: Tokens.padding.large
        bottomPadding: Tokens.padding.extraSmall
        visible: root.nState.subPageIdxStack.length > 0
        text: root.page?.title ?? ""
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.label.small
        elide: Text.ElideRight
    }

    Repeater {
        id: entries

        model: root.page?.outline ?? []

        StyledRect {
            id: entry

            required property var modelData
            required property int index
            readonly property bool current: index === root.page?.outlineIndex

            anchors.left: parent?.left
            anchors.right: parent?.right
            implicitHeight: label.implicitHeight + Tokens.padding.extraSmall * 2
            radius: Tokens.rounding.small
            color: "transparent"

            Accessible.role: Accessible.Link
            Accessible.name: modelData.text
            Accessible.selected: current
            Accessible.onPressAction: root.page?.jumpToSection(index)

            StateLayer {
                onClicked: root.page?.jumpToSection(entry.index)
            }

            Rectangle {
                anchors.left: parent.left
                anchors.leftMargin: Tokens.padding.extraSmall
                anchors.verticalCenter: parent.verticalCenter
                visible: entry.current
                width: 3
                height: parent.height - Tokens.padding.small
                radius: 1.5
                color: Colours.palette.m3primary
            }

            StyledText {
                id: label

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Tokens.padding.large * (entry.modelData.depth + 1)
                anchors.rightMargin: Tokens.padding.small
                anchors.verticalCenter: parent.verticalCenter
                text: entry.modelData.text
                color: entry.current ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.medium
                elide: Text.ElideRight
            }

            // As in the page list: Up and Down move this ring
            Rectangle {
                anchors.fill: parent
                visible: root.activeFocus && entry.index === root.keyIdx
                color: "transparent"
                border.width: 2
                border.color: Colours.palette.m3primary
                radius: parent.radius
            }
        }
    }
}
