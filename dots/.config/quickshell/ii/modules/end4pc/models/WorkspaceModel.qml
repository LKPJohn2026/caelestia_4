// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/models/WorkspaceModel.qml; caelestia4 changes: Hyprland only (Niri branches dropped), reads Config.options.end4pc.bar.workspaces, shown count kept at least 1
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.modules.common
import qs.modules.common.models

// caelestia4: one screen's workspace strip for the end-4 bar: which group of `shown` workspaces is on screen, which are
// occupied, and the biggest window of each (for app icons). The settings are the preset's (end4pc.bar.workspaces),
// never the owner's bar.workspaces, which the Caelestia bar reads.
NestableObject {
    id: root

    required property var screen
    readonly property string monitorName: screen?.name ?? ""

    readonly property var workspaceSettings: Config.options.end4pc.bar.workspaces

    readonly property var hyprMonitor: Hyprland.monitorFor(screen)
    readonly property var liveMonitorData: HyprlandData.monitors.find(m => m.id === root.hyprMonitor?.id)

    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel
    // At least 1: a hand-edited 0 would divide by zero below (preset-import already keeps presets to 1-20)
    readonly property int shownCount: Math.max(1, root.workspaceSettings.shown)

    readonly property int activeNumber: root.hyprMonitor?.activeWorkspace?.id ?? 1

    // An active workspace with no focused window is "fake" in the fork's words: it shows as empty
    readonly property bool currentWorkspaceNotFake: root.activeWindow?.activated ?? false
    readonly property int fakeWorkspace: root.currentWorkspaceNotFake ? -9999 : root.activeNumber

    readonly property int group: Math.floor((root.activeNumber - 1) / root.shownCount)

    readonly property var specialWorkspace: root.liveMonitorData?.specialWorkspace
    // Derived from the reported name, never from the display label: the label has a "special" fallback, so going the
    // other way made a missing liveMonitorData read as a special workspace that is always open.
    readonly property bool specialWorkspaceActive: (root.specialWorkspace?.name ?? "") !== ""
    readonly property string specialWorkspaceName: root.specialWorkspaceActive
        ? (root.specialWorkspace.name.replace("special:", "") || "special") : ""

    property list<bool> occupied: []
    readonly property bool shouldShowAppIcons: (root.workspaceSettings.style ?? "default") === "default"
        && Boolean(root.workspaceSettings.showAppIcons || root.workspaceSettings.indicatorStyle === "icon")
    // Plain loop: occupied is a Qt sequence (list<bool>)
    readonly property var biggestWindow: {
        if (!root.shouldShowAppIcons)
            return [];
        const out = [];
        for (let i = 0; i < root.occupied.length; i++)
            out.push(root.biggestWindowForNumber(root.getWorkspaceIdAt(i)));
        return out;
    }

    function getWorkspaceId(group: int, index: int): int {
        return group * root.shownCount + index + 1;
    }
    function getWorkspaceIdAt(index: int): int {
        return root.getWorkspaceId(root.group, index);
    }
    function biggestWindowForNumber(number: int): var {
        return HyprlandData.biggestWindowForWorkspace(number);
    }

    function updateWorkspaceOccupied(): void {
        const count = root.shownCount;
        const newOccupied = new Array(count);
        const occupiedWsIds = new Set();
        const wsVals = Hyprland.workspaces?.values || [];
        for (let i = 0; i < wsVals.length; i++) {
            const ws = wsVals[i];
            if (ws && (ws.windows > 0 || ws.id !== root.activeNumber))
                occupiedWsIds.add(ws.id);
        }
        const winList = HyprlandData.windowList || [];
        for (let i = 0; i < winList.length; i++) {
            const w = winList[i];
            if (w?.workspace?.id !== undefined)
                occupiedWsIds.add(w.workspace.id);
        }
        for (let i = 0; i < count; i++)
            newOccupied[i] = occupiedWsIds.has(root.getWorkspaceId(root.group, i));
        root.occupied = newOccupied;
    }

    Component.onCompleted: root.updateWorkspaceOccupied()
    onGroupChanged: root.updateWorkspaceOccupied()
    onShownCountChanged: root.updateWorkspaceOccupied()

    Connections {
        target: Hyprland.workspaces
        function onValuesChanged() { root.updateWorkspaceOccupied(); }
    }
    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() { root.updateWorkspaceOccupied(); }
    }
    Connections {
        target: HyprlandData
        function onWindowListChanged() { root.updateWorkspaceOccupied(); }
    }
}
