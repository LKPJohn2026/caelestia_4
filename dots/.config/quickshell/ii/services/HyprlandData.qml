pragma Singleton
pragma ComponentBehavior: Bound

import qs
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

/**
 * Provides access to some Hyprland data not available in Quickshell.Hyprland.
 */
Singleton {
    id: root
    property var windowList: []
    property var addresses: []
    property var windowByAddress: ({})
    property var workspaces: []
    property var workspaceIds: []
    property var workspaceById: ({})
    property var activeWorkspace: null
    property var monitors: []
    property var layers: ({})

    // Convenient stuff

    function toplevelsForWorkspace(workspace) {
        return ToplevelManager.toplevels.values.filter(toplevel => {
            const address = `0x${toplevel.HyprlandToplevel?.address}`;
            var win = HyprlandData.windowByAddress[address];
            return win?.workspace?.id === workspace;
        })
    }

    function hyprlandClientsForWorkspace(workspace) {
        return root.windowList.filter(win => win.workspace.id === workspace);
    }

    function clientForToplevel(toplevel) {
        if (!toplevel || !toplevel.HyprlandToplevel) {
            return null;
        }
        const address = `0x${toplevel?.HyprlandToplevel?.address}`;
        return root.windowByAddress[address];
    }

    // Internals

    function updateWindowList() {
        getClients.running = true;
    }

    function updateLayers() {
        getLayers.running = true;
    }

    function updateMonitors() {
        getMonitors.running = true;
    }

    function updateWorkspaces() {
        getWorkspaces.running = true;
        getActiveWorkspace.running = true;
    }

    function updateAll() {
        updateWindowList();
        updateMonitors();
        updateLayers();
        updateWorkspaces();
    }

    function biggestWindowForWorkspace(workspaceId) {
        const windowsInThisWorkspace = HyprlandData.windowList.filter(w => w.workspace.id == workspaceId);
        return windowsInThisWorkspace.reduce((maxWin, win) => {
            const maxArea = (maxWin?.size?.[0] ?? 0) * (maxWin?.size?.[1] ?? 0);
            const winArea = (win?.size?.[0] ?? 0) * (win?.size?.[1] ?? 0);
            return winArea > maxArea ? win : maxWin;
        }, null);
    }

    Component.onCompleted: {
        updateAll();
    }

    // caelestia4: each event asks only for what it can change, once per 50 ms however many arrive, and a title change for
    // nothing (retitle). Every event used to start all five hyprctl processes: a window retitling itself 10 times a
    // second (a terminal, a browser tab) meant 6000 a minute. v2 events come together with their v1 twin; layers open
    // and close for the shell's own panels
    readonly property var eventQueries: ({
        "changefloatingmode": ["clients"],
        "fullscreen": ["clients"],
        "pin": ["clients"],
        "minimized": ["clients"],
        "togglegroup": ["clients"],
        "moveintogroup": ["clients"],
        "moveoutofgroup": ["clients"],
        "openwindow": ["clients", "workspaces", "layers"],
        "closewindow": ["clients", "workspaces", "layers"],
        "movewindow": ["clients", "workspaces"],
        "workspace": ["monitors", "workspaces"],
        "focusedmon": ["monitors", "workspaces"],
        "activespecial": ["monitors", "workspaces"],
        "createworkspace": ["workspaces"],
        "destroyworkspace": ["workspaces"],
        "moveworkspace": ["clients", "monitors", "workspaces"],
        "renameworkspace": ["clients", "monitors", "workspaces"]
    })
    readonly property var ignoredEvents: ["openlayer", "closelayer", "screencast", "activelayout", "submap", "urgent", "bell", "custom"]
    property var pendingQueries: ({})
    property string activeAddress
    property string activeClass

    function queue(queries) {
        for (const q of queries)
            pendingQueries[q] = true;
        if (!flush.running)
            flush.start();
    }

    // A title carries everything it changes ("ADDRESS,TITLE", the address without 0x): set it here instead of reading
    // every window again
    function retitle(data: string): void {
        const comma = data.indexOf(",");
        const address = `0x${data.slice(0, comma)}`;
        const index = windowList.findIndex(w => w.address === address);
        if (comma < 0 || index < 0) {
            queue(["clients"]);
            return;
        }
        const win = Object.assign({}, windowList[index], {
            title: data.slice(comma + 1)
        });
        const list = windowList.slice();
        list[index] = win;
        windowList = list;
        windowByAddress = Object.assign({}, windowByAddress, {
            [address]: win
        });
        // a read already under way may have the old title: read again after it
        if (getClients.running)
            queue(["clients"]);
    }

    Timer {
        id: flush

        interval: 50
        onTriggered: {
            // a query still running would miss this change: it waits for the next round
            const procs = {
                clients: [getClients],
                monitors: [getMonitors],
                layers: [getLayers],
                workspaces: [getWorkspaces, getActiveWorkspace]
            };
            const later = {};
            for (const q in root.pendingQueries) {
                if (procs[q].some(proc => proc.running))
                    later[q] = true;
                else
                    procs[q].forEach(proc => proc.running = true);
            }
            root.pendingQueries = later;
            if (Object.keys(later).length > 0)
                start();
        }
    }

    // No event comes when a window is dragged or resized or another program's layer opens: the views that show
    // positions, sizes or layers read them again when they open
    Connections {
        target: GlobalStates

        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen)
                root.queue(["clients"]);
        }

        function onRegionSelectorOpenChanged() {
            if (GlobalStates.regionSelectorOpen)
                root.queue(["clients", "layers"]);
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            const name = event.name;
            if (name === "windowtitlev2") {
                root.retitle(event.data);
                return;
            }
            // activewindow ("CLASS,TITLE", then v2 with the address) comes again with each title change of the focused
            // window: read again for another window (focusHistoryID) or another class (set late by some apps), not a title
            if (name === "activewindow") {
                root.activeClass = event.data.slice(0, Math.max(0, event.data.indexOf(",")));
                return;
            }
            if (name === "activewindowv2") {
                if (event.data !== root.activeAddress || (event.data && root.windowByAddress[`0x${event.data}`]?.class !== root.activeClass)) {
                    root.activeAddress = event.data;
                    root.queue(["clients"]);
                }
                return;
            }
            if (name === "windowtitle" || name.endsWith("v2") || root.ignoredEvents.includes(name))
                return;
            // anything not listed (monitors added or removed, the config reloaded...) reads everything again
            root.queue(root.eventQueries[name] ?? ["clients", "monitors", "layers", "workspaces"]);
        }
    }

    Process {
        id: getClients
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            id: clientsCollector
            onStreamFinished: {
                root.windowList = JSON.parse(clientsCollector.text)
                let tempWinByAddress = {};
                for (var i = 0; i < root.windowList.length; ++i) {
                    var win = root.windowList[i];
                    tempWinByAddress[win.address] = win;
                }
                root.windowByAddress = tempWinByAddress;
                root.addresses = root.windowList.map(win => win.address);
            }
        }
    }

    Process {
        id: getMonitors
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            id: monitorsCollector
            onStreamFinished: {
                root.monitors = JSON.parse(monitorsCollector.text);
            }
        }
    }

    Process {
        id: getLayers
        command: ["hyprctl", "layers", "-j"]
        stdout: StdioCollector {
            id: layersCollector
            onStreamFinished: {
                root.layers = JSON.parse(layersCollector.text);
            }
        }
    }

    Process {
        id: getWorkspaces
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            id: workspacesCollector
            onStreamFinished: {
                var rawWorkspaces = JSON.parse(workspacesCollector.text);
                // Filter out invalid workspace ids (e.g. lock-screen temp workspace 2147483647 - N)
                root.workspaces = rawWorkspaces.filter(ws => ws.id >= 1 && ws.id <= 100);
                let tempWorkspaceById = {};
                for (var i = 0; i < root.workspaces.length; ++i) {
                    var ws = root.workspaces[i];
                    tempWorkspaceById[ws.id] = ws;
                }
                root.workspaceById = tempWorkspaceById;
                root.workspaceIds = root.workspaces.map(ws => ws.id);
            }
        }
    }

    Process {
        id: getActiveWorkspace
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            id: activeWorkspaceCollector
            onStreamFinished: {
                root.activeWorkspace = JSON.parse(activeWorkspaceCollector.text);
            }
        }
    }
}
