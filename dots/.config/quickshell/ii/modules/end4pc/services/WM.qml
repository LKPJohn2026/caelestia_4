// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/WM.qml and services/HyprlandBackend.qml; caelestia4 changes: Hyprland only (the Niri backend and compositor detection dropped), the backend folded in, dispatch arguments checked
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.services

// caelestia4: the fork's window-manager facade for its bar and dock. This shell runs on Hyprland only (uwsm session), so
// there is one backend and `compositor` is a constant: the fork's `WM.compositor === "hyprland"` branches stay as they
// are and its Niri branches are dead code. Window and workspace data come from this shell's HyprlandData.
Singleton {
    id: root

    readonly property string compositor: "hyprland"

    property var windowList: []
    property var workspaces: []
    property var workspaceById: ({})
    property var activeWorkspace: null
    property var monitors: []
    readonly property var focusedMonitor: Hyprland.focusedMonitor

    // The ids end up inside a Hyprland Lua dispatch string, so only plain values get through: a window address is
    // hex ("0x..."), a workspace id an integer. Anything else is dropped instead of being spliced into Lua.
    function validAddress(id: var): bool {
        return typeof id === "string" && /^0x[0-9a-fA-F]+$/.test(id);
    }
    function validWorkspace(id: var): bool {
        return Number.isInteger(Number(id));
    }

    function switchWorkspaceRelative(direction: string): void {
        Hyprland.dispatch(`hl.dsp.focus({workspace = "r${direction === "next" ? "+1" : "-1"}"})`);
    }
    function focusWindow(id: var): void {
        if (root.validAddress(id))
            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${id}" })`);
    }
    function closeWindow(id: var): void {
        if (root.validAddress(id))
            Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${id}" })`);
    }
    function switchWorkspace(id: var): void {
        if (root.validWorkspace(id))
            Hyprland.dispatch(`hl.dsp.focus({ workspace = ${Number(id)} })`);
    }
    function moveWindowToWorkspace(id: var, wsId: var): void {
        if (root.validAddress(id) && root.validWorkspace(wsId))
            Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${Number(wsId)}, follow = false, window = "address:${id}" })`);
    }

    function monitorFor(screen: var): var {
        return Hyprland.monitorFor(screen);
    }
    function activeWorkspaceForMonitor(monitorName: string): var {
        const list = Hyprland.monitors.values;
        for (let i = 0; i < list.length; i++) {
            if (list[i].name === monitorName)
                return list[i].activeWorkspace ? { id: list[i].activeWorkspace.id } : null;
        }
        return null;
    }
    function biggestWindowForWorkspace(wsId: var): var {
        return HyprlandData.biggestWindowForWorkspace(wsId);
    }
    function fullscreenOnMonitor(monitorName: string): bool {
        const list = Hyprland.workspaces.values;
        for (let i = 0; i < list.length; i++) {
            const ws = list[i];
            if (ws.active && ws.monitor && ws.monitor.name === monitorName
                    && ws.toplevels.values.some(w => w.wayland?.fullscreen))
                return true;
        }
        return false;
    }
    function monitorGeometry(screen: var): var {
        const m = Hyprland.monitorFor(screen);
        if (!m)
            return { x: 0, y: 0, scale: 1 };
        return { x: m.x, y: m.y, scale: m.scale };
    }

    function normalizeWindow(w: var): var {
        return {
            id: w.address,
            address: w.address,
            title: w.title,
            appId: w.class,
            workspaceId: w.workspace?.id ?? -1,
            focused: w.address === HyprlandData.activeWorkspace?.lastwindow
        };
    }
    function refresh(): void {
        root.windowList = HyprlandData.windowList.map(root.normalizeWindow);
        root.workspaces = HyprlandData.workspaces;
        root.workspaceById = HyprlandData.workspaceById;
        root.activeWorkspace = HyprlandData.activeWorkspace;
        root.monitors = HyprlandData.monitors;
    }

    Component.onCompleted: root.refresh()

    Connections {
        target: HyprlandData
        function onWindowListChanged() { root.refresh(); }
        function onWorkspacesChanged() { root.refresh(); }
        function onMonitorsChanged() { root.refresh(); }
        function onActiveWorkspaceChanged() { root.refresh(); }
    }
}
