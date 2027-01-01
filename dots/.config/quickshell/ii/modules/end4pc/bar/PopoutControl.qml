// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Bar.qml (the place of its items' hover popups); caelestia4 changes: new helper: hovering a bar button opens Caelestia's bar popout for it, in Caelestia's drawers window
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.modules.common
import qs.modules.end4pc
import qs.modules.caelestia.adapters as CA
import qs.modules.caelestia.bar.popouts as CP

// caelestia4: Caelestia's bar popouts on the end-4 bar (the owner's request, 2026-12-21). While a preset's end-4 bar is
// up, hovering one of its buttons opens the popout Caelestia's own bar has for that thing, in Caelestia's shape and
// with its animation, growing out of the end-4 bar's edge. A click keeps doing what it did. The parts:
//  - BarPressWatch.qml: tells this file that a bar window was pressed, and where; it takes nothing from the press.
//  - CaelestiaPopoutHover.qml: one hover hook per bar item (BarGroup, and the island's two side widgets). It takes no
//    press, asks here which popout the pointer is over, and opens or lets go of it.
//  - this file: which item maps to which popout, where the bar really ends on the screen, and the end-4 side's own
//    reasons to refuse or close: the owner's switch, the bar going, hiding or changing edge, the island's panel, the
//    lock.
//  - modules/caelestia/drawers/BarPopoutDriver.qml, reached through CA.ShellState.showBarPopout / hideBarPopout: one
//    per screen, it draws the popout and keeps the hover rules (who holds it, the hand-off between the two windows,
//    the Wi-Fi password step). The Caelestia side reads nothing of the end-4 bar: everything it needs is in the request.
// The island and a popout are never open on one screen together: no popout opens while the island's panel is open or
// still shrinking, and an opening island shuts the popout at once. The tray's menus are end-4's alone (the owner's choice,
// 2026-12-31: one menu an icon, by a click), so the tray maps to no popout, and a popout and a tray menu exclude each
// other the same way (openTray). The app list's menu (DocktoPanel.qml, the dock's menu) is end-4's too and goes by the
// same rule.
Singleton {
    id: root

    // The owner's switch (Nexus > Panels > Preset bar). Off: no hook is live, nothing is asked of Caelestia, and every
    // end-4 tooltip shows as before
    readonly property bool wanted: Config.options.caelestia.presetBarPopouts
    // A bar is really up to hover: not in the gap of a switch between the two bars or between the two end-4 bars
    readonly property bool active: root.wanted && End4PcState.barActive && !End4PcState.orientationHeld
    readonly property string edge: BarControl.barEdge

    // ---- which item opens which popout. The values are names of Caelestia's popouts (CP.PopoutNames: a test pins
    // every name here and in the items' own answers to that list). An item whose parts differ answers for itself with
    // caelestiaPopoutAt(x, y) -> { name, anchor } or null, in its own coordinates (partItems). passwordlessSudo and
    // aiLimits are no layout ids: the bars place those items themselves (PasswordlessSudoSign.qml, AiLimitsSign.qml).
    readonly property var itemPopouts: ({
            "activeWindow": "activewindow",
            "aiLimits": "ailimits",
            "batteryIndicator": "battery",
            "bluetooth": "bluetooth",
            "hyprlandXkbIndicator": "kblayout",
            "networkSpeed": "network",
            "passwordlessSudo": "passwordlesssudo",
            "updatesCount": "updates"
        })
    readonly property list<string> partItems: ["systemIcons", "utilButtons"]

    function maps(widgetName: string): bool {
        return Object.prototype.hasOwnProperty.call(root.itemPopouts, widgetName) || End4PcState.listHas(root.partItems, widgetName);
    }

    // What is under (x, y) of `host` (the hook's item): { name, anchor } or null. `box` is what a whole-item popout is
    // centred on (the group's painted pill), the item itself when there is none
    function resolve(widgetName: string, widget: Item, host: Item, x: real, y: real, box: Item): var {
        // An item that is not shown or takes no room at all opens nothing (the battery item on a desktop, bluetooth
        // with no adapter). One with a width but no height of its own does count: the keyboard layout code is like
        // that in a horizontal bar (and the other way round in a vertical one), and the hook is on its whole group
        if (!widget || !host || !widget.visible || (widget.width <= 0 && widget.height <= 0))
            return null;
        if (End4PcState.listHas(root.partItems, widgetName)) {
            if (typeof widget.caelestiaPopoutAt !== "function")
                return null;
            const at = host.mapToItem(widget, x, y);
            const hit = widget.caelestiaPopoutAt(at.x, at.y);
            return hit && hit.name && hit.anchor ? hit : null;
        }
        const name = root.itemPopouts[widgetName] ?? "";
        return name && root.filled(name) ? {
            name: name,
            anchor: box ?? widget
        } : null;
    }

    // Caelestia's window popout is about the focused window and has no width without one, but the end-4 title is still
    // there to hover (it says "Desktop", or names a window that is not focused; right after the shell starts, Hyprland
    // has not said yet which one is). An empty popout would still be held: an auto-hiding bar would stay out for it, and
    // one that was open would shrink away sideways instead of closing. So the title opens nothing then
    property bool hasWindow: !!CA.Hypr.activeToplevel
    function filled(name: string): bool {
        return name !== "activewindow" || root.hasWindow;
    }

    // ---- the bar item that has a menu of its own open, else null; it says so itself: the tray (SysTray.qml) with an
    // icon's menu or its overflow popup, or the app list (DocktoPanel.qml) with an app's menu. A popout of another item
    // makes way for it, and none opens beside it (show). It has barPressed(window, x, y), and for the focus grab
    // (BarPressWatch.qml) menuWindows, what it has open, and closeOpen(). (The name is from when only the tray did this.)
    property Item openTray: null
    onOpenTrayChanged: {
        if (root.openTray)
            root.closeOn(root.openTray.QsWindow?.window?.screen ?? null);
    }

    // ---- the hooks' names: each makes one up for itself, and Caelestia's driver lets only the holder let go
    property int made: 0
    function newOwner(): string {
        root.made += 1;
        return `e4pc-hover-${root.made}`;
    }
    function ownerOn(screen: var): string {
        return screen ? CA.ShellState.barPopoutOwner(screen) : "";
    }
    // For an auto-hiding bar: it stays shown while a popout it opened, or a menu of its tray or its app list, is up
    // (the pointer is on that then, off the bar)
    function openOn(screen: var): bool {
        return root.ownerOn(screen) !== "" || (!!screen && root.openTray?.QsWindow?.window?.screen === screen);
    }

    // ---- where the popout starts
    // Where the bar's window is on its screen: anchored to an edge, inside the preset's screen frame, which pushes it
    // in (BarControl.frameInset), plus its own margin (M3 floats 5 px off the edge). The island places its panel by
    // the same rule (DynamicIsland.windowOrigin)
    function windowOrigin(win: var, screenWidth: real, screenHeight: real): point {
        return Qt.point(win.anchors.left ? BarControl.frameInset("left") + win.margins.left
                : screenWidth - win.width - win.margins.right - BarControl.frameInset("right"),
            win.anchors.top ? BarControl.frameInset("top") + win.margins.top
                : screenHeight - win.height - win.margins.bottom - BarControl.frameInset("bottom"));
    }
    // The popout is a card of its own (Caelestia's frame, which its popouts grow out of, is gone with the Caelestia
    // bar): it hangs `gap` px off the painted bar, clearly apart and not a hairline, and keeps `sideMargin` px from
    // the screen's other edges, as the bar's own popups do
    readonly property real gap: 6
    readonly property real sideMargin: 10
    // From the bar's screen edge to where the popout starts: the frame, the window's margin, and what the window says
    // of itself: `gap` past the bar as painted (popoutEdge), and never inside its input area (popoutReach). Both are of
    // the revealed bar, not a nominal thickness, so an auto-hiding bar (which reserves nothing) and a floating one come
    // out right too
    function barEnd(win: var): real {
        return BarControl.frameInset(root.edge) + (win.margins[root.edge] ?? 0)
            + Math.max((win.popoutEdge ?? 0) + root.gap, win.popoutReach ?? 0);
    }
    // A dock that keeps its room on the bar's own edge (pinned, or shown for lack of a window) sits right past the bar,
    // where the popout would start, and both take clicks: the popout starts past the dock then, as the drawers and the
    // windows do. 0: no such dock. (A dock is never at the top)
    readonly property real dockEnd: {
        if (!End4PcState.dockActive)
            return 0;
        if (root.edge === "bottom")
            return End4PcState.dockReservedBottom > 0 ? End4PcState.reservedBottom : 0;
        if (root.edge === "left")
            return End4PcState.dockReservedLeft > 0 ? End4PcState.reservedLeft : 0;
        if (root.edge === "right")
            return End4PcState.dockReservedRight > 0 ? End4PcState.reservedRight : 0;
        return 0;
    }
    function edgeStart(win: var): real {
        return Math.max(root.barEnd(win), root.dockEnd > 0 ? root.dockEnd + root.gap : 0);
    }
    // The pointer has that dock to cross on its way to the popout: this much longer before it counts as gone (ms per px)
    readonly property real slackPerPx: 4

    // owner: the hook's name. anchor: the bar item (or part) the popout is centred on. False: not opened (the hook may
    // ask again); nothing changed then
    function show(owner: string, name: string, anchor: Item): bool {
        if (!root.active || !owner || !anchor)
            return false;
        const win = anchor.QsWindow?.window ?? null;
        const screen = win?.screen ?? null;
        if (!win?.anchors || !screen)
            return false;
        const screenName = screen.name ?? "";
        if (GlobalStates.screenLocked || End4PcState.isBarHidden(screenName))
            return false;
        if (End4PcState.islandExpandedOn(screenName) || End4PcState.islandClosingOn(screenName))
            return false;
        if (root.openTray?.QsWindow?.window === win)
            return false;
        const from = root.windowOrigin(win, screen.width, screen.height);
        const at = anchor.mapToItem(null, anchor.width / 2, anchor.height / 2);
        return CA.ShellState.showBarPopout(screen, {
            owner: owner,
            name: name,
            edge: root.edge,
            start: root.edgeStart(win),
            center: root.edge === "top" || root.edge === "bottom" ? from.x + at.x : from.y + at.y,
            margin: root.sideMargin,
            slack: Math.round((root.edgeStart(win) - root.barEnd(win)) * root.slackPerPx)
        });
    }
    // The pointer left the hook's button: the popout closes after Caelestia's hand-off, unless the pointer is on it
    function leave(owner: string, screen: var): void {
        if (owner && screen)
            CA.ShellState.hideBarPopout(screen, owner, "soft");
    }
    // The hook is gone (its item was rebuilt, its bar or its monitor went): what it held closes now
    function drop(owner: string, screen: var): void {
        if (owner && screen)
            CA.ShellState.hideBarPopout(screen, owner, "now");
    }
    // The bar was pressed, on a button or beside one (BarPressWatch): the click outside that ends a popout no hover and
    // no timer closes (the Wi-Fi password step). An ordinary one stays: the hover decides. And the one that ends what
    // the tray or the app list has open: `at` is where, in the bar's window
    function pressed(screen: var, win: var, at: point): void {
        if (screen)
            CA.ShellState.hideBarPopout(screen, "", "press");
        if (root.openTray)
            root.openTray.barPressed(win, at.x, at.y);
    }
    // Whether what a hook opened can still be there: its bar item (gone, or no longer shown) and the
    // popout of that name (empty with the last window). Read in a binding, so a change under a resting pointer is seen
    function stands(name: string, anchor: Item): bool {
        return !!anchor && anchor.visible && root.filled(name) && CP.PopoutNames.has(name);
    }
    // Whoever holds it: a click opened something else on the bar (a tray menu, the tray's overflow popup, an app's menu)
    function closeOn(screen: var): void {
        if (screen)
            CA.ShellState.hideBarPopout(screen, "", "now");
    }

    // ---- the end-4 side's reasons to close, on every screen or on the named ones. "now" closes with the popout's
    // animation, on the edge it opened from; "snap" at once
    function closeAll(how: string): void {
        const screens = CA.Screens.screens;
        for (let i = 0; i < (screens?.length ?? 0); i++)
            CA.ShellState.hideBarPopout(screens[i], "", how);
    }
    function closeWhere(test: var, how: string): void {
        const screens = CA.Screens.screens;
        for (let i = 0; i < (screens?.length ?? 0); i++) {
            if (test(screens[i]?.name ?? ""))
                CA.ShellState.hideBarPopout(screens[i], "", how);
        }
    }
    // The switch going off, the end-4 bar going (a preset with the Caelestia bar, presets off), the turn to the other
    // end-4 bar
    onActiveChanged: {
        if (!root.active)
            root.closeAll("now");
    }
    // Any change of edge, also top to bottom and left to right, where the same bar stays loaded
    onEdgeChanged: root.closeAll("now")
    Connections {
        target: End4PcState
        function onIslandExpandedScreensChanged() {
            root.closeWhere(name => End4PcState.islandExpandedOn(name), "snap");
        }
        function onBarHiddenScreensChanged() {
            root.closeWhere(name => End4PcState.isBarHidden(name), "now");
        }
    }
    // Both locks: the shell's own sets screenLocked, Hyprlock only notes when it was started (LockScreen.qml)
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked)
                root.closeAll("snap");
        }
        function onHyprlockAtChanged() {
            root.closeAll("snap");
        }
    }
}
