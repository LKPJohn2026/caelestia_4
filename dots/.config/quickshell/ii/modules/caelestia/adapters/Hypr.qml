pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.I18n
import Caelestia.Services
import qs.modules.caelestia.components.misc
import "coverage.js" as Coverage

Singleton {
    id: root

    readonly property var toplevels: Hyprland.toplevels
    readonly property var workspaces: Hyprland.workspaces
    readonly property var monitors: Hyprland.monitors
    // caelestia4: kept read-only (upstream 40bb89f2 dropped it) for the keybind editor's canApply and Colours. Every
    // dispatch here is Lua: the fork's Hyprland config is Lua (hyprland.lua)
    readonly property bool usingLua: Hyprland.usingLua

    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    // The focused workspace's number, 0 on a named or special one (Hyprland 0.57 gives those no id)
    readonly property int activeWsNumber: Math.max(0, Number(focusedWorkspace?.address) || 0)
    readonly property HyprlandToplevel activeToplevel: {
        const t = Hyprland.activeToplevel;
        return isSpecialWorkspace(t?.workspace ?? null) || focusedWorkspace?.toplevels.values.length > 0 ? t : null;
    }

    readonly property HyprKeyboard keyboard: extras.devices.keyboards.find(kb => kb.main) ?? null
    readonly property bool capsLock: keyboard?.capsLock ?? false
    readonly property bool numLock: keyboard?.numLock ?? false
    readonly property string defaultKbLayout: keyboard?.layout.split(",")[0] ?? "??"
    readonly property string kbLayoutFull: keyboard?.activeKeymap ?? Tr.trCtx("Unknown", "keyboard layout")
    readonly property string kbLayout: kbMap.get(kbLayoutFull) ?? "??"
    readonly property var kbMap: new Map()

    readonly property alias extras: extras
    readonly property alias options: extras.options
    readonly property alias devices: extras.devices

    readonly property HyprlandWorkspace focusedSpecialWorkspace: specialWorkspaceFor(focusedMonitor)
    property HyprlandWorkspace lastSpecialWorkspace

    signal configReloaded

    function dispatch(request: string): void {
        Hyprland.dispatch(request);
    }

    // Since Hyprland 0.57 a workspace's address is its key: the number as a string ("3") for a numbered one, the
    // name ("special:magic") for a special one, which has no id (Quickshell gives every special id -1)
    function workspaceByAddress(ws: string): HyprlandWorkspace {
        return ws ? workspaces.values.find(w => w.address === ws) ?? null : null;
    }

    // caelestia4: or by its name, for a workspace made from an event whose IPC object the next refresh fills in
    function isSpecialWorkspace(ws: HyprlandWorkspace): bool {
        return !!ws && (ws.lastIpcObject.type === "special" || ws.name.startsWith("special:"));
    }

    // caelestia4: a special workspace the bar lists and the wheel goes through: not one Super+H hid a workspace's
    // windows on (special:hidden-<workspace>, hypr/hyprland/hidewindows.lua), which is never shown
    function isListedSpecialWorkspace(ws: HyprlandWorkspace): bool {
        return isSpecialWorkspace(ws) && !ws.name.startsWith("special:hidden-");
    }

    // The special workspace shown on that monitor, or null
    function specialWorkspaceFor(mon: HyprlandMonitor): HyprlandWorkspace {
        return workspaceByAddress(mon?.lastIpcObject.specialWorkspace?.address ?? "");
    }

    // A window really fullscreen (fullscreen 2; 1 is only maximized) on that workspace (upstream 795e4350)
    function hasFullscreenWindowOnWs(ws: HyprlandWorkspace): bool {
        return ws?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false;
    }

    // ... on what the monitor shows: its special workspace while one is open there, else its active one
    function hasFullscreenWindow(mon: HyprlandMonitor): bool {
        const special = specialWorkspaceFor(mon);
        return special ? hasFullscreenWindowOnWs(special) : hasFullscreenWindowOnWs(mon?.activeWorkspace);
    }

    // caelestia4: the video wallpaper is out of sight on that monitor: a fullscreen window, or windows covering at
    // least 90% of the room the bar leaves (tiles side by side, a maximized window, big floating ones; gaps and the
    // rounded corners between them are the rest) on what it shows (coverage.js)
    readonly property real coveredThreshold: 0.9

    function wallpaperCovered(mon: HyprlandMonitor): bool {
        if (!mon || hasFullscreenWindow(mon))
            return !!mon;
        const ws = specialWorkspaceFor(mon) ?? mon.activeWorkspace;
        const boxes = (ws?.toplevels.values ?? []).map(t => Coverage.windowBox(t.lastIpcObject)).filter(b => b);
        return Coverage.coveredFraction(Coverage.usableArea(mon.lastIpcObject), boxes) >= coveredThreshold;
    }

    // Defensive escaping since Hyprland doesn't perform sanitization
    function luaString(value: string): string {
        return '"' + value.replace(/[\x00-\x1f\\"]/g, c => "\\" + c.charCodeAt(0).toString().padStart(3, "0")) + '"';
    }

    function focusWorkspace(ws: var): void {
        dispatch(`hl.dsp.focus({ workspace = ${luaString(String(ws))} })`);
    }

    // Takes the name with or without its "special:" prefix
    function toggleSpecial(name: string): void {
        dispatch(`hl.dsp.workspace.toggle_special(${luaString(trimWsName(name))})`);
    }

    function cycleSpecialWorkspace(direction: string): void {
        const openSpecials = workspaces.values.filter(w => isListedSpecialWorkspace(w) && w.lastIpcObject.windows > 0);

        if (openSpecials.length === 0)
            return;

        const activeSpecial = focusedSpecialWorkspace?.address;

        if (!activeSpecial) {
            if (lastSpecialWorkspace && lastSpecialWorkspace.lastIpcObject.windows > 0) {
                focusWorkspace(lastSpecialWorkspace.name);
                return;
            }

            focusWorkspace(openSpecials[0].name);
            return;
        }

        const currentIndex = openSpecials.findIndex(w => w.address === activeSpecial);
        let nextIndex = 0;

        if (currentIndex !== -1) {
            if (direction === "next")
                nextIndex = (currentIndex + 1) % openSpecials.length;
            else
                nextIndex = (currentIndex - 1 + openSpecials.length) % openSpecials.length;
        }

        focusWorkspace(openSpecials[nextIndex].name);
    }

    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
    }

    function trimWsName(name: string): string {
        return name.startsWith("special:") ? name.slice("special:".length) : name;
    }

    // By address, so each special workspace has its own windows (keyed on id, every special was -1: upstream #2261)
    function toplevelsForWs(ws: string, ignoredTags = []): list<HyprlandToplevel> {
        return ws ? toplevels.values.filter(t => t.workspace?.address === ws && !isToplevelIgnored(t, ignoredTags)) : [];
    }

    function isToplevelIgnored(toplevel: HyprlandToplevel, ignoredTags = []): bool {
        const ipc = toplevel?.lastIpcObject;
        if (!ipc?.class || !ipc.mapped)
            return true;

        return ipc.tags?.some(tag => ignoredTags.includes(tag.replace(/\*$/, ""))) ?? false;
    }

    // caelestia4: + code:66 (the Caps Lock key by key code), as upstream f7447a81: with kb_options that remap it
    // (caps:escape_shifted_capslock, caps:ctrl_shifted_capslock) the Caps_Lock keysym bind never fires
    function reloadDynamicConfs(): void {
        extras.batchMessage(['eval hl.bind("Caps_Lock", hl.dsp.global("caelestia:refreshDevices"), { locked = true, non_consuming = true, ignore_mods = true, release = true })', 'eval hl.bind("Num_Lock", hl.dsp.global("caelestia:refreshDevices"), { locked = true, non_consuming = true, ignore_mods = true, release = true })', 'eval hl.bind("code:66", hl.dsp.global("caelestia:refreshDevices"), { locked = true, non_consuming = true, ignore_mods = true, release = true })']);
    }

    onFocusedSpecialWorkspaceChanged: {
        if (focusedSpecialWorkspace)
            lastSpecialWorkspace = focusedSpecialWorkspace;
    }
    Component.onCompleted: reloadDynamicConfs()

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n.endsWith("v2"))
                return;

            if (n === "configreloaded") {
                root.configReloaded();
                root.reloadDynamicConfs();
            } else if (["workspace", "moveworkspace", "activespecial", "focusedmon"].includes(n)) {
                Hyprland.refreshWorkspaces();
                Hyprland.refreshMonitors();
            } else if (["openwindow", "closewindow", "movewindow"].includes(n)) {
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
            } else if (n.includes("mon")) {
                Hyprland.refreshMonitors();
            } else if (n.includes("workspace")) {
                Hyprland.refreshWorkspaces();
            } else if (n.includes("window") || n.includes("group") || ["pin", "fullscreen", "changefloatingmode", "minimize"].includes(n)) {
                Hyprland.refreshToplevels();
            }
        }

        target: Hyprland
    }

    FileView {
        id: kbLayoutFile

        path: Quickshell.env("CAELESTIA_XKB_RULES_PATH") || "/usr/share/X11/xkb/rules/base.lst"
        onLoaded: {
            const layoutMatch = text().match(/! layout\n([\s\S]*?)\n\n/);
            if (layoutMatch) {
                const lines = layoutMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-z]{2,})\s+([a-zA-Z() ]+)$/);
                    if (match)
                        root.kbMap.set(match[2], match[1]);
                }
            }

            const variantMatch = text().match(/! variant\n([\s\S]*?)\n\n/);
            if (variantMatch) {
                const lines = variantMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-zA-Z0-9_-]+)\s+([a-z]{2,}): (.+)$/);
                    if (match)
                        root.kbMap.set(match[3], match[2]);
                }
            }
        }
    }

    IpcHandler {
        function refreshDevices(): void {
            extras.refreshDevices();
        }

        function cycleSpecialWorkspace(direction: string): void {
            root.cycleSpecialWorkspace(direction);
        }

        function listSpecialWorkspaces(): string {
            return root.workspaces.values.filter(w => root.isListedSpecialWorkspace(w) && w.lastIpcObject.windows > 0).map(w => w.name).join("\n");
        }

        target: "hypr"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "refreshDevices"
        description: "Reload devices"
        onPressed: extras.refreshDevices()
        onReleased: extras.refreshDevices()
    }

    HyprExtras {
        id: extras
    }
}
