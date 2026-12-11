pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.panels.lock
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

LockScreen {
    id: root

    // Monitor name -> workspace id to restore on unlock (set when locking)
    property var savedWorkspaces: ({})

    // caelestia4: the workspaces animation in effect before the lock ({ enabled, speed, bezier, style } from
    // `hyprctl -j animations`), put back on unlock; null when there is nothing to put back
    property var savedWorkspacesAnimation: null
    // caelestia4: the lock's focus commands, sent once the animation above has been read
    property var pendingLockFocus: []

    // caelestia4: Hyprland commands go out as one batch request (hyprctl --batch "a;b;c"), run without a shell.
    // Upstream ran "keyword animation ...; hyprctl dispatch ..." through bash, so bash looked for a program named
    // `keyword` and the lock's vertical workspace slide was never set; the focus commands are unchanged.
    function hyprBatch(cmds) {
        if (cmds.length > 0)
            Quickshell.execDetached(["hyprctl", "--batch", cmds.join(";")]);
    }

    function focusCommands(lua, monitor, workspace) {
        return lua ? [`dispatch hl.dsp.focus({monitor="${monitor}"})`, `dispatch hl.dsp.focus({workspace=${workspace}})`] : [`dispatch focusmonitor ${monitor}`, `dispatch workspace ${workspace}`];
    }

    // anim: { enabled, speed, bezier, style }; style may be empty
    function workspacesAnimationCommand(lua, anim) {
        if (lua) {
            const style = anim.style ? `, style = "${anim.style}"` : "";
            return `eval hl.animation({ leaf = "workspaces", enabled = ${anim.enabled ? "true" : "false"}, speed = ${anim.speed}, bezier = "${anim.bezier}"${style} })`;
        }
        return `keyword animation workspaces,${anim.enabled ? 1 : 0},${anim.speed},${anim.bezier}${anim.style ? "," + anim.style : ""}`;
    }

    // The workspaces entry of `hyprctl -j animations` output, or null
    function parseWorkspacesAnimation(text) {
        let parsed = null;
        try {
            parsed = JSON.parse(text);
        } catch (e) {
            return null;
        }
        const groups = Array.isArray(parsed) ? parsed : [];
        for (let g = 0; g < groups.length; ++g) {
            const list = Array.isArray(groups[g]) ? groups[g] : [];
            for (let k = 0; k < list.length; ++k) {
                const a = list[k];
                if (a?.name === "workspaces" && typeof a.speed === "number" && typeof a.bezier === "string" && a.bezier.length > 0)
                    return {
                        enabled: a.enabled !== false,
                        speed: a.speed,
                        bezier: a.bezier,
                        style: typeof a.style === "string" ? a.style : ""
                    };
            }
        }
        return null;
    }

    // caelestia4: reads the workspaces animation before the lock changes it, then sends the lock batch
    Process {
        id: workspacesAnimationProc
        command: ["hyprctl", "-j", "animations"]
        stdout: StdioCollector {
            onStreamFinished: root.sendLockBatch(text)
        }
    }

    function sendLockBatch(animationsJson) {
        const focus = root.pendingLockFocus;
        root.pendingLockFocus = [];
        if (!GlobalStates.screenLocked || focus.length === 0)
            return; // unlocked meanwhile: restoreTimer handles it
        const lua = Hyprland.usingLua;
        root.savedWorkspacesAnimation = root.parseWorkspacesAnimation(animationsJson);
        // The slide only when the old animation can be put back afterwards (upstream reloaded the config for that)
        const cmds = root.savedWorkspacesAnimation ? [root.workspacesAnimationCommand(lua, {
                enabled: true,
                speed: 7,
                bezier: "menu_decel",
                style: "slidevert"
            })] : [];
        root.hyprBatch(cmds.concat(focus));
    }

    Timer {
        id: restoreTimer
        interval: 150
        repeat: false
        onTriggered: {
            const lua = Hyprland.usingLua;
            var cmds = [];
            for (var j = 0; j < Quickshell.screens.length; ++j) {
                var monName = Quickshell.screens[j].name
                var wsId = root.savedWorkspaces[monName]
                if (wsId !== undefined) {
                    cmds = cmds.concat(root.focusCommands(lua, monName, wsId));
                }
            }
            // caelestia4: after the focus commands, so the slide back still uses the lock's animation
            if (root.savedWorkspacesAnimation) {
                cmds.push(root.workspacesAnimationCommand(lua, root.savedWorkspacesAnimation));
                root.savedWorkspacesAnimation = null;
            }
            root.hyprBatch(cmds);
        }
    }

    lockSurface: LockSurface {
        context: root.context
    }
    backdrop: LockBackdrop {} // caelestia4: the wallpaper and lock widgets (session_lock_xray is off)

    // Single batch for lock and unlock so we don't race multiple hyprctl calls
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked) {
                // Lock: save workspace per monitor and move all to temp workspace in one batch
                var next = {}
                var focus = []
                const lua = Hyprland.usingLua;
                for (var i = 0; i < Quickshell.screens.length; ++i) {
                    var mon = Quickshell.screens[i].name
                    var mData = HyprlandData.monitors.find(m => m.name === mon)
                    if (mData?.activeWorkspace == undefined) {
                        return;
                    }
                    var ws = (mData?.activeWorkspace?.id ?? 1)
                    next[mon] = ws
                    focus = focus.concat(root.focusCommands(lua, mon, 2147483647 - ws));
                }
                root.savedWorkspaces = next
                // caelestia4: the animation is read first (workspacesAnimationProc), then one batch sets it and moves
                root.pendingLockFocus = focus;
                workspacesAnimationProc.running = true;
            } else {
                restoreTimer.start()
            }
        }
    }

    // Push everything down (visual only; workspace switch is in Connections above)
    Variants {
        model: Quickshell.screens
        delegate: Scope {
            required property ShellScreen modelData
            property bool shouldPush: GlobalStates.screenLocked
            property string targetMonitorName: modelData.name
            property int verticalMovementDistance: modelData.height
            property int horizontalSqueeze: modelData.width * 0.2
        }
    }
}
