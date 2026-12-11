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

    // caelestia4: the readers ask Hyprland's socket directly through HyprIpc (Caelestia4.Native) instead of forking
    // hyprctl. This singleton feeds the bar, so the module is never imported here: a missing or broken module, or no
    // Hyprland socket, would make the import fail and take the whole file down. It is created at run time instead, and
    // when that fails the hyprctl processes below do the reading as before
    property var ipc: null
    readonly property bool usingIpc: ipc !== null
    // requests under way per query (workspaces is two: workspaces and activeworkspace)
    property var inFlight: ({
            clients: 0,
            monitors: 0,
            layers: 0,
            workspaces: 0
        })
    readonly property var queryCommands: ({
            clients: ["clients"],
            monitors: ["monitors"],
            layers: ["layers"],
            workspaces: ["workspaces", "activeworkspace"]
        })

    property bool ipcTried: false

    // Once, on first use (another reader may ask before this singleton's onCompleted)
    function ensureIpc(): void {
        if (root.ipcTried)
            return;
        root.ipcTried = true;
        root.ipc = createIpc();
    }

    function createIpc() {
        try {
            const bridge = Qt.createQmlObject(`import QtQml
import Caelestia4.Native
QtObject {
    readonly property bool available: HyprIpc.available
    function requestJson(cmd, cb) { HyprIpc.requestJson(cmd, cb); }
}`, root, "HyprlandDataIpc");
            if (bridge.available)
                return bridge;
            bridge.destroy();
        } catch (e) {
            console.log(`[HyprlandData] Caelestia4.Native unavailable, reading through hyprctl: ${e}`);
        }
        return null;
    }

    // For other readers (HyprlandConfigOption): sends "j/" + cmd and calls cb(ok, data, raw) like HyprIpc.requestJson.
    // Returns false without calling cb when HyprIpc is not there, so the caller can fall back to hyprctl
    function requestJson(cmd: string, cb): bool {
        ensureIpc();
        if (!root.ipc)
            return false;
        root.ipc.requestJson(cmd, cb);
        return true;
    }

    function procsFor(query) {
        return {
            clients: [getClients],
            monitors: [getMonitors],
            layers: [getLayers],
            workspaces: [getWorkspaces, getActiveWorkspace]
        }[query];
    }

    function isRunning(query): bool {
        ensureIpc();
        if (root.ipc)
            return root.inFlight[query] > 0;
        return procsFor(query).some(proc => proc.running);
    }

    function apply(cmd: string, data): void {
        switch (cmd) {
        case "clients":
            applyClients(data);
            break;
        case "monitors":
            root.monitors = data;
            break;
        case "layers":
            root.layers = data;
            break;
        case "workspaces":
            applyWorkspaces(data);
            break;
        case "activeworkspace":
            root.activeWorkspace = data;
            break;
        }
    }

    // Starts the query unless it is already under way (like setting running on a running Process)
    function run(query: string): void {
        ensureIpc();
        if (isRunning(query))
            return;
        if (!root.ipc) {
            procsFor(query).forEach(proc => proc.running = true);
            return;
        }
        for (const cmd of root.queryCommands[query]) {
            root.inFlight[query] += 1;
            root.ipc.requestJson(cmd, (ok, data, raw) => {
                root.inFlight[query] -= 1;
                if (ok)
                    root.apply(cmd, data);
                else
                    console.log(`[HyprlandData] Reading ${cmd} failed: ${raw.trim().slice(0, 200)}`);
            });
        }
    }

    function applyClients(list): void {
        root.windowList = list;
        let tempWinByAddress = {};
        for (var i = 0; i < root.windowList.length; ++i) {
            var win = root.windowList[i];
            tempWinByAddress[win.address] = win;
        }
        root.windowByAddress = tempWinByAddress;
        root.addresses = root.windowList.map(win => win.address);
    }

    function applyWorkspaces(rawWorkspaces): void {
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

    function updateWindowList() {
        run("clients");
    }

    function updateLayers() {
        run("layers");
    }

    function updateMonitors() {
        run("monitors");
    }

    function updateWorkspaces() {
        run("workspaces");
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
        if (isRunning("clients"))
            queue(["clients"]);
    }

    Timer {
        id: flush

        interval: 50
        onTriggered: {
            // a query still running would miss this change: it waits for the next round
            const later = {};
            for (const q in root.pendingQueries) {
                if (root.isRunning(q))
                    later[q] = true;
                else
                    root.run(q);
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

    // Fallback readers, used only when HyprIpc is not there (see ipc above)
    Process {
        id: getClients
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            id: clientsCollector
            onStreamFinished: root.applyClients(JSON.parse(clientsCollector.text))
        }
    }

    Process {
        id: getMonitors
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            id: monitorsCollector
            onStreamFinished: root.monitors = JSON.parse(monitorsCollector.text)
        }
    }

    Process {
        id: getLayers
        command: ["hyprctl", "layers", "-j"]
        stdout: StdioCollector {
            id: layersCollector
            onStreamFinished: root.layers = JSON.parse(layersCollector.text)
        }
    }

    Process {
        id: getWorkspaces
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            id: workspacesCollector
            onStreamFinished: root.applyWorkspaces(JSON.parse(workspacesCollector.text))
        }
    }

    Process {
        id: getActiveWorkspace
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            id: activeWorkspaceCollector
            onStreamFinished: root.activeWorkspace = JSON.parse(activeWorkspaceCollector.text)
        }
    }
}
