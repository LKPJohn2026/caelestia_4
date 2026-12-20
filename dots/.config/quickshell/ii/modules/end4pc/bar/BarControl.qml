// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Bar.qml and modules/ii/frame/ScreenFrame.qml (their shared parts); caelestia4 changes: new helper: the bar windows for the drawers' focus grab, drawer toggles, and the bar's and frame's screen edges
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.end4pc
import Quickshell.Services.SystemTray
import qs.modules.caelestia.adapters as CA
import Caelestia.Config as CC

// caelestia4: what the end-4 bar, its items and its frame share with the rest of the shell. Nothing here decides
// whether the end-4 bar is up: that is End4PcState.barActive alone (plan D1). This only says, while it is up, which
// windows it has, how its buttons open Caelestia drawers, and how much of each screen
// edge the bar and its frame take. (Which screens have it hidden by Super+J is End4PcState.barHiddenScreens.)
Singleton {
    id: root

    readonly property var bar: Config.options.end4pc.bar

    // ---- the bar's windows, one per screen, for the drawers window's HyprlandFocusGrab (ShellState's note above
    // toggleInShortcutMode): with the bar window in the grab, a click on a bar button reaches the button while a
    // drawer is open, instead of clearing the grab (closing the drawer) and then opening it again.
    property list<QtObject> windows: []
    function register(win: QtObject): void {
        for (let i = 0; i < root.windows.length; i++) {
            if (root.windows[i] === win)
                return;
        }
        const next = [];
        for (let i = 0; i < root.windows.length; i++)
            next.push(root.windows[i]);
        next.push(win);
        root.windows = next;
    }
    function unregister(win: QtObject): void {
        const next = [];
        for (let i = 0; i < root.windows.length; i++) {
            if (root.windows[i] !== win)
                next.push(root.windows[i]);
        }
        root.windows = next;
    }
    // The bar window on that screen as a list (empty when it has none): ContentWindow's grab takes
    // `[root].concat(BarControl.windowsFor(screen))`.
    function windowsFor(screen: var): var {
        const out = [];
        for (let i = 0; i < root.windows.length; i++) {
            if (root.windows[i]?.screen === screen)
                out.push(root.windows[i]);
        }
        return out;
    }

    // ---- drawers from bar buttons (critique E1): through ShellState's shortcut-mode calls, so the stale pointer
    // position in the drawers window neither closes the drawer at once nor keeps it open. Like Shortcuts.qml, nothing
    // opens over a fullscreen window on that screen (closing still works).
    function screenHasFullscreen(screen: var): bool {
        return CA.Hypr.hasFullscreenWindow(CA.Hypr.monitorFor(screen));
    }
    function drawerOpen(screen: var, drawer: string): bool {
        return screen ? CA.ShellState.forScreen(screen)[drawer] === true : false;
    }
    // Like the sidebar shortcut (Shortcuts.qml): a sidebar the owner turned off is never opened (its drawer would not
    // show, but the open flag would stay set)
    function drawerAllowed(drawer: string): bool {
        return drawer !== "sidebar" || (CC.GlobalConfig.sidebar?.enabled ?? true);
    }
    function toggleDrawer(screen: var, drawer: string): bool {
        if (!screen)
            return false;
        if (!root.drawerOpen(screen, drawer) && (root.screenHasFullscreen(screen) || !root.drawerAllowed(drawer)))
            return false;
        return CA.ShellState.toggleInShortcutMode(screen, drawer);
    }
    function openDrawer(screen: var, drawer: string, open: bool): bool {
        if (!screen || (open && (root.screenHasFullscreen(screen) || !root.drawerAllowed(drawer))))
            return false;
        return CA.ShellState.openInShortcutMode(screen, drawer, open);
    }

    // ---- the screen edges (fork Bar.qml exclusive zone and ScreenFrame.qml visibility, in one place)

    readonly property int cornerStyle: root.bar.cornerStyle
    // Where the bar sits. The vertical bar is not ported (PR8): this bar loads only when end4pc.bar.vertical is false,
    // but the frame keeps the fork's rule so it is right once it is.
    readonly property string barEdge: root.bar.vertical ? (root.bar.bottom ? "right" : "left") : (root.bar.bottom ? "bottom" : "top")
    // The fork reads the raw layouts here (not the tray-filtered ones BarContent draws)
    readonly property bool centerOnly: (root.bar.layouts.leftLayout?.length ?? 0) === 0
        && (root.bar.layouts.rightLayout?.length ?? 0) === 0

    // The fork's ScreenFrame.frameVisibleFor: with Hug (0) the bar's own background stands for the frame on its edge
    function frameVisibleFor(side: string): bool {
        if (!root.bar.showFrame)
            return false;
        if (root.cornerStyle === 0 && side === root.barEdge)
            return root.centerOnly || !root.bar.showBackground;
        return true;
    }

    // Center-only as the bar window decides it for its exclusive zone (BarContent.centerOnly): the drawn layouts, so
    // an empty tray on the left or right does not count as an item (the raw centerOnly above would then reserve the
    // full bar height while the bar reserves only the frame). BarContent drops ids outside its map too, but the
    // importer and End4PcState.supportedItems keep those out of the layouts already.
    readonly property bool trayHasItems: SystemTray.items.values.length > 0
    function drawsAny(list: var): bool {
        const n = list?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (End4PcState.listHas(End4PcState.supportedItems, list[i]) && (list[i] !== "sysTray" || root.trayHasItems))
                return true;
        }
        return false;
    }
    readonly property bool drawnCenterOnly: !root.drawsAny(root.bar.layouts.leftLayout)
        && !root.drawsAny(root.bar.layouts.rightLayout)

    // The fork's normal bar exclusive zone (Bar.qml normalExclusiveZone plus the M3 Hug / Panel / Split Hug 4 px)
    readonly property real barZone: {
        if (root.drawnCenterOnly && root.bar.centerOnlyReserveFrame)
            return root.bar.frameThickness;
        let zone = End4PcAppearance.baseBarHeight
            + (root.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut : 0)
            + (root.cornerStyle === 2 ? -6 : 0);
        if (root.cornerStyle === 4 || root.cornerStyle === 5 || root.cornerStyle === 6)
            zone += 4;
        return zone;
    }

    // What the bar and its frame take on each edge, for End4PcState.barReserved* (critique E2: the drawers, their input
    // regions and the desktop widgets sit past it). An auto-hiding bar takes nothing (it slides over the drawers'
    // room only while the pointer is on it), and neither does one Super+J hid on every screen (End4PcState.everyBarHidden:
    // the edges are one value for all screens, so with only some screens hidden the bar's room stays reserved; the
    // single-monitor case is exact). M3 (3) floats 5 px off its edge. The frame is counted only while it is
    // on (end4pc.bar.showFrame), on every edge it draws.
    function reservedFor(side: string): real {
        let px = root.frameVisibleFor(side) ? root.bar.frameThickness : 0;
        if (side === root.barEdge && !root.bar.vertical && !root.bar.autoHide.enable && !End4PcState.everyBarHidden)
            px += Math.max(0, root.barZone) + (root.cornerStyle === 3 ? 5 : 0);
        return Math.round(px);
    }
}
