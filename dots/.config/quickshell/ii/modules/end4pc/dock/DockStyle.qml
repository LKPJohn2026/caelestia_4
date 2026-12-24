// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/DockStyle.qml; caelestia4 changes: reads end4pc.dock and end4pc.bar, position limited to bottom/left/right, previews only when showPreviews is set, no glass or OLED mode
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.services

// caelestia4: the sizes, margins and colours the end-4 dock and its widgets (modules/end4pc/widgets Dock*, DragApps)
// share. Everything comes from the applied preset's copy (Config.options.end4pc.dock and, for the frame colour,
// end4pc.bar; plan D2), never from the owner's own dock or bar blocks.
Singleton {
    id: root

    readonly property var dock: Config.options.end4pc.dock
    readonly property var bar: Config.options.end4pc.bar

    // The edge the dock is on. Written by Dock.qml once the bar has settled (the fork's order: the dock window is made
    // after the bar's, so Hyprland stacks its exclusive zone outside the bar's). Anything that is not one of the three
    // edges a dock can take (a hand-edited config) counts as the bottom: the importer already refuses "top" (critique D2).
    property string position: root.edgeOf(root.dock.position)
    function edgeOf(value: var): string {
        return value === "left" || value === "right" ? value : "bottom";
    }
    readonly property bool vertical: position !== "bottom"

    function mTop(inner, outer, alongStart) {
        return vertical ? (alongStart ?? 0) : inner;
    }

    function mBottom(inner, outer, alongEnd) {
        return vertical ? (alongEnd ?? 0) : outer;
    }

    function mLeft(inner, outer, alongStart) {
        return vertical ? (position === "left" ? outer : inner) : (alongStart ?? 0);
    }

    function mRight(inner, outer, alongEnd) {
        return vertical ? (position === "left" ? inner : outer) : (alongEnd ?? 0);
    }

    // True when hovering this app's button may open the window preview popup (the screencopy views). Only when the
    // preset turns previews on (end4pc.dock.showPreviews: true, never assumed; critique F4) and the app has a window.
    // The preview popup itself (DragApps) opens only on hover, so nothing is captured while the pointer is elsewhere.
    function previewsFor(app) {
        return WM.compositor === "hyprland"
            && root.dock.showPreviews === true
            && (app?.toplevels?.length ?? 0) > 0;
    }

    readonly property color backgroundColor: (hug && root.dock.followFrameColor && root.bar.showFrame)
        ? Appearance.getColorFromName(root.bar.frameColor)
        : Appearance.getColorFromName(root.dock.backgroundColor)

    // Shared look for the dock's popups (tooltips and window previews), so they read as part of the dock. Popups get no
    // compositor blur, so the colour is made opaque, and a border keeps the edge visible over dark windows. (The fork's
    // OLED black is left out: this shell has only the themed mode, End4PcAppearance.uiBackground.)
    readonly property color popupColor: End4PcAppearance.uiBackground === "oled"
        ? "#000000"
        : ColorUtils.applyAlpha(backgroundColor, 1)
    readonly property color popupBorderColor: Appearance.colors.colLayer0Border
    // Theme text colour when the popup is as light/dark as the theme, inverse otherwise.
    readonly property color popupTextColor: ColorUtils.isDark(popupColor) === Appearance.m3colors.darkmode
        ? Appearance.colors.colOnLayer0
        : Appearance.m3colors.m3inverseOnSurface
    readonly property color popupSubtextColor: ColorUtils.transparentize(popupTextColor, 0.35)

    // Edge of the dock popups that faces the dock, along the screen edge the dock is on; popups open in this
    // direction, away from that edge.
    readonly property int popupAwayEdge: position === "left" ? Edges.Right
        : position === "right" ? Edges.Left
        : Edges.Top
    // Space between the dock background and its popups (tooltip, preview card).
    readonly property real popupGap: 6
    // Where popups start, in dock-window coordinates. The dock background sits one elevation margin inside the
    // window's inner edge (room for its shadow). Side docks: x of the popup's near edge.
    function popupSideEdge(windowWidth) {
        return position === "left"
            ? windowWidth - Appearance.sizes.elevationMargin + popupGap
            : Appearance.sizes.elevationMargin - popupGap;
    }
    // Bottom dock: y of the popup's bottom edge. With magnification the icons grow into the space above the dock, so
    // popups stay above the window.
    readonly property real popupBottomEdge: magnifying ? 0 : Appearance.sizes.elevationMargin - popupGap

    readonly property real padding: 5
    readonly property real spacing: 3
    readonly property real backgroundPadding: 5
    readonly property real buttonSize: iconSize + 13
    readonly property real buttonSpacing: 1
    readonly property real defaultIconSize: 33
    readonly property real iconSize: root.dock.iconSize
    readonly property real iconSpacing: root.dock.iconSpacing
    readonly property real buttonBase: iconSize + 17
    readonly property real iconInset: padding + 8
    readonly property real appsButtonInnerInset: padding + 10
    readonly property real appsButtonOuterInset: padding + 7
    readonly property real pinButtonSize: 35
    readonly property real pinnedInnerMargin: 2
    readonly property real mediaInnerMargin: 12
    readonly property real mediaOuterMargin: 8
    readonly property real pinInnerMargin: 3
    readonly property real buttonInnerMargin: Appearance.sizes.elevationMargin - Appearance.sizes.hyprlandGapsOut
    readonly property bool hug: root.dock.style === "hug"
    readonly property bool magnifying: position === "bottom" && root.dock.magnify
    readonly property real magnification: Math.max(1, Math.min(2.2, root.dock.magnification ?? 1.2))
    readonly property real headroom: magnifying ? Math.ceil((magnification - 1) * (iconSize + 14)) + 6 : 0
    // caelestia4: the dock keeps the preset's icon size whatever the text size is (Appearance.fontScale). Only its media
    // card has text: a larger one makes the card longer (mediaLength), and the dock thicker where its two lines need it
    readonly property real band: (root.dock.height ?? 70) + (iconSize - defaultIconSize)
    readonly property real mediaBand: !vertical && root.dock.showMedia && Appearance.fontScale > 1
        ? Appearance.scaled(37) + mediaInnerMargin + mediaOuterMargin + Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin : 0
    readonly property real thickness: Math.max(band, mediaBand) + Appearance.sizes.elevationMargin + Appearance.sizes.hyprlandGapsOut
    readonly property real activeSpacing: -4
    readonly property real mediaLength: Appearance.scaled(240)
    readonly property real dotWidth: 10
    readonly property real dotHeight: 4
    readonly property real dotSpacing: 3
    readonly property real dotsGap: 2
    readonly property real dotsSideGap: 5
    readonly property real windowGap: Appearance.sizes.hyprlandGapsOut
    readonly property real separatorInnerMargin: Appearance.sizes.elevationMargin + padding + Appearance.rounding.normal - 4
    readonly property real separatorOuterMargin: Appearance.sizes.hyprlandGapsOut + padding + Appearance.rounding.normal
    readonly property real separatorInset: Appearance.sizes.elevationMargin + padding + Appearance.rounding.normal
    // The pinned dock's exclusive zone, and what Dock.qml reports to End4PcState.dockReserved* for its edge (pinned, or
    // unpinned and shown for lack of a focused window)
    readonly property real zone: thickness - Appearance.sizes.elevationMargin - (hug ? Appearance.sizes.hyprlandGapsOut : 0) + windowGap
}
