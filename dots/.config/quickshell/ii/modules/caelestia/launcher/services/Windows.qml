pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.I18n
import qs.services as E4 // caelestia4: keep
import qs.modules.common.models as E4M // caelestia4: keep
import "unified.js" as Unified

// caelestia4: the open windows for the launcher's mixed list (AppList.qml): found by the words of their title, their
// app's name and their class; the ones used last come first, and the one you are in last
Singleton {
    id: root

    function search(text: string, limit: int): var {
        if (text.trim().length < 2)
            return [];
        // The same windows as the window switcher's (windowSwitcher/WindowSwitcher.qml)
        const open = E4.HyprlandData.windowList.filter(w => w.mapped && !w.hidden && w.workspace?.name && w.workspace.id !== -1);
        const rank = w => w.focusHistoryID === 0 ? Infinity : w.focusHistoryID;
        return open.map(w => ({
                    win: w,
                    app: DesktopEntries.heuristicLookup(w.class)?.name ?? w.class ?? ""
                })).filter(o => Unified.strong([o.win.title, o.app, o.win.class].join(" "), text)).sort((a, b) => rank(a.win) - rank(b.win)).slice(0, limit).map(o => ({
                    key: `win:${o.win.address}`,
                    result: root.row(o.win, o.app)
                }));
    }

    function row(win: var, app: string): var {
        const workspace = win.workspace.name.replace(/^special:/, "");
        return {
            name: win.title || app,
            type: Tr.trCtx("Window", "launcher result"),
            comment: [app, Tr.tr("Workspace %1").arg(workspace)].filter(s => s).join(" · "),
            iconName: E4.AppSearch.guessIcon(win.class),
            iconType: E4M.LauncherSearchResult.IconType.System,
            verb: Tr.trCtx("Go to", "launcher result"),
            execute: () => root.focus(win.address)
        };
    }

    // The launcher has the keyboard: when it closes, Hyprland gives that back to the window that had it. This comes
    // after it, for the reason WindowSwitcher.qml's commit() has
    property int focusDelay: 60
    // A property, so a test can put its own in its place
    property var dispatch: request => Hyprland.dispatch(request)

    function focus(address: string): void {
        if (!/^0x[0-9a-f]+$/.test(address))
            return;
        focusLater.address = address;
        focusLater.restart();
    }

    Timer {
        id: focusLater

        property string address

        interval: root.focusDelay
        onTriggered: root.dispatch(`hl.dsp.focus({ window = "address:${address}" })`)
    }
}
