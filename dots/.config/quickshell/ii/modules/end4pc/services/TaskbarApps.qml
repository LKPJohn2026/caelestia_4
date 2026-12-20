// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/TaskbarApps.qml; caelestia4 changes: pins from end4pc.dock.pinnedApps, a pin with no desktop entry hidden, entries found by id or StartupWMClass only, launches only through AppLauncher, no ignored-app regexes
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common

// caelestia4: the apps the end-4 dock and the bar's docktoPanel show: pinned apps first, a separator, then every app
// with an open window.
//
// Pins come from presets, so they are untrusted. A pin is only ever an installed desktop entry: one that names no entry
// is hidden (unless a window of that app is open), and nothing here runs a pin as a command. Apps start only through
// AppLauncher (uwsm-app with the entry id), never the entry's own execute method and never a shell (critique D1).
// The fork's dock.ignoredAppRegexes is not ported: it was preset input compiled into regexes (plan D6).
Singleton {
    id: root

    readonly property var pinnedApps: Config.options.end4pc.dock.pinnedApps

    // The installed entry for an app id or pin, or null: the exact desktop file id first, then a case-insensitive match
    // on an installed entry's id or StartupWMClass (how a window's app id names its entry). Only installed entries are
    // ever returned. Deliberately not Quickshell's fuzzy name lookup: a preset pin must name its app, not resemble one
    // (critique D1), and the PR3 static test keeps that lookup out of modules/end4pc.
    function desktopEntryFor(appId: string): var {
        if (!appId)
            return null;
        const exact = DesktopEntries.byId(appId);
        if (exact)
            return exact;
        const wanted = appId.toLowerCase();
        const entries = DesktopEntries.applications.values;
        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            if ((entry.id ?? "").toLowerCase() === wanted || (entry.startupClass ?? "").toLowerCase() === wanted)
                return entry;
        }
        return null;
    }

    // Start a new instance of the app; nothing happens when it has no desktop entry
    function launch(appId: string): bool {
        const entry = root.desktopEntryFor(appId);
        if (!entry)
            return false;
        AppLauncher.launch(entry);
        return true;
    }
    // Run one of the entry's actions (DesktopAction from entry.actions)
    function launchAction(appId: string, action: var): bool {
        const entry = root.desktopEntryFor(appId);
        if (!entry || !action)
            return false;
        AppLauncher.launchAction(entry, action);
        return true;
    }

    // Case-insensitive: the app list keys are lowercased (as in the fork), the pins keep the case they were written with
    function pinIndex(appId: string): int {
        const wanted = (appId ?? "").toLowerCase();
        const n = root.pinnedApps?.length ?? 0;
        for (let i = 0; i < n; i++) {
            if (root.pinnedApps[i].toLowerCase() === wanted)
                return i;
        }
        return -1;
    }
    function isPinned(appId: string): bool {
        return root.pinIndex(appId) !== -1;
    }
    // The dock's own pin edits go to the end4pc block, never the owner's dock block (plan D5)
    function togglePin(appId: string): void {
        if (!appId || appId === "SEPARATOR")
            return;
        const next = [];
        const n = root.pinnedApps?.length ?? 0;
        const index = root.pinIndex(appId);
        for (let i = 0; i < n; i++) {
            if (i !== index)
                next.push(root.pinnedApps[i]);
        }
        if (index === -1)
            next.push(appId);
        Config.options.end4pc.dock.pinnedApps = next;
    }

    property list<var> apps: {
        // Re-evaluated when entries arrive (they load after the shell starts) so pins that were hidden can show
        void DesktopEntries.applications.values;

        const map = new Map();
        const toplevels = ToplevelManager.toplevels.values;

        // Pinned apps: only installed ones, or ones with a window open
        let pinnedShown = 0;
        const n = root.pinnedApps?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const pin = root.pinnedApps[i];
            const key = pin.toLowerCase();
            if (map.has(key))
                continue;
            const hasWindow = toplevels.some(t => (t.appId ?? "").toLowerCase() === key);
            if (!hasWindow && !root.desktopEntryFor(pin))
                continue;
            map.set(key, { pinned: true, toplevels: [] });
            pinnedShown++;
        }

        if (pinnedShown > 0)
            map.set("SEPARATOR", { pinned: false, toplevels: [] });

        // Open windows
        for (const toplevel of toplevels) {
            const key = (toplevel.appId ?? "").toLowerCase();
            if (!map.has(key))
                map.set(key, { pinned: false, toplevels: [] });
            map.get(key).toplevels.push(toplevel);
        }

        const values = [];
        for (const [key, value] of map)
            values.push(appEntryComp.createObject(null, { appId: key, toplevels: value.toplevels, pinned: value.pinned }));
        return values;
    }

    component TaskbarAppEntry: QtObject {
        required property string appId
        required property list<var> toplevels
        required property bool pinned
    }
    Component {
        id: appEntryComp
        TaskbarAppEntry {}
    }
}
