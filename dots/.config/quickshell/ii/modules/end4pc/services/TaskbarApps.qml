// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/TaskbarApps.qml; caelestia4 changes: pins from end4pc.dock.pinnedApps, a pin with no desktop entry hidden, entries found by id or StartupWMClass only, launches only through AppLauncher, no ignored-app regexes, one icon for a pin and a window that name the same installed app differently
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
// One app is one icon. A pin and a window often name it differently: a pin is mostly the desktop file's id ("obsidian"), a
// window says the app's own id ("md.obsidian.Obsidian", the entry's StartupWMClass). So nobody compares those names:
// keyOf() gives the one key both have, and apps, the dock, docktoPanel and DockPins all ask it.
// The fork's dock.ignoredAppRegexes is not ported: it was preset input compiled into regexes (plan D6).
Singleton {
    id: root

    readonly property var pinnedApps: Config.options.end4pc.dock.pinnedApps

    // The installed entry for an app id or pin, or null: the one with that desktop file id, in any case, then one with that
    // StartupWMClass (how a window's app id names its entry). Several can have it, and their order changes from start to
    // start: the smallest id, so that the answer stays the same. Only installed entries are ever returned. Deliberately
    // not Quickshell's fuzzy name lookup: a preset pin must name its app, not resemble one (critique D1), and the PR3
    // static test keeps that lookup out of modules/end4pc.
    function desktopEntryFor(appId: string): var {
        if (!appId)
            return null;
        const exact = DesktopEntries.byId(appId);
        if (exact)
            return exact;
        const wanted = appId.toLowerCase();
        const entries = DesktopEntries.applications.values;
        let byClass = null;
        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            if ((entry.id ?? "").toLowerCase() === wanted)
                return entry;
            if ((entry.startupClass ?? "").toLowerCase() === wanted && (!byClass || entry.id < byClass.id))
                byClass = entry;
        }
        return byClass;
    }

    // Each pin with the names its app goes by, lowercased: as the pin is written, its entry's id and its entry's window
    // class ("" for what it doesn't have). key is the app's (keyOf)
    readonly property var pinNames: {
        void DesktopEntries.applications.values; // they load after the shell starts
        const out = [];
        const n = root.pinnedApps?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const written = String(root.pinnedApps[i]).toLowerCase();
            const entry = root.desktopEntryFor(root.pinnedApps[i]);
            const id = (entry?.id ?? "").toLowerCase();
            out.push({ written: written, id: id, windowClass: (entry?.startupClass ?? "").toLowerCase(), key: id || written });
        }
        return out;
    }

    // What an app is known by here, whatever a pin or a window calls it: its installed entry's id, or the name itself
    // when it has no entry; lowercased. Two entries can share one window class (a second desktop file for the same
    // program): then a window belongs to the one that is pinned
    function keyOf(appId: string): string {
        const pin = root.pinIndex(appId);
        if (pin !== -1)
            return root.pinNames[pin].key;
        return (root.desktopEntryFor(appId)?.id || appId || "").toLowerCase();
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

    // The pin of the app that goes by this name, or -1: one written just so before one whose entry has that id, and that
    // before one whose entry has that window class
    function pinIndex(appId: string): int {
        const wanted = (appId ?? "").toLowerCase();
        if (!wanted)
            return -1;
        for (const name of ["written", "id", "windowClass"]) {
            const i = root.pinNames.findIndex(p => p[name] === wanted);
            if (i !== -1)
                return i;
        }
        return -1;
    }
    function isPinned(appId: string): bool {
        return root.pinIndex(appId) !== -1;
    }
    // No pin writer here on purpose: every pin, unpin and reorder goes through widgets/DockPins.qml, which also keeps
    // the change for the applied preset (preset-import --set-pins). A second writer here would skip that.

    property list<var> apps: root.appsWith(ToplevelManager.toplevels.values)

    // The list for these open windows. Re-evaluated when entries arrive too (pinNames), so pins that were hidden can show
    function appsWith(toplevels: var): var {
        void DesktopEntries.applications.values; // windows of apps that are not pinned

        const map = new Map();
        const windowKeys = [];
        for (const toplevel of toplevels)
            windowKeys.push(root.keyOf(toplevel.appId ?? ""));

        // Pinned apps: only installed ones, or ones with a window open
        let pinnedShown = 0;
        for (const pin of root.pinNames) {
            if (map.has(pin.key) || (!pin.id && !windowKeys.includes(pin.key)))
                continue;
            map.set(pin.key, { pinned: true, toplevels: [] });
            pinnedShown++;
        }

        if (pinnedShown > 0)
            map.set("SEPARATOR", { pinned: false, toplevels: [] });

        // Open windows
        let at = 0;
        for (const toplevel of toplevels) {
            const key = windowKeys[at++];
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
