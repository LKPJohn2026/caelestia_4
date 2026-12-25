// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/BarContent.qml; caelestia4 changes: items only from BarControl's fixed id-to-file map (plan D4), reads end4pc.bar and End4PcAppearance, no glass, one delegate for the three sections, the dynamic island added to the middle when the preset lacks it, told which painted surface it sits on, items under its open card fade out and take no input, and that surface too once it is empty, the island's side widgets carry the hover hook for Caelestia's popouts
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA

// caelestia4: the bar's three sections (left, middle, right), each a row of BarGroups holding the preset's items.
// - Layout ids come from the preset (Config.options.end4pc.bar.layouts) and name files, so they are checked twice
//   (plan D4): preset-import lets through only its SUPPORTED_ITEMS, and here only an id in BarControl.itemFiles is ever
//   turned into a URL (the vertical bar goes through the same map, with the same ids). Any other id (a stale or
//   hand-edited config.json) is skipped with a warning: no layout id can load an arbitrary file. itemFiles must stay
//   equal to preset-import's SUPPORTED_ITEMS and End4PcState.supportedItems (a test pins the three).
// - The fork's glass (WindowGlass, glass tabs and flares) is not ported; every surface paints its own colour.
// - The fork repeated one Loader delegate six times (three sections, with and without the M3 pill wrapper); here one
//   delegate takes a prepared entry list (id, count, visualizer mirroring) for any section.
// - The fork's preset-only dynamicIsland.leftWidgets/rightWidgets lists are not keys here; the island's side widgets
//   (leftWidget/rightWidget) go through the same map.
Item {
    id: root
    implicitHeight: End4PcAppearance.barHeight
    width: parent.width

    readonly property var conf: Config.options.end4pc.bar

    // ---- layout ids to files: only through BarControl's itemFiles map (plan D4), shared with the vertical bar
    function hasItem(name: var): bool {
        return BarControl.hasItem(name);
    }
    function getWidgetUrl(name: var): string {
        return BarControl.getWidgetUrl(name);
    }

    readonly property bool isMaterial: root.conf.cornerStyle === 3 || root.conf.cornerStyle === 4
    readonly property bool isMaterialHug: root.conf.cornerStyle === 4
    readonly property bool isSplitHug: root.conf.cornerStyle === 6
    readonly property bool hasTabs: root.isMaterialHug || root.isSplitHug
    readonly property bool useTabWrapper: root.isMaterial || root.isSplitHug
    readonly property real splitGroupSpacing: root.conf.borderless === "transparent" ? -Appearance.scaled(7) : root.conf.borderless === "segmented" ? -1 : 2
    readonly property real rowSpacing: root.conf.borderless === "transparent" ? -Appearance.scaled(7)
        : (root.conf.borderless === "segmented" && root.isPanel) ? 3
        : root.conf.borderless === "segmented" ? -1
        : root.isPanel ? 4 : 2
    readonly property color materialPillBgColor: (root.conf.followFrameColor && root.conf.frameColor)
        ? Appearance.getColorFromName(root.conf.frameColor)
        : End4PcAppearance.colUiBackground
    readonly property color frameFill: root.conf.followFrameColor
        ? Appearance.getColorFromName(root.conf.frameColor)
        : End4PcAppearance.colUiBackground
    readonly property real centerPillX: centerPill.x
    readonly property real centerPillWidth: centerPill.width
    readonly property bool isPanel: root.conf.cornerStyle === 5
    readonly property real sideMargin: root.hasTabs ? 0
        : (root.useTabWrapper ? End4PcAppearance.gapsOut : (root.conf.cornerStyle === 1 || root.conf.cornerStyle === 5 ? Appearance.scaled(4) : Appearance.scaled(8)))
    // The island's side widgets come with the island (End4PcState.dynamicIslandEnabled: on every horizontal end-4 bar,
    // added to the middle when the preset lacks it), and only while its id is in BarControl's map (turning the island
    // off again is that one entry)
    readonly property bool diEnabled: End4PcState.dynamicIslandEnabled && root.hasItem("dynamicIsland")

    readonly property bool trayHasItems: SystemTray.items.values.length > 0

    // A layout (a Qt sequence, list<string>) to a plain JS array of the ids this bar draws: known ids only, and no
    // tray while it is empty. Plain loops, no Array methods on the Qt sequence.
    // The island only in the middle (BarControl.allowedIn): elsewhere it is skipped without a warning.
    function filterLayout(layout: var, section: string): var {
        const out = [];
        const n = layout?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const name = layout[i];
            if (!root.hasItem(name)) {
                root.getWidgetUrl(name); // warns once
                continue;
            }
            if (!BarControl.allowedIn(name, section, false))
                continue;
            if (name === "sysTray" && !root.trayHasItems)
                continue;
            out.push(name);
        }
        return out;
    }

    readonly property var effectiveLeftLayout: filterLayout(root.conf.layouts.leftLayout, "leftLayout")
    // The island goes into the drawn middle when the preset's layout lacks it (End4PcState.withIsland: at the centre
    // index, nothing replaced, the preset file untouched), so every end-4 preset has it
    readonly property var effectiveMiddleLayout: root.diEnabled
        ? End4PcState.withIsland(filterLayout(root.conf.layouts.middleLayout, "middleLayout"))
        : filterLayout(root.conf.layouts.middleLayout, "middleLayout")
    readonly property var effectiveRightLayout: filterLayout(root.conf.layouts.rightLayout, "rightLayout")

    // One entry per item of a section, for the shared delegate: its id, the section's count (for the group's end
    // radii) and whether it is a mirrored visualizer (every second visualizer in a section is mirrored, as in the fork)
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

    function shouldPaintMaterialPill(name: string): bool {
        if (!root.isMaterial)
            return false;
        switch (name) {
        case "workspaces":
        case "divisor":
        case "powerButton":
        case "docktoPanel":
        case "leftSidebarButton":
        case "activeWindow":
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

    // caelestia4: a larger text size makes the bar's items longer, and a full bar on a narrow screen would then have its
    // side sections run into the middle one. The three are drawn smaller together when that happens, by as much as it
    // takes and never below their size at 100 %
    readonly property real islandSideWidth: Math.max(diLeftWidget.width, diRightWidget.width)
    readonly property real fit: root.fitFor(Math.max(leftSection.width, rightSection.width + sudoSign.width + limitsSign.width)
        + absoluteCenter.width / 2 + (root.islandSideWidth > 0 ? root.islandSideWidth + Appearance.scaled(8) : 0), contentContainer.width / 2 - root.sideMargin) // (the margin keeps its size)
    function fitFor(length: real, room: real): real {
        return Appearance.fontScale > 1 && length > room && room > 0 ? Math.max(1 / Appearance.fontScale, room / length) : 1;
    }

    property var screen: root.QsWindow?.window?.screen ?? null

    // ---- the island's open card over this bar (End4PcState.islandCovers, bar/IslandMorph.qml)
    // The painted surface the island sits on, which the card grows out of: the centre pill of a centre-only bar, the
    // Material centre group, else the bar's own background while it paints one. None: the card starts from the pill
    // The Material wrapper first: on a centre-only bar of styles 3, 4 and 6 centerPill is there too, but clear, and as
    // wide as a middle row that is empty then (the items are in the wrapper)
    readonly property Item islandSurface: (root.useTabWrapper && centerMaterialPill.visible) ? centerMaterialPill
        : (centerPill.visible && centerPill.color.a > 0) ? centerPill
        : barBackground.color.a > 0 ? barBackground : null
    // What the card covers of this bar, in this window's coordinates, or null
    readonly property var islandCover: End4PcState.islandCoverOn(root.screen?.name ?? "")
    // An item the card overlaps at all fades out whole: half a button or a sliver of a group past the card's round
    // corner reads as a mistake. It is turned off too (`enabled`), as opacity 0 still takes clicks: the part of it
    // outside the card, or all of it while the shape is still small, would fire unseen. Not followed while the card is
    // open (the bar's layout does not move under it), only looked up when the cover comes and goes
    function underIsland(item: Item, cover: var): bool {
        if (!cover || !item || item.width <= 0)
            return false;
        const at = item.mapToItem(null, 0, 0);
        return at.x < cover.x1 && item.mapToItem(null, item.width, 0).x > cover.x0; // as drawn (fit)
    }
    // Every item on the island's surface has gone under the card: the surface goes with them. Left behind empty, its two
    // ends stood out beside the card's top as dark ears, and the card read as a T of two shapes. It stays while anything
    // on it does (a bar across the screen), and comes back with the items, from the same cover
    readonly property bool islandSurfaceBare: root.bareUnder(root.islandSurface, root.islandCover)
    function bareUnder(surface: Item, cover: var): bool {
        if (!surface || !cover)
            return false;
        // The side widgets lie on the whole bar's background only: beside the centre pill, not on it
        const onBar = surface === barBackground;
        if (onBar && (root.staysBeside(diLeftWidget, cover) || root.staysBeside(diRightWidget, cover) || root.staysBeside(sudoSign, cover) || root.staysBeside(limitsSign, cover)))
            return false;
        const rows = onBar ? [leftRow, middleRow, rightRow] : surface === centerPill ? [middleRow] : [centerMaterialRow];
        for (const row of rows) {
            for (let i = 0; i < row.children.length; i++) {
                // The island's own group is not looked at: its pill is the card now, wherever on the bar it was
                const item = row.children[i];
                if (item.modelData?.name !== "dynamicIsland" && root.staysBeside(item, cover))
                    return false;
            }
        }
        return true;
    }
    function staysBeside(item: Item, cover: var): bool {
        return item.visible && item.width > 0 && !root.underIsland(item, cover);
    }
    function surfaceOpacity(surface: Item): real {
        return root.islandSurfaceBare && surface === root.islandSurface ? 0 : 1;
    }
    // For the screen corners Bar.qml draws under this background: they are part of it
    readonly property real backgroundOpacity: barBackground.opacity
    // Out with the card's growth and back with its shrinking (about their length), from wherever it is on a turn
    component IslandFade: NumberAnimation {
        duration: End4PcAppearance.ms(200)
        easing.type: Easing.OutCubic
    }
    property real useShortenedForm: (End4PcAppearance.barHellaShortenScreenWidthThreshold >= screen?.width) ? 2 : (End4PcAppearance.barShortenScreenWidthThreshold >= screen?.width) ? 1 : 0

    // The one delegate of every section: a BarGroup around the item's Loader. modelData is an entries() entry.
    Component {
        id: groupDelegate
        BarGroup {
            id: group
            required property var modelData
            required property int index
            Layout.fillHeight: true
            currentIndex: group.index
            widgetName: group.modelData.name
            totalCount: group.modelData.total
            paintBackground: group.modelData.name !== "dynamicIsland"
            paintMaterialPill: group.modelData.material && root.shouldPaintMaterialPill(group.modelData.name)
            bgColor: group.modelData.material ? root.getMaterialPillColor(group.modelData.name) : Appearance.colors.colPrimaryContainer
            // The island itself hands its pill to the card (DynamicIsland.handedOver), everything else under it fades
            opacity: group.modelData.name !== "dynamicIsland" && root.underIsland(group, root.islandCover) ? 0 : 1
            enabled: group.modelData.name === "dynamicIsland" || !root.underIsland(group, root.islandCover)
            Behavior on opacity {
                IslandFade {}
            }
            Loader {
                Layout.fillHeight: true
                source: root.getWidgetUrl(group.modelData.name)
                // Only the visualizer: Qt Quick Controls (the bar's buttons) have a read-only `mirrored` of their own.
                // The island is told which surface it sits on, for its card to grow out of
                onLoaded: {
                    if (item && group.modelData.name === "visualizer")
                        item.mirrored = group.modelData.mirrored;
                    if (item && group.modelData.name === "dynamicIsland")
                        item.barSurface = Qt.binding(() => root.islandSurface);
                }
            }
        }
    }

    Rectangle {
        id: barBackground
        opacity: root.surfaceOpacity(barBackground)
        Behavior on opacity {
            IslandFade {}
        }
        anchors.fill: parent
        anchors.margins: root.conf.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut : 0
        color: (!root.centerOnly && root.conf.showBackground && root.conf.cornerStyle !== 2 && !root.useTabWrapper)
            ? root.frameFill : "transparent"
        radius: root.conf.cornerStyle === 1 ? Appearance.rounding.windowRounding : 0
        border.width: (!root.centerOnly && root.conf.cornerStyle === 1) ? 1 : 0
        border.color: root.conf.cornerStyle === 1 && !root.conf.showBackground ? "transparent" : ColorUtils.transparentize(Appearance.colors.colLayer0Border, 0.8)
    }

    // center-only: no left or right items, the middle is drawn as one pill hanging off the edge
    readonly property bool centerOnly: root.effectiveLeftLayout.length === 0
        && root.effectiveRightLayout.length === 0

    Binding {
        target: End4PcState
        property: "barCenterOnly"
        value: root.centerOnly
        restoreMode: Binding.RestoreBindingOrValue
    }

    RoundCorner {
        id: leftPillCorner
        opacity: centerPill.opacity
        visible: root.centerOnly && root.conf.showBackground && root.conf.cornerStyle === 0
        x: root.centerPillX - implicitSize
        implicitSize: Appearance.rounding.screenRounding
        color: root.frameFill
        corner: root.conf.bottom ? RoundCorner.CornerEnum.BottomRight : RoundCorner.CornerEnum.TopRight
        anchors.top: root.conf.bottom ? undefined : parent.top
        anchors.bottom: root.conf.bottom ? parent.bottom : undefined
    }

    Rectangle {
        id: centerPill
        opacity: root.surfaceOpacity(centerPill)
        Behavior on opacity {
            IslandFade {}
        }
        visible: root.centerOnly && root.conf.showBackground && root.conf.cornerStyle !== 2
        anchors.verticalCenter: parent.verticalCenter
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.fit * (root.diEnabled
            ? (root.conf.cornerStyle === 1 ? middleRow.implicitWidth + Appearance.scaled(8) : middleRow.implicitWidth - Appearance.scaled(4))
            : middleRow.implicitWidth + Appearance.scaled(10))
        height: root.diEnabled ? parent.height : parent.height - (root.conf.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut * 2 : 0)
        color: root.useTabWrapper ? "transparent" : root.frameFill
        radius: root.conf.cornerStyle === 1 || root.useTabWrapper ? Appearance.rounding.windowRounding : 0
        border.width: root.conf.cornerStyle === 1 ? 1 : 0
        border.color: Appearance.colors.colLayer0Border

        bottomLeftRadius: root.conf.cornerStyle === 0 && !root.conf.bottom ? Appearance.rounding.screenRounding : radius
        bottomRightRadius: root.conf.cornerStyle === 0 && !root.conf.bottom ? Appearance.rounding.screenRounding : radius
        topLeftRadius: root.conf.cornerStyle === 0 && root.conf.bottom ? Appearance.rounding.screenRounding : radius
        topRightRadius: root.conf.cornerStyle === 0 && root.conf.bottom ? Appearance.rounding.screenRounding : radius
    }

    RoundCorner {
        id: rightPillCorner
        opacity: centerPill.opacity
        visible: root.centerOnly && root.conf.showBackground && root.conf.cornerStyle === 0
        x: root.centerPillX + root.centerPillWidth
        implicitSize: Appearance.rounding.screenRounding
        color: root.frameFill
        corner: root.conf.bottom ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.TopLeft
        anchors.top: root.conf.bottom ? undefined : parent.top
        anchors.bottom: root.conf.bottom ? parent.bottom : undefined
    }

    Item {
        id: contentContainer
        anchors.fill: barBackground

        // Left
        Item {
            id: leftSection
            scale: root.fit
            transformOrigin: !root.hasTabs ? Item.Left : root.conf.bottom ? Item.BottomLeft : Item.TopLeft
            anchors.left: parent.left
            anchors.leftMargin: root.sideMargin
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: root.useTabWrapper ? (leftMaterialPill.width + (root.hasTabs && root.effectiveLeftLayout.length > 0 ? leftRightOutwardCorner.implicitSize : 0)) : leftRow.implicitWidth

            // Material pill wrapper
            Rectangle {
                id: leftMaterialPill
                // A side group the card reaches goes whole, its background too, not only its items
                opacity: root.underIsland(leftMaterialPill, root.islandCover) ? 0 : 1
                enabled: !root.underIsland(leftMaterialPill, root.islandCover)
                Behavior on opacity {
                    IslandFade {}
                }
                visible: root.useTabWrapper && root.effectiveLeftLayout.length > 0
                anchors.left: root.hasTabs ? parent.left : undefined
                anchors.top: (root.hasTabs && !root.conf.bottom) ? parent.top : undefined
                anchors.bottom: (root.hasTabs && root.conf.bottom) ? parent.bottom : undefined
                anchors.centerIn: root.hasTabs ? undefined : parent
                width: leftMaterialRow.implicitWidth + (root.hasTabs ? Appearance.scaled(16) : Appearance.scaled(10))
                height: root.hasTabs ? parent.height : leftMaterialRow.implicitHeight
                radius: root.hasTabs ? 0 : Appearance.rounding.full
                color: root.materialPillBgColor

                topLeftRadius: root.hasTabs ? 0 : radius
                bottomLeftRadius: root.hasTabs ? 0 : radius
                topRightRadius: (root.hasTabs && root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                bottomRightRadius: (root.hasTabs && !root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)

                RowLayout {
                    id: leftMaterialRow
                    anchors.centerIn: parent
                    spacing: root.isSplitHug ? root.splitGroupSpacing : Appearance.scaled(3)

                    Repeater {
                        model: root.useTabWrapper ? root.entries(root.effectiveLeftLayout, true) : []
                        delegate: groupDelegate
                    }
                }
            }

            RoundCorner {
                id: leftRightOutwardCorner
                visible: root.hasTabs && root.effectiveLeftLayout.length > 0
                anchors.left: leftMaterialPill.right
                anchors.top: !root.conf.bottom ? parent.top : undefined
                anchors.bottom: root.conf.bottom ? parent.bottom : undefined
                implicitSize: Appearance.rounding.screenRounding
                color: root.materialPillBgColor
                corner: !root.conf.bottom ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.BottomLeft
            }

            // Non-material layout
            RowLayout {
                id: leftRow
                visible: !root.useTabWrapper
                anchors.fill: parent
                spacing: root.rowSpacing

                Repeater {
                    model: root.useTabWrapper ? [] : root.entries(root.effectiveLeftLayout, false)
                    delegate: groupDelegate
                }
            }
        }

        // Center
        Item {
            id: absoluteCenter
            scale: root.fit
            transformOrigin: !root.hasTabs ? Item.Center : root.conf.bottom ? Item.Bottom : Item.Top
            anchors.centerIn: parent
            width: root.useTabWrapper ? (centerMaterialPill.width + (root.hasTabs && root.effectiveMiddleLayout.length > 0 ? (centerLeftOutwardCorner.implicitSize + centerRightOutwardCorner.implicitSize) : 0)) : middleRow.implicitWidth
            height: parent.height

            // Dynamic island: left. The side widgets only when the preset's own middle layout has the island: a preset
            // that leaves it out was never drawn with them by the fork (its bar shows them only beside an island the
            // layout names), and the island the bar adds (End4PcState.islandAdded) must not bring items the preset
            // never showed, some of which it already has elsewhere in its bar
            Loader {
                id: diLeftWidget
                objectName: "e4pcDiLeftWidget"
                opacity: root.underIsland(diLeftWidget, root.islandCover) ? 0 : 1
                enabled: !root.underIsland(diLeftWidget, root.islandCover)
                Behavior on opacity {
                    IslandFade {}
                }
                anchors.right: absoluteCenter.left
                anchors.rightMargin: Appearance.scaled(8)
                anchors.verticalCenter: absoluteCenter.verticalCenter
                active: root.diEnabled && !End4PcState.islandAdded && root.conf.dynamicIsland.leftWidget !== "none" && root.hasItem(root.conf.dynamicIsland.leftWidget)
                source: active ? root.getWidgetUrl(root.conf.dynamicIsland.leftWidget) : ""
                // Not in a BarGroup, so it carries the hover hook for Caelestia's popouts itself
                CaelestiaPopoutHover {
                    widgetName: root.conf.dynamicIsland.leftWidget
                    widget: diLeftWidget.item
                }
            }

            // Dynamic island: right (the same rule as the left one)
            Loader {
                id: diRightWidget
                objectName: "e4pcDiRightWidget"
                opacity: root.underIsland(diRightWidget, root.islandCover) ? 0 : 1
                enabled: !root.underIsland(diRightWidget, root.islandCover)
                Behavior on opacity {
                    IslandFade {}
                }
                anchors.left: absoluteCenter.right
                anchors.leftMargin: Appearance.scaled(8)
                anchors.verticalCenter: absoluteCenter.verticalCenter
                active: root.diEnabled && !End4PcState.islandAdded && root.conf.dynamicIsland.rightWidget !== "none" && root.hasItem(root.conf.dynamicIsland.rightWidget)
                source: active ? root.getWidgetUrl(root.conf.dynamicIsland.rightWidget) : ""
                // Not in a BarGroup, so it carries the hover hook for Caelestia's popouts itself
                CaelestiaPopoutHover {
                    widgetName: root.conf.dynamicIsland.rightWidget
                    widget: diRightWidget.item
                }
            }

            RoundCorner {
                id: centerLeftOutwardCorner
                opacity: centerMaterialPill.opacity
                visible: root.hasTabs && root.effectiveMiddleLayout.length > 0
                anchors.right: centerMaterialPill.left
                anchors.top: !root.conf.bottom ? parent.top : undefined
                anchors.bottom: root.conf.bottom ? parent.bottom : undefined
                implicitSize: Appearance.rounding.screenRounding
                color: root.materialPillBgColor
                corner: !root.conf.bottom ? RoundCorner.CornerEnum.TopRight : RoundCorner.CornerEnum.BottomRight
            }

            // Material pill wrapper
            Rectangle {
                id: centerMaterialPill
                // The island's group is in here: back in full before the shape hands the pill over (200 ms, against the
                // 220 of the closing), so the pill comes back at once and whole
                opacity: root.surfaceOpacity(centerMaterialPill)
                Behavior on opacity {
                    IslandFade {}
                }
                visible: root.useTabWrapper && root.effectiveMiddleLayout.length > 0
                anchors.centerIn: parent
                width: centerMaterialRow.implicitWidth + (root.hasTabs ? Appearance.scaled(16) : Appearance.scaled(10))
                height: root.hasTabs ? parent.height : centerMaterialRow.implicitHeight
                radius: root.hasTabs ? 0 : Appearance.rounding.full
                color: root.materialPillBgColor

                topLeftRadius: (root.hasTabs && root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                topRightRadius: (root.hasTabs && root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                bottomLeftRadius: (root.hasTabs && !root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                bottomRightRadius: (root.hasTabs && !root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)

                RowLayout {
                    id: centerMaterialRow
                    anchors.centerIn: parent
                    spacing: root.isSplitHug ? root.splitGroupSpacing : Appearance.scaled(3)

                    Repeater {
                        model: root.useTabWrapper ? root.entries(root.effectiveMiddleLayout, true) : []
                        delegate: groupDelegate
                    }
                }
            }

            RoundCorner {
                id: centerRightOutwardCorner
                opacity: centerMaterialPill.opacity
                visible: root.hasTabs && root.effectiveMiddleLayout.length > 0
                anchors.left: centerMaterialPill.right
                anchors.top: !root.conf.bottom ? parent.top : undefined
                anchors.bottom: root.conf.bottom ? parent.bottom : undefined
                implicitSize: Appearance.rounding.screenRounding
                color: root.materialPillBgColor
                corner: !root.conf.bottom ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.BottomLeft
            }

            // Non-material layout
            RowLayout {
                id: middleRow
                visible: !root.useTabWrapper
                anchors.fill: parent
                spacing: root.rowSpacing

                Repeater {
                    model: root.useTabWrapper ? [] : root.entries(root.effectiveMiddleLayout, false)
                    delegate: groupDelegate
                }
            }
        }

        // Right
        Item {
            id: rightSection
            scale: root.fit
            transformOrigin: !root.hasTabs ? Item.Right : root.conf.bottom ? Item.BottomRight : Item.TopRight
            anchors.right: parent.right
            anchors.rightMargin: root.sideMargin
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: root.useTabWrapper ? (rightMaterialPill.width + (root.hasTabs && root.effectiveRightLayout.length > 0 ? rightLeftOutwardCorner.implicitSize : 0)) : rightRow.implicitWidth

            RoundCorner {
                id: rightLeftOutwardCorner
                visible: root.hasTabs && root.effectiveRightLayout.length > 0
                anchors.right: rightMaterialPill.left
                anchors.top: !root.conf.bottom ? parent.top : undefined
                anchors.bottom: root.conf.bottom ? parent.bottom : undefined
                implicitSize: Appearance.rounding.screenRounding
                color: root.materialPillBgColor
                corner: !root.conf.bottom ? RoundCorner.CornerEnum.TopRight : RoundCorner.CornerEnum.BottomRight
            }

            // Material pill wrapper
            Rectangle {
                id: rightMaterialPill
                // A side group the card reaches goes whole, its background too, not only its items
                opacity: root.underIsland(rightMaterialPill, root.islandCover) ? 0 : 1
                enabled: !root.underIsland(rightMaterialPill, root.islandCover)
                Behavior on opacity {
                    IslandFade {}
                }
                visible: root.useTabWrapper && root.effectiveRightLayout.length > 0
                anchors.right: root.hasTabs ? parent.right : undefined
                anchors.top: (root.hasTabs && !root.conf.bottom) ? parent.top : undefined
                anchors.bottom: (root.hasTabs && root.conf.bottom) ? parent.bottom : undefined
                anchors.centerIn: root.hasTabs ? undefined : parent
                width: rightMaterialRow.implicitWidth + (root.hasTabs ? Appearance.scaled(16) : Appearance.scaled(10))
                height: root.hasTabs ? parent.height : rightMaterialRow.implicitHeight
                radius: root.hasTabs ? 0 : Appearance.rounding.full
                color: root.materialPillBgColor

                topRightRadius: root.hasTabs ? 0 : radius
                bottomRightRadius: root.hasTabs ? 0 : radius
                topLeftRadius: (root.hasTabs && root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)
                bottomLeftRadius: (root.hasTabs && !root.conf.bottom) ? Appearance.rounding.screenRounding : (root.hasTabs ? 0 : radius)

                RowLayout {
                    id: rightMaterialRow
                    anchors.centerIn: parent
                    spacing: root.isSplitHug ? root.splitGroupSpacing : Appearance.scaled(3)

                    Repeater {
                        model: root.useTabWrapper ? root.entries(root.effectiveRightLayout, true) : []
                        delegate: groupDelegate
                    }
                }
            }

            // Non-material layout
            RowLayout {
                id: rightRow
                visible: !root.useTabWrapper
                anchors.fill: parent
                spacing: root.rowSpacing

                Repeater {
                    model: root.useTabWrapper ? [] : root.entries(root.effectiveRightLayout, false)
                    delegate: groupDelegate
                }
            }
        }

        // caelestia4: sudo asks for no password for now: Caelestia's red icon, which must be seen on this bar too, whatever
        // the preset's layouts hold. So it is no layout id: beside the right section (at the bar's end when that is
        // empty), or beside the middle of a bar that has nothing else. Its own item, so none of the preset's is made again
        // when it comes or goes
        Loader {
            id: sudoSign
            objectName: "e4pcPasswordlessSudo"
            readonly property bool besideIsland: diRightWidget.active && diRightWidget.width > 0
            active: CA.PasswordlessSudo.active
            opacity: root.underIsland(sudoSign, root.islandCover) ? 0 : 1
            enabled: !root.underIsland(sudoSign, root.islandCover)
            Behavior on opacity {
                IslandFade {}
            }
            width: active ? implicitWidth : 0
            height: root.useTabWrapper ? implicitHeight : parent.height
            scale: root.fit
            transformOrigin: root.centerOnly ? Item.Left : Item.Right
            anchors.verticalCenter: parent.verticalCenter
            // (Where the section ends as drawn: root.fit)
            x: root.centerOnly
                ? absoluteCenter.x + absoluteCenter.width / 2 * (1 + root.fit) + (sudoSign.besideIsland ? (diRightWidget.width + Appearance.scaled(8)) * root.fit : 0) + Appearance.scaled(8)
                : rightSection.x + rightSection.width * (1 - root.fit) - sudoSign.width - (rightSection.width > 0 ? Appearance.scaled(4) : 0)
            sourceComponent: BarGroup {
                widgetName: "passwordlessSudo"
                totalCount: 1
                paintMaterialPill: root.isMaterial
                bgColor: Appearance.colors.colError
                ownColor: Appearance.colors.colError
                Loader {
                    Layout.fillHeight: true
                    sourceComponent: PasswordlessSudoSign {}
                }
            }
        }

        // caelestia4: how much of the AI plans' limits is used (Nexus, off by default): placed as the sign above, past it
        // when both are there. The adapter is named last: with the setting off it isn't even made
        Loader {
            id: limitsSign
            objectName: "e4pcAiLimits"
            active: Config.options.ai.limits.bar && Config.options.policies.ai === 1 && CA.AiLimits.percent >= 0
            opacity: root.underIsland(limitsSign, root.islandCover) ? 0 : 1
            enabled: !root.underIsland(limitsSign, root.islandCover)
            Behavior on opacity {
                IslandFade {}
            }
            width: active ? implicitWidth : 0
            height: root.useTabWrapper ? implicitHeight : parent.height
            scale: root.fit
            transformOrigin: sudoSign.transformOrigin
            anchors.verticalCenter: parent.verticalCenter
            // (sudoSign has its place also while it isn't there, and no width then)
            x: root.centerOnly
                ? sudoSign.x + (sudoSign.active ? sudoSign.width * root.fit + Appearance.scaled(8) : 0)
                : sudoSign.x + sudoSign.width * (1 - root.fit) - (sudoSign.active ? Appearance.scaled(4) : 0) - limitsSign.width
            sourceComponent: BarGroup {
                widgetName: "aiLimits"
                totalCount: 1
                paintMaterialPill: root.isMaterial
                Loader {
                    Layout.fillHeight: true
                    sourceComponent: AiLimitsSign {}
                }
            }
        }
    }
}
