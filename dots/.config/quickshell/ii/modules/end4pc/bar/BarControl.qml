// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Bar.qml and modules/ii/frame/ScreenFrame.qml (their shared parts); caelestia4 changes: new helper: the bar item map, the bar windows for the drawers' focus grab, drawer toggles, and the bar's and frame's screen edges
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
// file each layout id loads (for the horizontal and the vertical bar), which windows it has, how its buttons open
// Caelestia drawers, and how much of each screen edge the bar and its frame take. (Which screens have it hidden by Super+J is End4PcState.barHiddenScreens.)
Singleton {
    id: root

    readonly property var bar: Config.options.end4pc.bar

    // ---- the only files a layout id can load (plan D4), for the horizontal bar (BarContent) and the vertical bar
    // (VerticalBarContent) alike: both draw the same ids, an item laying itself out vertically when it is told to
    // (verticalItems below), so there is no second id list. id -> file in this folder (Qt.resolvedUrl resolves against
    // this file). Must stay equal to preset-import's SUPPORTED_ITEMS and End4PcState.supportedItems (a test pins the
    // three).
    readonly property var itemFiles: ({
        "activeWindow": "ActiveWindow.qml",
        "avatar": "Avatar.qml",
        "batteryIndicator": "BatteryIndicator.qml",
        "bluetooth": "Bluetooth.qml",
        "clockWidget": "ClockWidget.qml",
        "divisor": "Divisor.qml",
        "docktoPanel": "DocktoPanel.qml",
        "dynamicIsland": "DynamicIsland.qml",
        "hyprlandXkbIndicator": "HyprlandXkbIndicator.qml",
        "launcherButton": "LauncherButton.qml",
        "leftSidebarButton": "LeftSidebarButton.qml",
        "media": "Media.qml",
        "networkSpeed": "NetworkSpeed.qml",
        "powerButton": "PowerButton.qml",
        "resources": "Resources.qml",
        "sysTray": "SysTray.qml",
        "systemIcons": "SystemIcons.qml",
        "updatesCount": "UpdatesCount.qml",
        "utilButtons": "UtilButtons.qml",
        "visualizer": "Visualizer.qml",
        "weatherBar": "WeatherBar.qml",
        "workspaces": "Workspaces.qml"
    })

    // The ids whose item has a `vertical` property (its own, or clockWidget's and resources' from BarWidgetSwitcher /
    // BarWidgetSwitcherArea): every one today, as in the fork, which set it on any item that had one. The vertical bar
    // passes vertical: true to each of these when it makes the item (an initial property, so the item never lays
    // itself out horizontally first: Workspaces' grids warn when it flips). A test pins this list to the items that
    // declare or inherit `property bool vertical`.
    readonly property list<string> verticalItems: ["activeWindow", "avatar", "batteryIndicator", "bluetooth",
        "clockWidget", "divisor", "docktoPanel", "hyprlandXkbIndicator", "launcherButton", "leftSidebarButton", "media",
        "networkSpeed", "powerButton", "resources", "sysTray", "systemIcons", "updatesCount", "utilButtons", "visualizer",
        "weatherBar", "workspaces"]

    function hasItem(name: var): bool {
        return typeof name === "string" && Object.prototype.hasOwnProperty.call(root.itemFiles, name);
    }

    // Ids that belong in one place only: the island sits in the middle of a horizontal bar, nowhere else (the fork's
    // bar settings allow nothing else, and the island draws nothing in a vertical bar). preset-import already keeps it
    // out of the left and right layouts and out of a vertical bar's (MIDDLE_ONLY_ITEMS); this is the shell's re-check of
    // a stale or hand-edited config.json, for both bars. Not in verticalItems: the vertical bar never makes it.
    readonly property list<string> middleOnlyItems: ["dynamicIsland"]
    // Whether a bar draws this id in this section ("leftLayout", "middleLayout" or "rightLayout"). Both bar contents
    // filter their layouts through this; an id outside the map stays hasItem's (warned about by getWidgetUrl).
    function allowedIn(name: var, section: string, verticalBar: bool): bool {
        if (!root.hasItem(name))
            return false;
        if (End4PcState.listHas(root.middleOnlyItems, name))
            return section === "middleLayout" && !verticalBar;
        return true;
    }

    // Ids already warned about, so a binding that re-runs does not repeat the warning
    property var warnedIds: ({})
    function getWidgetUrl(name: var): string {
        if (!root.hasItem(name)) {
            const key = String(name);
            if (!root.warnedIds[key]) {
                root.warnedIds[key] = true;
                console.warn(`end4pc bar: skipping unknown layout id "${key}"`);
            }
            return "";
        }
        return Qt.resolvedUrl(root.itemFiles[name]);
    }
    // The initial properties the vertical bar gives an item it makes (an id outside the map gets none, and no URL)
    function verticalProps(name: var): var {
        return End4PcState.listHas(root.verticalItems, name) ? ({
                vertical: true
            }) : ({});
    }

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
    // Where the bar sits: a vertical bar on the left, or with `bottom` on the right (the fork's reading of the key);
    // a horizontal one at the top or bottom
    readonly property string barEdge: root.bar.vertical ? (root.bar.bottom ? "right" : "left") : (root.bar.bottom ? "bottom" : "top")
    // M3 (3), M3 Hug (4) and Split Hug (6) wrap each section in a pill: the vertical bar then never counts as
    // center-only (the fork's VerticalBarContent.useTabWrapper)
    readonly property bool useTabWrapper: root.cornerStyle === 3 || root.cornerStyle === 4 || root.cornerStyle === 6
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
    // full bar height while the bar reserves only the frame). The same filter as the bar contents (allowedIn): an id
    // outside the map, or the island outside a horizontal bar's middle, draws nothing and does not count either.
    readonly property bool trayHasItems: SystemTray.items.values.length > 0
    function drawsAny(list: var, section: string): bool {
        const n = list?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (root.allowedIn(list[i], section, root.bar.vertical) && (list[i] !== "sysTray" || root.trayHasItems))
                return true;
        }
        return false;
    }
    readonly property bool drawnCenterOnly: (!root.bar.vertical || !root.useTabWrapper)
        && !root.drawsAny(root.bar.layouts.leftLayout, "leftLayout")
        && !root.drawsAny(root.bar.layouts.rightLayout, "rightLayout")

    // The fork's normal bar exclusive zone: Bar.qml's normalExclusiveZone plus the M3 Hug / Panel / Split Hug 4 px, or
    // for a vertical bar VerticalBar.qml's (its width, plus the gap Float (1) and M3 (3) leave inside the window)
    readonly property real barZone: {
        if (root.drawnCenterOnly && root.bar.centerOnlyReserveFrame)
            return root.bar.frameThickness;
        // Float's and M3's gap are both hyprlandGapsOut (the fork's `hyprlandGapsOut || 5`), the one constant
        // VerticalBar.qml's zone and edge gap read too, so the drawers' reserved edge and the window's zone stay equal
        if (root.bar.vertical)
            return End4PcAppearance.baseVerticalBarWidth
                + (root.cornerStyle === 1 || root.cornerStyle === 3 ? End4PcAppearance.hyprlandGapsOut : 0);
        let zone = End4PcAppearance.baseBarHeight
            + (root.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut : 0)
            + (root.cornerStyle === 2 ? -6 : 0);
        if (root.cornerStyle === 4 || root.cornerStyle === 5 || root.cornerStyle === 6)
            zone += 4;
        return zone;
    }

    // How far the frame pushes the bar's window in from an edge: the frame reserves its strip (drawers/Exclusions.qml, mapped
    // before the bar), and the bar's window has a zone of its own, so Hyprland places it inside that strip. Whoever turns a
    // place in the bar into one on the screen (the island's panel, a window that ignores the zones) adds this.
    function frameInset(side: string): real {
        return root.frameVisibleFor(side) ? root.bar.frameThickness : 0;
    }

    // What the bar and its frame take on each edge, for End4PcState.barReserved* (critique E2: the drawers, their input
    // regions and the desktop widgets sit past it). An auto-hiding bar takes nothing (it slides over the drawers'
    // room only while the pointer is on it), and neither does one Super+J hid on every screen (End4PcState.everyBarHidden:
    // the edges are one value for all screens, so with only some screens hidden the bar's room stays reserved; the
    // single-monitor case is exact). A horizontal M3 (3) bar floats 5 px off its edge (a window margin); the vertical
    // one keeps its gap inside the window, already in barZone. The frame is counted only while it is on
    // (end4pc.bar.showFrame), on every edge it draws.
    function reservedFor(side: string): real {
        let px = root.frameInset(side);
        if (side === root.barEdge && !root.bar.autoHide.enable && !End4PcState.everyBarHidden)
            px += Math.max(0, root.barZone) + (root.cornerStyle === 3 && !root.bar.vertical ? 5 : 0);
        return Math.round(px);
    }
}
