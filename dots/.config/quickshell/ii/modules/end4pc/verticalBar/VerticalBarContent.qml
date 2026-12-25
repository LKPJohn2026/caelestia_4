// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/verticalBar/VerticalBarContent.qml; caelestia4 changes: items only from BarControl's id-to-file map with vertical: true passed to each item that has it, reads end4pc.bar and End4PcAppearance, no glass, one delegate for the three sections
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import qs
import qs.services
import qs.modules.common
import qs.modules.end4pc
import qs.modules.end4pc.widgets
import qs.modules.end4pc.bar
import qs.modules.caelestia.adapters as CA

// caelestia4: the vertical bar's three sections, top to bottom: the preset's left, middle and right layouts, each a
// column of BarGroups holding the items. Changes from the fork:
// - The same ids and files as the horizontal bar, through BarControl's map only (plan D4): an id outside it is
//   skipped with a warning and never becomes a URL. The fork resolved "../bar/<Name>.qml" from any id.
// - An item lays itself out vertically when it is made with vertical: true (BarControl.verticalProps, an initial
//   property). The fork set it after the item was made, so each item was first laid out horizontally and then flipped.
// - The fork's glass (WindowGlass, glass tabs and flares) is not ported; every surface paints its own colour.
// - The fork repeated one Loader delegate six times (three sections, with and without the M3 pill wrapper); here one
//   delegate takes a prepared entry list for any section, as in BarContent.
Item {
    id: root
    implicitWidth: End4PcAppearance.verticalBarWidth
    height: parent.height

    readonly property var conf: Config.options.end4pc.bar

    readonly property bool isMaterial: root.conf.cornerStyle === 3 || root.conf.cornerStyle === 4
    readonly property bool isMaterialHug: root.conf.cornerStyle === 4
    readonly property bool isSplitHug: root.conf.cornerStyle === 6
    readonly property bool hasTabs: root.isMaterialHug || root.isSplitHug
    readonly property bool useTabWrapper: root.isMaterial || root.isSplitHug
    readonly property bool isPanel: root.conf.cornerStyle === 5
    readonly property real splitGroupSpacing: root.conf.borderless === "transparent" ? -Appearance.scaled(4) : root.conf.borderless === "segmented" ? -2 : 2
    readonly property real columnSpacing: root.conf.borderless === "transparent" ? -Appearance.scaled(4)
        : (root.conf.borderless === "segmented" && root.isPanel) ? 3
        : root.conf.borderless === "segmented" ? -2
        : root.isPanel ? 4 : 2
    readonly property color materialPillBgColor: (root.conf.followFrameColor && root.conf.frameColor)
        ? Appearance.getColorFromName(root.conf.frameColor)
        : End4PcAppearance.colUiBackground
    readonly property color frameFill: root.conf.followFrameColor
        ? Appearance.getColorFromName(root.conf.frameColor)
        : End4PcAppearance.colUiBackground
    // The gap above the top section and below the bottom one
    readonly property real endMargin: root.hasTabs ? 0
        : (root.useTabWrapper ? End4PcAppearance.gapsOut : (root.conf.cornerStyle === 1 || root.isPanel ? Appearance.scaled(4) : Appearance.scaled(10)))

    readonly property bool trayHasItems: SystemTray.items.values.length > 0

    // A layout (a Qt sequence, list<string>) to a plain JS array of the ids this bar draws: known ids only, and no
    // tray while it is empty. Plain loops, no Array methods on the Qt sequence.
    function filterLayout(layout: var, section: string): var {
        const out = [];
        const n = layout?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const name = layout[i];
            if (!BarControl.hasItem(name)) {
                BarControl.getWidgetUrl(name); // warns once
                continue;
            }
            // The island is never drawn in a vertical bar (BarControl.allowedIn): skipped without a warning
            if (!BarControl.allowedIn(name, section, true))
                continue;
            if (name === "sysTray" && !root.trayHasItems)
                continue;
            out.push(name);
        }
        return out;
    }

    readonly property var effectiveLeftLayout: filterLayout(root.conf.layouts.leftLayout, "leftLayout")
    readonly property var effectiveMiddleLayout: filterLayout(root.conf.layouts.middleLayout, "middleLayout")
    readonly property var effectiveRightLayout: filterLayout(root.conf.layouts.rightLayout, "rightLayout")

    // center-only: no top or bottom items, the middle is one pill hanging off the edge. Never with the M3 / Split Hug
    // wrappers, which draw their own pill per section (BarControl.drawnCenterOnly reads it the same way).
    readonly property bool centerOnly: !root.useTabWrapper
        && root.effectiveLeftLayout.length === 0
        && root.effectiveRightLayout.length === 0
    readonly property real centerPillY: centerPill.y
    readonly property real centerPillHeight: centerPill.height

    Binding {
        target: End4PcState
        property: "barCenterOnly"
        value: root.centerOnly
        restoreMode: Binding.RestoreBindingOrValue
    }

    // One entry per item of a section, for the shared delegate: its id, the section's count (for the group's end
    // radii), whether it is a mirrored visualizer (every second visualizer in a section, as in the fork) and whether
    // it sits in an M3 pill wrapper
    function entries(layout: var, material: bool): var {
        const out = [];
        let visualizers = 0;
        for (let i = 0; i < layout.length; i++) {
            out.push({
                name: layout[i],
                total: layout.length,
                mirrored: visualizers % 2 === 1,
                material: material
            });
            if (layout[i] === "visualizer")
                visualizers++;
        }
        return out;
    }

    // The fork's vertical list (media keeps its own circle here, where the horizontal bar paints a pill behind it)
    function shouldPaintMaterialPill(name: string): bool {
        if (!root.isMaterial)
            return false;
        switch (name) {
        case "workspaces":
        case "divisor":
        case "powerButton":
        case "media":
        case "docktoPanel":
        case "leftSidebarButton":
        case "dynamicIsland":
        case "avatar":
            return false;
        default:
            return true;
        }
    }

    function getMaterialPillColor(name: string): color {
        if (!root.isMaterial)
            return Appearance.colors.colPrimaryContainer;
        switch (name) {
        case "media":
        case "sysTray":
            return Appearance.colors.colSecondaryContainer;
        case "resources":
            return Appearance.colors.colTertiaryContainer;
        case "systemIcons":
            return Appearance.colors.colPrimary;
        default:
            return Appearance.colors.colPrimaryContainer;
        }
    }

    // caelestia4: with a larger text size a full bar's sections would run into each other on a low screen; they are drawn
    // smaller together then, never below their size at 100 % (as BarContent.fit)
    readonly property real fit: {
        const length = Math.max(topItem.height, bottomItem.height + sudoSign.height + limitsSign.height) + absoluteCenter.height / 2;
        const room = contentContainer.height / 2 - root.endMargin; // (the margin keeps its size)
        return Appearance.fontScale > 1 && length > room && room > 0 ? Math.max(1 / Appearance.fontScale, room / length) : 1;
    }

    property var screen: root.QsWindow?.window?.screen ?? null

    // The one delegate of every section: a vertical BarGroup around the item's Loader. modelData is an entries() entry.
    Component {
        id: groupDelegate
        BarGroup {
            id: group
            required property var modelData
            required property int index
            Layout.fillWidth: true
            vertical: true
            currentIndex: group.index
            widgetName: group.modelData.name
            totalCount: group.modelData.total
            paintBackground: group.modelData.name !== "dynamicIsland"
            paintMaterialPill: group.modelData.material && root.shouldPaintMaterialPill(group.modelData.name)
            bgColor: group.modelData.material ? root.getMaterialPillColor(group.modelData.name) : Appearance.colors.colPrimaryContainer
            Loader {
                id: itemLoader
                Layout.fillWidth: true
                // vertical: true as an initial property, only for an item that has it (an unknown initial property
                // would warn), and only through the map's URL
                Component.onCompleted: itemLoader.setSource(BarControl.getWidgetUrl(group.modelData.name),
                    BarControl.verticalProps(group.modelData.name))
                // Only the visualizer: Qt Quick Controls (the bar's buttons) have a read-only `mirrored` of their own
                onLoaded: {
                    if (item && group.modelData.name === "visualizer")
                        item.mirrored = group.modelData.mirrored;
                }
            }
        }
    }

    Rectangle {
        id: barBackground
        anchors.fill: parent
        anchors.margins: root.conf.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut : 0
        color: (!root.centerOnly && root.conf.showBackground && root.conf.cornerStyle !== 2 && !root.useTabWrapper)
            ? root.frameFill : "transparent"
        radius: root.conf.cornerStyle === 1 ? Appearance.rounding.windowRounding + 6 : 0
        border.width: (!root.centerOnly && root.conf.cornerStyle === 1) ? 1 : 0
        border.color: root.conf.showBackground ? Appearance.colors.colLayer0Border : "transparent"
    }

    // center-only: the middle section's pill, flat against the screen edge with Hug (0)
    Rectangle {
        id: centerPill
        visible: root.centerOnly && root.conf.showBackground && root.conf.cornerStyle !== 2
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        height: root.fit * (middleCol.implicitHeight + Appearance.scaled(7))
        width: parent.width - (root.conf.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut * 2 : 0)
        color: root.frameFill
        radius: root.conf.cornerStyle === 1 ? Appearance.rounding.windowRounding : 0
        border.width: root.conf.cornerStyle === 1 ? 1 : 0
        border.color: Appearance.colors.colLayer0Border

        bottomRightRadius: root.conf.cornerStyle === 0 && !root.conf.bottom ? Appearance.rounding.screenRounding : radius
        topRightRadius: root.conf.cornerStyle === 0 && !root.conf.bottom ? Appearance.rounding.screenRounding : radius
        bottomLeftRadius: root.conf.cornerStyle === 0 && root.conf.bottom ? Appearance.rounding.screenRounding : radius
        topLeftRadius: root.conf.cornerStyle === 0 && root.conf.bottom ? Appearance.rounding.screenRounding : radius
    }

    Item {
        id: contentContainer
        anchors.fill: barBackground

        // Top (the preset's left layout)
        Item {
            id: topItem
            scale: root.fit
            transformOrigin: !root.hasTabs ? Item.Top : root.conf.bottom ? Item.TopRight : Item.TopLeft
            anchors.top: parent.top
            anchors.topMargin: root.endMargin
            anchors.left: parent.left
            anchors.right: parent.right
            height: root.useTabWrapper
                ? (root.effectiveLeftLayout.length > 0 ? (topMaterialPill.height + (root.hasTabs ? topBottomOutwardCorner.implicitSize : 0)) : 0)
                : topCol.implicitHeight

            // Material pill wrapper
            Rectangle {
                id: topMaterialPill
                visible: root.useTabWrapper && root.effectiveLeftLayout.length > 0
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: root.effectiveLeftLayout.length > 0 ? topMaterialCol.implicitHeight + (root.hasTabs ? Appearance.scaled(16) : Appearance.scaled(10)) : 0
                radius: root.hasTabs ? 0 : Appearance.rounding.full
                color: root.materialPillBgColor

                topLeftRadius: root.hasTabs ? 0 : radius
                topRightRadius: root.hasTabs ? 0 : radius
                bottomLeftRadius: (root.hasTabs && root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                bottomRightRadius: (root.hasTabs && !root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)

                ColumnLayout {
                    id: topMaterialCol
                    anchors.centerIn: parent
                    spacing: root.isSplitHug ? root.splitGroupSpacing : Appearance.scaled(3)

                    Repeater {
                        model: root.useTabWrapper ? root.entries(root.effectiveLeftLayout, true) : []
                        delegate: groupDelegate
                    }
                }
            }

            RoundCorner {
                id: topBottomOutwardCorner
                visible: root.hasTabs && root.effectiveLeftLayout.length > 0
                anchors.top: topMaterialPill.bottom
                anchors.left: !root.conf.bottom ? parent.left : undefined
                anchors.right: root.conf.bottom ? parent.right : undefined
                implicitSize: Appearance.rounding.screenRounding
                color: root.materialPillBgColor
                corner: !root.conf.bottom ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.TopRight
            }

            // Non-material layout
            ColumnLayout {
                id: topCol
                anchors.fill: parent
                visible: !root.useTabWrapper
                spacing: root.columnSpacing

                Repeater {
                    model: root.useTabWrapper ? [] : root.entries(root.effectiveLeftLayout, false)
                    delegate: groupDelegate
                }
            }
        }

        // Center (the preset's middle layout)
        Item {
            id: absoluteCenter
            scale: root.fit
            transformOrigin: !root.hasTabs ? Item.Center : root.conf.bottom ? Item.Right : Item.Left
            anchors.centerIn: parent
            width: parent.width
            height: root.useTabWrapper
                ? (root.effectiveMiddleLayout.length > 0 ? (centerMaterialPill.height + (root.hasTabs ? (centerTopOutwardCorner.implicitSize + centerBottomOutwardCorner.implicitSize) : 0)) : 0)
                : middleCol.implicitHeight

            RoundCorner {
                id: centerTopOutwardCorner
                visible: root.hasTabs && root.effectiveMiddleLayout.length > 0
                anchors.bottom: centerMaterialPill.top
                anchors.left: !root.conf.bottom ? parent.left : undefined
                anchors.right: root.conf.bottom ? parent.right : undefined
                implicitSize: Appearance.rounding.screenRounding
                color: root.materialPillBgColor
                corner: !root.conf.bottom ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.BottomRight
            }

            // Material pill wrapper
            Rectangle {
                id: centerMaterialPill
                visible: root.useTabWrapper && root.effectiveMiddleLayout.length > 0
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                height: root.effectiveMiddleLayout.length > 0 ? centerMaterialCol.implicitHeight + (root.hasTabs ? Appearance.scaled(16) : Appearance.scaled(10)) : 0
                radius: root.hasTabs ? 0 : Appearance.rounding.full
                color: root.materialPillBgColor

                topLeftRadius: (root.hasTabs && root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                bottomLeftRadius: (root.hasTabs && root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                topRightRadius: (root.hasTabs && !root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                bottomRightRadius: (root.hasTabs && !root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)

                ColumnLayout {
                    id: centerMaterialCol
                    anchors.centerIn: parent
                    spacing: root.isSplitHug ? root.splitGroupSpacing : Appearance.scaled(3)

                    Repeater {
                        model: root.useTabWrapper ? root.entries(root.effectiveMiddleLayout, true) : []
                        delegate: groupDelegate
                    }
                }
            }

            RoundCorner {
                id: centerBottomOutwardCorner
                visible: root.hasTabs && root.effectiveMiddleLayout.length > 0
                anchors.top: centerMaterialPill.bottom
                anchors.left: !root.conf.bottom ? parent.left : undefined
                anchors.right: root.conf.bottom ? parent.right : undefined
                implicitSize: Appearance.rounding.screenRounding
                color: root.materialPillBgColor
                corner: !root.conf.bottom ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.TopRight
            }

            // Non-material layout
            ColumnLayout {
                id: middleCol
                anchors.fill: parent
                visible: !root.useTabWrapper
                spacing: root.columnSpacing

                Repeater {
                    model: root.useTabWrapper ? [] : root.entries(root.effectiveMiddleLayout, false)
                    delegate: groupDelegate
                }
            }
        }

        // Bottom (the preset's right layout)
        Item {
            id: bottomItem
            scale: root.fit
            transformOrigin: !root.hasTabs ? Item.Bottom : root.conf.bottom ? Item.BottomRight : Item.BottomLeft
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.endMargin
            anchors.left: parent.left
            anchors.right: parent.right
            height: root.useTabWrapper
                ? (root.effectiveRightLayout.length > 0 ? (bottomMaterialPill.height + (root.hasTabs ? bottomTopOutwardCorner.implicitSize : 0)) : 0)
                : bottomCol.implicitHeight

            RoundCorner {
                id: bottomTopOutwardCorner
                visible: root.hasTabs && root.effectiveRightLayout.length > 0
                anchors.bottom: bottomMaterialPill.top
                anchors.left: !root.conf.bottom ? parent.left : undefined
                anchors.right: root.conf.bottom ? parent.right : undefined
                implicitSize: Appearance.rounding.screenRounding
                color: root.materialPillBgColor
                corner: !root.conf.bottom ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.BottomRight
            }

            // Material pill wrapper
            Rectangle {
                id: bottomMaterialPill
                visible: root.useTabWrapper && root.effectiveRightLayout.length > 0
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: root.effectiveRightLayout.length > 0 ? bottomMaterialCol.implicitHeight + (root.hasTabs ? Appearance.scaled(16) : Appearance.scaled(10)) : 0
                radius: root.hasTabs ? 0 : Appearance.rounding.full
                color: root.materialPillBgColor

                bottomLeftRadius: root.hasTabs ? 0 : radius
                bottomRightRadius: root.hasTabs ? 0 : radius
                topLeftRadius: (root.hasTabs && root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                topRightRadius: (root.hasTabs && !root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)

                ColumnLayout {
                    id: bottomMaterialCol
                    anchors.centerIn: parent
                    spacing: root.isSplitHug ? root.splitGroupSpacing : Appearance.scaled(3)

                    Repeater {
                        model: root.useTabWrapper ? root.entries(root.effectiveRightLayout, true) : []
                        delegate: groupDelegate
                    }
                }
            }

            // Non-material layout
            ColumnLayout {
                id: bottomCol
                anchors.fill: parent
                visible: !root.useTabWrapper
                spacing: root.columnSpacing

                Repeater {
                    model: root.useTabWrapper ? [] : root.entries(root.effectiveRightLayout, false)
                    delegate: groupDelegate
                }
            }
        }

        // caelestia4: sudo asks for no password for now: as in BarContent, above the bottom section (at the bar's end when
        // that is empty), or below the middle of a bar that has nothing else
        Loader {
            id: sudoSign
            objectName: "e4pcPasswordlessSudo"
            active: CA.PasswordlessSudo.active
            anchors.left: parent.left
            anchors.right: parent.right
            height: active ? implicitHeight : 0
            scale: root.fit
            transformOrigin: root.centerOnly ? Item.Top : Item.Bottom
            // (Where the section ends as drawn: root.fit)
            y: root.centerOnly
                ? absoluteCenter.y + absoluteCenter.height / 2 * (1 + root.fit) + Appearance.scaled(8)
                : bottomItem.y + bottomItem.height * (1 - root.fit) - sudoSign.height - (bottomItem.height > 0 ? Appearance.scaled(4) : 0)
            sourceComponent: BarGroup {
                vertical: true
                widgetName: "passwordlessSudo"
                totalCount: 1
                paintMaterialPill: root.isMaterial
                bgColor: Appearance.colors.colError
                ownColor: Appearance.colors.colError
                Loader {
                    Layout.fillWidth: true
                    sourceComponent: PasswordlessSudoSign {
                        vertical: true
                    }
                }
            }
        }

        // caelestia4: how much of the AI plans' limits is used: as in BarContent, past the sign above when both are there
        Loader {
            id: limitsSign
            objectName: "e4pcAiLimits"
            active: Config.options.ai.limits.bar && Config.options.policies.ai === 1 && CA.AiLimits.percent >= 0
            anchors.left: parent.left
            anchors.right: parent.right
            height: active ? implicitHeight : 0
            scale: root.fit
            transformOrigin: sudoSign.transformOrigin
            y: root.centerOnly
                ? sudoSign.y + (sudoSign.active ? sudoSign.height * root.fit + Appearance.scaled(8) : 0)
                : sudoSign.y + sudoSign.height * (1 - root.fit) - (sudoSign.active ? Appearance.scaled(4) : 0) - limitsSign.height
            sourceComponent: BarGroup {
                vertical: true
                widgetName: "aiLimits"
                totalCount: 1
                paintMaterialPill: root.isMaterial
                Loader {
                    Layout.fillWidth: true
                    sourceComponent: AiLimitsSign {
                        vertical: true
                    }
                }
            }
        }
    }
}
