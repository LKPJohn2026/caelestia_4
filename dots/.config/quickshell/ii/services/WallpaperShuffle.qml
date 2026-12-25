pragma Singleton

import QtQuick
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.caelestia.adapters as CA
import qs.modules.caelestia.utils as CU
import Caelestia.Services as CS
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../modules/caelestia/adapters/wallpaperlib.js" as Lib

/**
 * caelestia4: the wallpaper changes by itself (Nexus > Wallpaper & style > Wallpaper options, off by default:
 * background.wallpaperShuffle). One timer that runs once, for the time that is left since the last change: a wallpaper
 * picked by hand starts it again, and it goes on after a restart of the shell (Persistent.states.wallpaper.lastChange).
 * A change that is due waits while it would be in the way or for nobody (holdReason), and comes a moment after that
 * ends. What it waits for is looked at only while a change is due, so windows and workspaces cost nothing otherwise.
 * The choice itself is in wallpaperlib.js.
 */
Singleton {
    id: root

    readonly property var options: Config.options.background.wallpaperShuffle
    readonly property bool enabled: Config.ready && Persistent.ready && options.enable
    readonly property int minutes: options.minutes
    readonly property string current: Config.ready ? Config.options.background.wallpaperPath : ""
    readonly property real nextAt: Persistent.states.wallpaper.lastChange + minutes * 60000 // epoch ms

    property bool due
    property string seen // the last wallpaper known, "" before the config is read
    property var recent: [] // the ones shown by itself, the latest last

    // What it could pick from now
    readonly property var pool: due ? candidates() : []
    // Why a change that is due doesn't come yet, one of wallpaperlib.js' holds; "" when nothing is in the way
    readonly property string holdReason: due ? Lib.holdReason({
        locked: GlobalStates.screenLocked,
        gameMode: CA.GameMode.enabled,
        fullscreen: CA.Hypr.monitors.values.some(m => CA.Hypr.hasFullscreenWindow(m)),
        picking: GlobalStates.wallpaperSelectorOpen || CA.Wallpapers.showPreview,
        presetApplying: WorkspacePresets.applyingFor !== "",
        presetOwns: !options.withPreset && WorkspacePresets.ownsWallpaper,
        ownVideo: Lib.isVideo(current) && !pool.includes(current),
        ownWorkspaces: CA.Wallpapers.workspaceWallsEnabled && CA.Screens.real.length > 0 && CA.Screens.real.every(s => CA.Wallpapers.workspaceWallFor(s) !== ""),
        // also under Hyprlock, which screenLocked doesn't know of
        away: idle.isIdle,
        nothing: !pool.some(p => !Lib.samePicture(p, current))
    }) : ""

    function load(): void {
        // started with the shell (shell.qml): a singleton is made when first used
    }

    function candidates(): var {
        return Lib.shufflePool({
            favourites: options.from === "favourites",
            favouriteList: [...CA.WallpaperLibrary.shownFavourites],
            library: CA.Wallpapers.list.map(w => w.path),
            walls: CU.Paths.wallsdir,
            sameShape: options.sameShape,
            index: CA.WallpaperLibrary.index,
            ratio: CA.WallpaperLibrary.screenRatio
        });
    }

    // Start the time again from the last change
    function schedule(): void {
        due = false;
        wait.stop();
        if (!enabled)
            return;
        const state = Persistent.states.wallpaper;
        if (!(state.lastChange > 0)) // just turned on: the one on now stays its time
            state.lastChange = Date.now();
        wait.interval = Lib.nextDelay(state.lastChange, minutes, Date.now());
        wait.start();
    }

    function changed(): void {
        if (enabled)
            Persistent.states.wallpaper.lastChange = Date.now();
        schedule();
    }

    // Another one now, whatever it would wait for
    function next(): void {
        if (pickProc.running)
            return;
        const ones = Lib.nextOnes(candidates(), current, recent, Math.random);
        if (!ones.length)
            return;
        // the first that is a file: the library is watched, a favourite's drive may be gone
        pickProc.exec(["sh", "-c", 'for p; do [ -f "$p" ] && { printf %s "$p"; exit; }; done', "sh", ...ones]);
    }

    onEnabledChanged: {
        if (!enabled && Config.ready && Persistent.ready)
            Persistent.states.wallpaper.lastChange = 0;
        schedule();
    }
    onMinutesChanged: schedule()
    onCurrentChanged: {
        // (the first one is the config being read, not a change)
        if (seen && current && !Lib.samePicture(current, seen)) // (light and dark of a pair: no new one)
            changed();
        if (current)
            seen = current;
    }
    onDueChanged: {
        if (!due)
            return;
        if (options.from === "favourites")
            CA.WallpaperLibrary.checkFavourites();
        if (options.sameShape)
            CA.WallpaperLibrary.want();
        else
            CA.WallpaperLibrary.look();
    }

    Timer {
        id: wait

        onTriggered: root.due = true
    }

    // Not the moment a window leaves fullscreen or the screen is unlocked
    Timer {
        interval: 3000
        running: root.due && root.holdReason === "" && !pickProc.running
        onTriggered: root.next()
    }

    Process {
        id: pickProc

        stdout: StdioCollector {
            onStreamFinished: {
                if (text) {
                    root.recent = [...root.recent, text].slice(-50);
                    CA.Wallpapers.setShared(text);
                }
                // here too, so that one that can't be applied isn't tried every few seconds
                root.changed();
            }
        }
    }

    IdleMonitor {
        id: idle

        enabled: root.enabled
        timeout: 300
        respectInhibitors: false
    }

    // The timer stands still while the computer sleeps
    Connections {
        function onResumed(): void {
            if (root.enabled && !root.due)
                root.schedule();
        }

        target: CS.SessionManager
    }

    IpcHandler {
        target: "wallpaperShuffle"

        // another wallpaper now, also while it is off
        function next(): void {
            root.next();
        }

        // "off", "next HH:MM", or "waiting: " and what for
        function status(): string {
            if (!root.enabled)
                return "off";
            return root.holdReason ? `waiting: ${root.holdReason}` : `next ${Qt.formatTime(new Date(root.nextAt), "HH:mm")}`;
        }
    }
}
