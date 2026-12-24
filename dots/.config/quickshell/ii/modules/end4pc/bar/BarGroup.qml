// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/BarGroup.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, never writes config (no right-click style editor, plan D5), no glass, a hover hook for Caelestia's popouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import QtQuick
import QtQuick.Layouts

// caelestia4: the rounded group behind one bar item (pill, segment or tab, per the preset's borderless and cornerStyle).
// The preset's per-item styles (end4pc.bar.widgetStyles, cleaned by preset-import) are still read. The fork's
// right-click style editor wrote them back to config; it is not ported (plan D5), so this group never writes config,
// and a right click goes to the item itself.
Item {
    id: root
    property bool vertical: false
    property int currentIndex: 0
    property int totalCount: 0
    readonly property var conf: Config.options.end4pc.bar
    property bool isMaterial: root.conf.cornerStyle === 3 || root.conf.cornerStyle === 4
    property bool paintMaterialPill: false
    property bool paintBackground: true
    property color bgColor: Appearance.colors.colPrimaryContainer
    // caelestia4: a fill of the item's own in every style, for an item that is no layout id (PasswordlessSudoSign)
    property color ownColor: "transparent"
    property string widgetName: ""
    // Set by a "morph" tooltip (StyledPopup finds the group by this property and grows out of `box`)
    property string morphEdge: ""
    property bool morphStartFlat: false
    property bool morphEndFlat: false
    readonly property alias box: background
    readonly property alias popoutHover: popoutHover
    readonly property bool flatTL: (morphEdge === "top" || morphEdge === "left") && morphStartFlat
    readonly property bool flatTR: (morphEdge === "top" && morphEndFlat) || (morphEdge === "right" && morphStartFlat)
    readonly property bool flatBL: (morphEdge === "bottom" && morphStartFlat) || (morphEdge === "left" && morphEndFlat)
    readonly property bool flatBR: (morphEdge === "bottom" || morphEdge === "right") && morphEndFlat

    readonly property string borderlessMode: root.conf.borderless ?? "pills"
    // The preset's style for this item in the current borderless mode, or {}. A plain loop: widgetStyles is a Qt
    // sequence (list<var>).
    readonly property var style: {
        if (root.isMaterial)
            return ({});
        const styles = root.conf.widgetStyles;
        const n = styles?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const e = styles[i];
            if (e && e.mode === root.borderlessMode && e.widget === root.widgetName)
                return Object.assign({}, e);
        }
        return ({});
    }

    readonly property Item loadedWidget: gridLayout.children[0]?.item ?? null
    readonly property bool hasContentOverride: !root.isMaterial && root.style?.color !== undefined && root.style?.color !== "transparent"
    readonly property color contentColor: {
        const name = root.style?.color ?? "";
        const special = {
            surfaceContainer: "onSurface",
            onError: "error",
            onLayer0: "layer0"
        };
        const onName = special[name] ?? `on${name.charAt(0).toUpperCase()}${name.slice(1)}`;
        return root.resolveColorName(onName) ?? Appearance.colors.colOnLayer1;
    }

    Binding {
        target: root.loadedWidget && "contentColor" in root.loadedWidget ? root.loadedWidget : null
        property: "contentColor"
        value: root.contentColor
        when: root.hasContentOverride
    }

    Binding {
        target: root.loadedWidget && "contentColorOverridden" in root.loadedWidget ? root.loadedWidget : null
        property: "contentColorOverridden"
        value: true
        when: root.hasContentOverride
    }

    function resolveColorName(name: var): var {
        if (name === undefined || name === null || name === "")
            return undefined;
        if (name === "transparent")
            return "transparent";
        return Appearance.colors[`col${name.charAt(0).toUpperCase()}${name.slice(1)}`] ?? undefined;
    }

    readonly property color resolvedGroupColor: {
        const name = root.conf.groupColor ?? "";
        const key = `col${name.charAt(0).toUpperCase()}${name.slice(1)}`;
        return Appearance.colors[key] ?? Appearance.colors.colLayer1;
    }

    readonly property real currentRadius: background.topLeftRadius
    readonly property real currentBorderWidth: background.border.width

    property real padding: root.style?.padding !== undefined ? Appearance.scaled(root.style.padding) : ((root.isMaterial && !root.paintMaterialPill) ? 0 : Appearance.scaled(5))

    readonly property bool isSegmented: root.conf.borderless === "segmented"
    readonly property bool isPanel: root.conf.cornerStyle === 5
    readonly property real panelRadius: Appearance.rounding.unsharpenmore + 4

    readonly property real fullRadius: root.isPanel ? root.panelRadius : height / 2
    readonly property real midRadius: root.isPanel
        ? root.panelRadius
        : root.isSegmented
            ? 0
            : (root.conf.cornerStyle === 2 ? Appearance.rounding.unsharpenmore + 2 : Appearance.rounding.unsharpenmore)

    property real startRadius: {
        if (totalCount <= 1)
            return fullRadius;
        if (currentIndex === 0)
            return fullRadius;
        return midRadius;
    }
    property real endRadius: {
        if (totalCount <= 1)
            return fullRadius;
        if (currentIndex === totalCount - 1)
            return fullRadius;
        return midRadius;
    }

    implicitWidth: vertical && root.isMaterial ? End4PcAppearance.baseVerticalBarWidth - Appearance.scaled(6) : (gridLayout.implicitWidth + padding * 2)
    implicitHeight: vertical ? (gridLayout.implicitHeight + padding * 2) : End4PcAppearance.baseBarHeight

    default property alias items: gridLayout.children

    Rectangle {
        id: background
        anchors {
            fill: parent
            topMargin: root.vertical ? 0 : Appearance.scaled(4)
            bottomMargin: root.vertical ? 0 : Appearance.scaled(4)
            leftMargin: root.vertical ? Appearance.scaled(4) : 0
            rightMargin: root.vertical ? Appearance.scaled(4) : 0
        }
        color: root.morphEdge !== ""
            ? End4PcAppearance.colUiPopupBackground
            : !root.paintBackground
            ? "transparent"
            : root.ownColor.a > 0
            ? root.ownColor
            : root.resolveColorName(root.style?.color) !== undefined
                ? root.resolveColorName(root.style?.color)
            : (root.isMaterial && !root.paintMaterialPill)
                ? "transparent"
                : (root.isMaterial && root.paintMaterialPill)
                    ? root.bgColor
                    : (root.conf.borderless === "transparent"
                        ? "transparent"
                        : root.conf.cornerStyle === 2 || (root.conf.borderless === "segmented" && !root.conf.showBackground)
                            ? End4PcAppearance.colUiBackground
                            : root.resolvedGroupColor)

        border.width: root.morphEdge !== "" ? 0 : root.style?.borderWidth ?? (root.paintBackground && root.isSegmented && !root.isMaterial ? 1 : 0)
        border.color: root.resolveColorName(root.style?.borderColor) ?? Appearance.colors.colLayer0Border

        topLeftRadius: root.flatTL ? 0 : root.style?.radius ?? ((root.isMaterial && root.paintMaterialPill) ? root.fullRadius : (root.conf.borderless === "separated" ? root.fullRadius : root.startRadius))
        bottomLeftRadius: root.flatBL ? 0 : root.style?.radius ?? ((root.isMaterial && root.paintMaterialPill) ? root.fullRadius : (root.conf.borderless === "separated" ? root.fullRadius : root.vertical ? root.endRadius : root.startRadius))
        topRightRadius: root.flatTR ? 0 : root.style?.radius ?? ((root.isMaterial && root.paintMaterialPill) ? root.fullRadius : (root.conf.borderless === "separated" ? root.fullRadius : root.vertical ? root.startRadius : root.endRadius))
        bottomRightRadius: root.flatBR ? 0 : root.style?.radius ?? ((root.isMaterial && root.paintMaterialPill) ? root.fullRadius : (root.conf.borderless === "separated" ? root.fullRadius : root.endRadius))

        Behavior on color {
            enabled: root.morphEdge === ""
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }

    GridLayout {
        id: gridLayout
        columns: root.vertical ? 1 : -1
        anchors.centerIn: parent
        columnSpacing: 0
        rowSpacing: 0
    }

    // caelestia4: hovering the item opens Caelestia's popout for it, where it has one (PopoutControl). Here, on the
    // group, so both bars get it from one place and the whole pill counts, not only the item inside its padding
    CaelestiaPopoutHover {
        id: popoutHover
        widgetName: root.widgetName
        widget: root.loadedWidget
        anchorItem: background
    }
}
