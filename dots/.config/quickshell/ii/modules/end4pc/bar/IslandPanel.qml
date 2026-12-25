// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/mediaControls/MediaControls.qml; caelestia4 changes: the window of the island's expanded panel (IslandMorph, holding IslandPanelContent), one per Caelestia screen, over the bar, made while End4PcState.islandExpandedOn(that screen) and until its shape has shrunk back into the pill, placed by the island's pill, no IPC or shortcuts of its own (KeybindBridge owns mediaControls*), closed by a click outside through end-4's GlobalFocusGrab, on the bar's layer, the sidebar request kept per window, dropped when a preset moves the bar
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.end4pc
import qs.modules.caelestia.adapters as CA

// caelestia4: the window the dynamic island grows in (End4PcState.islandExpandedScreens: Super+M, the mediaControls
// IPC, a click on the pill, the bar's media item). Made by both end-4 bars (bar/Bar.qml and verticalBar/VerticalBar.qml
// each hold one of these scopes), so it exists only while an end-4 bar is loaded, and a window per screen only while
// that screen's panel is open or on its way back into the pill.
// - Where: over the bar, around the pill and the card it becomes, with clear room for the overshoot and the shadow. It
//   is placed and sized once, when it is made; only what is drawn in it moves (IslandMorph.qml).
// - Closing: a click outside, as the fork's media card (end-4's GlobalFocusGrab: the bar windows are in the grab as
//   persistent ones, so the rest of the bar stays usable), a click where the pill was, Super+M again, a session action:
//   the shape shrinks back into the pill. The lock, a fullscreen window, Super+J on that screen, the end-4 bar or the
//   monitor going, another screen size or bar edge: gone at once (End4PcState.dropIsland).
//   The window takes no keyboard focus, like the bar it lies on; that is what keeps the bar windows in the grab.
// - Layer: the bar's (Top, or Overlay while a special workspace is over a fullscreen window), made after it, so it is
//   over the bar and a fullscreen window covers both.
Scope {
    id: root

    readonly property var conf: Config.options.end4pc.bar
    // Over a bottom bar the panel grows up from it; under a top bar, and beside a vertical bar, down from the top
    readonly property bool atBottom: !root.conf.vertical && root.conf.bottom
    onAtBottomChanged: End4PcState.dropIslands()

    readonly property real cardWidth: Appearance.sizes.mediaControlsWidth - Appearance.sizes.elevationMargin * 2
    // The content is under 500 px high (IslandPanelContent); some more for a larger font
    readonly property real cardMaxHeight: Appearance.scaled(560)
    // Around the shape: the overshoot (IslandMorph's motion.max: 3 % of the card) and the shadow
    readonly property real room: 24
    // The least the card keeps from the screen's sides
    readonly property real edgeGap: 4
    // A surface at most this much wider than the card gets the card at its centre: kept to the pill's side it would leave
    // a stub of bar on one side and none on the other
    readonly property real centreSlack: 240

    // A logical length that is a whole number of device pixels at this scale (Hyprland's scales are in 1/120 steps). The
    // window starts at a multiple of it, so its picture of the pill falls on the same pixels as the bar's
    function pixelStep(scale: real): int {
        let a = Math.max(1, Math.round(scale * 120));
        let b = 120;
        while (b > 0)
            [a, b] = [b, a % b];
        return 120 / a;
    }
    // The window and both ends of the shape. pill: on the screen, or null with none to start from (a vertical bar);
    // barSpan: how far the bar's window reaches from the screen's bottom (a bottom bar; its pixels start there);
    // surface: the painted bar surface around the pill on the screen (DynamicIsland.surfaceOnScreen), or null, and the
    // radius of its corners on the bar's outer edge
    function placement(pill: var, screenWidth: real, screenHeight: real, scale: real, barSpan: real, surface: var, surfaceRadius: real): var {
        const step = root.pixelStep(scale);
        const gap = Appearance.sizes.hyprlandGapsOut;
        const seedHeight = 24;
        const seed = pill ?? Qt.rect((screenWidth - 96) / 2, root.atBottom
            ? screenHeight - End4PcState.reservedBottom - gap - seedHeight : End4PcState.reservedTop + gap, 96, seedHeight);
        const bound = pill && surface?.width > 0 ? surface : null;
        // Over the pill's middle, kept over the surface: inside it when there is room, else at its middle. Then on the
        // screen (and no wider than it)
        const cardWidth = Math.min(root.cardWidth, screenWidth - root.edgeGap * 2);
        let x = seed.x + (seed.width - cardWidth) / 2;
        if (bound) {
            const slack = bound.width - cardWidth;
            x = slack < root.centreSlack ? bound.x + slack / 2 : Math.max(bound.x, Math.min(x, bound.x + slack));
        }
        const cardX = Math.max(root.edgeGap, Math.min(x, screenWidth - cardWidth - root.edgeGap));
        const left = Math.max(0, Math.floor((Math.min(cardX, seed.x) - root.room) / step) * step);
        const right = Math.min(screenWidth, Math.ceil(Math.max(cardX + cardWidth, seed.x + seed.width) + root.room));
        // The surface's outer edge (else the pill's), flush with it: no strip of bar above the card. Unless an
        // auto-hiding bar has it off the screen
        const outer = bound ?? seed;
        const outerEdge = root.atBottom ? outer.y + outer.height : outer.y;
        const edge = root.atBottom ? (outerEdge <= screenHeight ? outerEdge : screenHeight - root.edgeGap)
            : (outerEdge >= 0 ? outerEdge : root.edgeGap);
        // The card's corners on that edge: square on a surface that is square there (it touches the screen), else the
        // card's own. Not the surface's radius: a round surface hardly wider than the card fades out under it
        // (BarContent.islandSurfaceBare) and leaves the card standing free, with corners of two sizes; a wider one
        // stays, and the card's corners lie on it unseen
        const edgeRadius = bound && !(surfaceRadius > 0) ? 0 : Appearance.rounding.large;
        const free = (root.atBottom ? edge : screenHeight - edge) - root.edgeGap;
        const maxHeight = Math.min(root.cardMaxHeight, free);
        const reach = (root.atBottom ? screenHeight - edge : edge) + maxHeight + root.room;
        const high = Math.min(screenHeight, root.atBottom ? barSpan + Math.ceil(Math.max(0, reach - barSpan) / step) * step : Math.ceil(reach));
        const winY = root.atBottom ? screenHeight - high : 0;
        return {
            winX: left,
            winY: winY,
            winWidth: right - left,
            winHeight: high,
            seed: Qt.rect(seed.x - left, seed.y - winY, seed.width, seed.height),
            cardX: cardX - left,
            cardWidth: cardWidth,
            edgeY: edge - winY,
            maxHeight: maxHeight,
            atBottom: root.atBottom,
            edgeRadius: edgeRadius
        };
    }

    // The bell: Caelestia's sidebar, once this window is off the screen. The sidebar is open under a focus grab of its
    // own, and Hyprland ends a grab when the window under the pointer goes: opened any earlier, it closed with the panel.
    // Each window keeps its own request (panelWindow.sidebarAsked) and hands it here only as it goes, so another
    // screen's panel opening or going neither drops it nor sends it early
    property var sidebarScreens: []
    Timer {
        id: sidebarTimer
        interval: 50
        onTriggered: {
            const screens = root.sidebarScreens;
            root.sidebarScreens = [];
            for (const screen of screens) {
                if (screen && !GlobalStates.screenLocked)
                    BarControl.toggleDrawer(screen, "sidebar");
            }
        }
    }

    // A preset applied on the same edge (another corner style, frame, background or layout) moves the pill and the
    // surface the open card was placed on, once, when its window was made: the card would hang where the old bar was
    // and shrink into a pill outside its window. Gone at once instead, like the other changes of the bar
    // (End4PcState.registerIsland also drops a screen whose island is rebuilt)
    readonly property string barGeometry: JSON.stringify([root.conf.cornerStyle, root.conf.showBackground, root.conf.showFrame,
        root.conf.frameThickness, root.conf.borderless, root.conf.centerOnlyReserveFrame, root.conf.autoHide.enable,
        root.conf.layouts.leftLayout, root.conf.layouts.middleLayout, root.conf.layouts.rightLayout, Appearance.fontScale])
    onBarGeometryChanged: End4PcState.dropIslands()

    Variants {
        model: CA.Screens.screens

        LazyLoader {
            id: panelLoader
            required property ShellScreen modelData
            // Open, or closing: the window lives until its shape is back in the pill (End4PcState.islandClosed)
            active: !!panelLoader.modelData && (End4PcState.islandExpandedOn(panelLoader.modelData.name)
                || End4PcState.islandClosingOn(panelLoader.modelData.name))

            component: PanelWindow {
                id: panelWindow
                screen: panelLoader.modelData
                // Kept: the monitor may be gone by the time this window is taken down
                property string screenName: ""
                readonly property bool open: End4PcState.islandExpandedOn(panelWindow.screenName)
                property var place: null
                // The bell was pressed in this panel: the sidebar opens on this screen once this window is gone
                property ShellScreen sidebarAsked: null

                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "quickshell:islandPanel"
                // The bar's own rule (Bar.qml): it goes to Overlay while a special workspace is open over a fullscreen
                // window on this monitor, and a panel left on Top would be under it, its pill handed over and unseen
                readonly property var monitorData: {
                    const mons = HyprlandData.monitors;
                    const name = panelLoader.modelData?.name ?? "";
                    for (let i = 0; i < (mons?.length ?? 0); i++) {
                        if (mons[i].name === name)
                            return mons[i];
                    }
                    return null;
                }
                readonly property bool barOnOverlay: (HyprlandData.workspaceById[panelWindow.monitorData?.activeWorkspace?.id]?.hasfullscreen ?? false)
                    && (panelWindow.monitorData?.specialWorkspace?.name ?? "") !== ""
                WlrLayershell.layer: panelWindow.barOnOverlay ? WlrLayer.Overlay : WlrLayer.Top
                color: "transparent"

                implicitWidth: panelWindow.place?.winWidth ?? 1
                implicitHeight: panelWindow.place?.winHeight ?? 1

                anchors {
                    top: !root.atBottom
                    bottom: root.atBottom
                    left: true
                }
                margins {
                    left: panelWindow.place?.winX ?? 0
                }

                // Input only on the shape as it is drawn (the clear room around it passes clicks on)
                mask: Region {
                    item: morph.shownArea
                }

                Component.onCompleted: {
                    const screen = panelLoader.modelData;
                    const island = End4PcState.islandItemOn(screen.name);
                    const pill = island?.pillOnScreen() ?? null;
                    const surface = island?.surfaceOnScreen() ?? null;
                    const bar = island?.barWindow ?? null;
                    panelWindow.place = root.placement(pill?.width > 0 ? pill : null, screen.width, screen.height,
                        bar?.devicePixelRatio ?? 1, bar && root.atBottom ? bar.height + bar.margins.bottom + BarControl.frameInset("bottom") : 0,
                        surface, island?.surfaceRadius(root.atBottom) ?? 0);
                    panelWindow.screenName = screen.name;
                    panelWindow.followGrab();
                }
                Component.onDestruction: {
                    GlobalFocusGrab.removeDismissable(panelWindow);
                    End4PcState.islandClosed(panelWindow.screenName);
                    if (panelWindow.sidebarAsked) {
                        root.sidebarScreens = root.sidebarScreens.concat([panelWindow.sidebarAsked]);
                        sidebarTimer.restart();
                    }
                }
                // In the grab only while open, and again after every opening: a dismissal empties the grab's list, and
                // this window may be reopened before it is gone
                onOpenChanged: panelWindow.followGrab()
                function followGrab(): void {
                    if (panelWindow.open) {
                        panelWindow.sidebarAsked = null; // reopened after the bell: stays with the panel
                        GlobalFocusGrab.addDismissable(panelWindow);
                    } else {
                        GlobalFocusGrab.removeDismissable(panelWindow);
                    }
                }
                Connections {
                    target: GlobalFocusGrab
                    function onDismissed() {
                        End4PcState.setIslandExpanded(panelWindow.screenName, false);
                    }
                }

                // Under a fullscreen window, or on a screen of another size than it was placed for: gone at once
                readonly property bool covered: !!panelLoader.modelData && CA.Hypr.hasFullscreenWindow(CA.Hypr.monitorFor(panelLoader.modelData))
                onCoveredChanged: {
                    if (panelWindow.covered)
                        End4PcState.dropIsland(panelWindow.screenName);
                }
                readonly property string screenSize: `${panelLoader.modelData?.width}x${panelLoader.modelData?.height}`
                onScreenSizeChanged: {
                    if (panelWindow.place !== null)
                        End4PcState.dropIsland(panelWindow.screenName);
                }

                IslandMorph {
                    id: morph
                    anchors.fill: parent
                    screenName: panelLoader.modelData?.name ?? ""
                    live: !GlobalStates.screenLocked
                    open: panelLoader.modelData ? End4PcState.islandExpandedOn(panelLoader.modelData.name) : false
                    island: End4PcState.islandItemOn(panelLoader.modelData?.name ?? "")
                    place: panelWindow.place
                    onSidebarRequested: {
                        panelWindow.sidebarAsked = panelLoader.modelData;
                        End4PcState.setIslandExpanded(panelWindow.screenName, false);
                    }
                }
            }
        }
    }
}
