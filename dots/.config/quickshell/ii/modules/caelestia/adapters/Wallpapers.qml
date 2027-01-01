pragma Singleton

// caelestia4 ADAPTER: Wallpapers
// Kept from Caelestia: the searchable wallpaper list (FileSystemModel over Paths.wallsdir + Searcher/fuzzy)
// and image preview for the launcher.
// Changed: applying a wallpaper goes through end-4 (E4.Wallpapers.apply -> end-4's matugen pipeline),
// and the current wallpaper is read from end-4's config, not caelestia-cli's path.txt.
// Contract used by Caelestia UI: list, query(search), current, actualCurrent, setWallpaper(path),
// preview(path), stopPreview(), previewColourLock, getCategoryFor(entry), setRandom().
// Colour preview while browsing: `caelestia wallpaper -p` (utils/scripts/wallpreview.sh's matugen dry run without
// caelestia-cli), and Colours shows the result until the preview stops (not for videos).
// Keep Caelestia's wallpaper dir (shell.json paths.wallpaperDir) and end-4's wallpaper folder the same.

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Models
import Caelestia.State
import qs as E4Q // caelestia4: keep (GlobalStates.screenLocked, for the video auto-pause)
import qs.services as E4 // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import "wallpaperlib.js" as WallpaperLib

Searcher {
    id: root

    readonly property string fallback: Quickshell.shellPath("modules/caelestia/assets/wallpaper.webp")
    readonly property string end4Current: E4C.Config.options.background.wallpaperPath

    // caelestia4: video wallpapers (end-4's switchwall.sh plays them with mpvpaper on the background layer and saves a
    // first-frame thumbnail). Show the thumbnail as the image (colours, previews, lock blur); while mpvpaper is running
    // the background goes transparent and moves up a layer so the video shows through (videoPlaying).
    readonly property bool isVideo: /\.(mp4|webm|mkv|avi|mov)$/i.test(end4Current)
    readonly property string end4Thumbnail: E4C.Config.options.background.thumbnailPath ?? ""
    property bool videoPlaying: false

    // caelestia4: pause / play the video wallpaper (Caelestia's "wallpaper playing" toggle). The state is a marker file
    // kept by scripts/caelestia4/wallpaper-pause.sh, which also tells each mpvpaper over its mpv IPC socket
    property bool videoPaused: false
    readonly property string pauseScript: Quickshell.shellPath("scripts/caelestia4/wallpaper-pause.sh")

    function setVideoPaused(paused: bool): void {
        videoPaused = paused; // optimistic; the marker file confirms
        Quickshell.execDetached([pauseScript, paused ? "pause" : "play"]);
    }

    FileView {
        path: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/caelestia4/wallpaper-paused`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.videoPaused = true
        onLoadFailed: root.videoPaused = false
    }

    // caelestia4: auto-pause (upstream 795e4350, which pauses the plugin's Visual in Wallpaper.qml). Here videos are
    // mpvpaper's (one per monitor, see above), so each screen's is paused over its IPC socket while what that monitor
    // shows hides it (a fullscreen window, or windows covering most of the screen: Hypr.wallpaperCovered), or the
    // session is locked (the shell's own lock, GlobalStates.screenLocked; Hyprlock doesn't set it), and played again
    // after unless the toggle above paused it. Only while the wallpaper is a video, so nothing runs on a window change
    // otherwise; each screen tells
    // wallpaper-pause.sh once at start (a marker left by an earlier run is cleared) and then on each change, one call
    // at a time, the last state winning
    Variants {
        model: Screens.real // every monitor has an mpvpaper, the background window or not

        QtObject {
            id: autoPause

            required property ShellScreen modelData
            readonly property bool covered: {
                if (!root.isVideo)
                    return false;
                if (E4Q.GlobalStates.screenLocked)
                    return true;
                // background.videoPauseWhenCovered off (Nexus: Pause a video under windows): windows never pause it,
                // the lock above still does
                if (E4C.Config.options.background.videoPauseWhenCovered === false)
                    return false;
                return Hypr.wallpaperCovered(Hypr.monitorFor(modelData));
            }
            property bool told
            property bool toldCovered

            function tell(): void {
                if (proc.running || (told && toldCovered === covered) || !modelData?.name)
                    return;
                told = true;
                toldCovered = covered;
                proc.command = [root.pauseScript, "auto", modelData.name, covered ? "on" : "off"];
                proc.running = true;
            }

            // caelestia4: a mpvpaper that turns up late (videoCheck) gets the current state again, in case the
            // first call found no socket
            readonly property bool playing: root.videoPlaying
            onPlayingChanged: {
                if (playing) {
                    told = false;
                    tell();
                }
            }

            onCoveredChanged: tell()
            Component.onCompleted: tell()

            property Process proc: Process {
                onExited: autoPause.tell() // a change while it ran
            }
        }
    }

    property bool showPreview: false
    readonly property string current: showPreview ? previewPath : actualCurrent
    property string previewPath
    property string actualCurrent: (isVideo ? end4Thumbnail : end4Current) || fallback

    // mpvpaper starts a moment after switchwall.sh / the login restore script: check now and twice more
    onIsVideoChanged: videoCheck.recheck()
    Component.onCompleted: {
        videoCheck.recheck();
        checkWorkspaceWallpapers();
    }

    Timer {
        id: videoCheck

        property int tries

        function recheck(): void {
            tries = 0;
            if (!root.isVideo) {
                stop();
                root.videoPlaying = false;
                return;
            }
            restart();
        }

        interval: 1500
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (++tries >= 3)
                stop();
            mpvpaperCheck.running = true;
        }
    }

    Process {
        id: mpvpaperCheck

        // This shell's players (not one that is still starting: it draws nothing yet), never one the user runs
        command: ["bash", Quickshell.shellPath("scripts/caelestia4/own-pids.sh"), "players"]
        onExited: code => root.videoPlaying = root.isVideo && code === 0
    }
    // Set by the launcher when a previewed wallpaper is picked: keep showing the preview colours until end-4's
    // regenerated colours arrive, so the old ones don't flash back in between
    property bool previewColourLock
    property bool pendingPreviewClear

    function getCategoryFor(w: FileSystemEntry): string {
        let category = w.parentDir.slice(Paths.wallsdir.length + 1);
        if (category.includes("/"))
            category = category.slice(0, category.indexOf("/"));
        return category;
    }

    function setRandom(): void {
        E4.Wallpapers.randomFromCurrentFolder();
    }

    function setWallpaper(path: string): void {
        // caelestia4: a video's still is its first frame, which switchwall.sh makes a moment later (videoStill); the
        // video's own path is no picture (the lock screen, the Nexus hero and the overview drew nothing)
        if (!/\.(mp4|webm|mkv|avi|mov)$/i.test(path))
            actualCurrent = path;
        assignToFocusedWorkspace(path, false);
        E4.Wallpapers.apply(path);
    }

    // caelestia4: a wallpaper nobody picked (it changes by itself, services/WallpaperShuffle.qml): for the workspaces that
    // have none of their own, and the accent colour stays. Otherwise as setWallpaper()
    property string sharedPending // until the config has it, which would give it to the focused workspace

    function setShared(path: string): void {
        sharedPending = path;
        if (!/\.(mp4|webm|mkv|avi|mov)$/i.test(path))
            actualCurrent = path;
        E4.Wallpapers.apply(path, E4C.Appearance.m3colors.darkmode, true);
    }

    // caelestia4 (upstream #2210): a wallpaper per workspace (Nexus > Wallpaper & style > Workspace wallpapers).
    // Picking a wallpaper (launcher, Nexus, end-4's selector, random) also gives it to the focused workspace, and each
    // screen shows its workspace's wallpaper, else the global one. Colours follow the last pick, not the workspace.
    // Videos stay global (one mpvpaper for every screen): picking one clears the workspace's own wallpaper, so it
    // shows the video like every workspace without one
    readonly property bool workspaceWallsEnabled: GlobalConfig.background.workspaceWallpapers.enabled
    property list<string> missingWorkspaceWallpapers
    property string seenEnd4Current

    // The workspace's own wallpaper on that screen, or "" (none, option off, or the file is gone)
    function workspaceWallFor(screen: ShellScreen): string {
        if (!workspaceWallsEnabled)
            return "";
        const wall = PersistentState.workspaceWallpapers[Hypr.monitorFor(screen)?.activeWorkspace?.name];
        return wall && !missingWorkspaceWallpapers.includes(wall) ? wall : "";
    }

    // What a workspace shows (the overview's tiles), by name
    function forWorkspace(name: string): string {
        const wall = workspaceWallsEnabled ? PersistentState.workspaceWallpapers[name] : "";
        return wall && !missingWorkspaceWallpapers.includes(wall) ? wall : actualCurrent;
    }

    // The preview while one shows, otherwise what the screen shows
    function forScreen(screen: ShellScreen): string {
        return displayPath(showPreview ? previewPath : actualForScreen(screen));
    }

    // What the screen shows, ignoring any preview
    function actualForScreen(screen: ShellScreen): string {
        return workspaceWallFor(screen) || actualCurrent;
    }

    // The video wallpaper shows through on that screen (its workspace has no still of its own)
    function videoShowingOn(screen: ShellScreen): bool {
        return videoPlaying && !showPreview && !workspaceWallFor(screen);
    }

    // fromConfig: the wallpaper came through the config (switchwall.sh), so maybe from a workspace's preset going on,
    // which sets it seconds later: that workspace's then, wherever the focus is now. One picked here is the focused one's
    function assignToFocusedWorkspace(path: string, fromConfig: bool): void {
        const name = (fromConfig && E4.WorkspacePresets.applyingFor) || Hypr.focusedMonitor?.activeWorkspace?.name;
        if (!workspaceWallsEnabled || !name || !path)
            return;
        const walls = Object.assign({}, PersistentState.workspaceWallpapers);
        if (/\.(mp4|webm|mkv|avi|mov)$/i.test(path))
            delete walls[name];
        else
            walls[name] = path;
        PersistentState.workspaceWallpapers = walls;
    }

    function checkWorkspaceWallpapers(): void {
        if (!workspaceWallsEnabled)
            return;
        missingCheckProc.exec(["sh", "-c", 'for p; do [ -e "$p" ] || printf "%s\\n" "$p"; done', "sh", ...Object.values(PersistentState.workspaceWallpapers)]);
    }

    onWorkspaceWallsEnabledChanged: checkWorkspaceWallpapers()

    Connections {
        function onWorkspaceWallpapersChanged(): void {
            root.checkWorkspaceWallpapers();
        }

        target: PersistentState
    }

    Connections {
        function onEntriesChanged(): void {
            root.checkWorkspaceWallpapers();
        }

        target: wallpapers
    }

    Process {
        id: missingCheckProc

        stdout: StdioCollector {
            onStreamFinished: root.missingWorkspaceWallpapers = text.split("\n").filter(p => p)
        }
    }

    function preview(path: string): void {
        previewPath = path;
        showPreview = true;
        // Colours only follow the wallpaper with the "dynamic" scheme; videos have no frame to read here
        if (Colours.scheme === "dynamic" && !/\.(mp4|webm|mkv|avi|mov)$/i.test(path))
            previewDebounce.restart();
    }

    function stopPreview(): void {
        showPreview = false;
        previewDebounce.stop();
        previewProc.running = false;
        if (previewColourLock)
            pendingPreviewClear = true;
        else
            Colours.showPreview = false;
    }

    onPreviewColourLockChanged: {
        if (previewColourLock) {
            lockTimeout.restart();
        } else if (pendingPreviewClear) {
            pendingPreviewClear = false;
            Colours.showPreview = false;
        }
    }

    // caelestia4: wallpapers at the screen's own resolution (scripts/caelestia4/wallpaper-fit.py; Nexus > Wallpaper &
    // style). A screen shows the original's upscaled (or downscaled) copy once it's made, the original until then;
    // everything else (config, colours, the lists, workspace wallpapers) keeps the original's path
    readonly property bool fitEnabled: E4C.Config.options.background.wallpaperFit.enable
    // as the script reads it: anything else is a cover
    readonly property string fitMode: ["contain-blur", "seam"].includes(E4C.Config.options.background.wallpaperFit.mode) ? E4C.Config.options.background.wallpaperFit.mode : "cover"
    property var fitted: ({}) // original -> its copy, from the script's index
    property var copyOf: ({}) // every copy shown this session -> its original (sameWallpaper)

    function displayPath(path: string): string {
        return fitEnabled && fitted[path] ? fitted[path] : path;
    }

    // The wallpaper a shown path is of: the original of a copy, of any mode
    function originalOf(path: string): string {
        return copyOf[path] ?? Object.keys(fitted).find(p => fitted[p] === path) ?? path;
    }

    // Two paths for the same picture (the original and its copy, or two copies of it): the renderer swaps them in
    // place instead of playing the wallpaper transition again
    function sameWallpaper(a: string, b: string): bool {
        return !!a && !!b && (copyOf[a] ?? a) === (copyOf[b] ?? b);
    }

    // what the screens show, and at what size: a new wallpaper or screen gets its copy made (the script reuses the
    // ones still right, so asking again costs nothing)
    // (not a video's first frame: mpvpaper covers it)
    readonly property list<string> shownWalls: [...new Set(Screens.screens.map(s => actualForScreen(s)))].filter(p => p && p !== fallback && !(isVideo && p === end4Thumbnail))
    readonly property string fitKey: Screens.screens.map(s => `${s.width}x${s.height}@${s.devicePixelRatio}`).join(" ") + "|" + E4C.Config.options.background.wallpaperFit.model + "|" + fitMode + "|" + shownWalls.join("|")

    // copies are being made, or about to be (services/SubjectCut.qml waits for them)
    readonly property bool fitting: fitDelay.running || fitProc.running

    onFitKeyChanged: fitDelay.restart()
    onFitEnabledChanged: fitDelay.restart()
    // another mode's copies stop showing at once (the originals until this mode's are made)
    onFitModeChanged: readFitIndex()

    function readFitIndex(): void {
        try {
            const index = JSON.parse(fitIndex.text());
            const map = {};
            const copies = Object.assign({}, copyOf);
            for (const [path, entry] of Object.entries(index.walls ?? {})) {
                if (!entry.fitted || entry.target !== index.target)
                    continue;
                const mode = entry.mode ?? "cover";
                // a copy of the screen's shape is the same in every mode (wallpaper-fit.py any_mode)
                const anyMode = entry.anymode ?? entry.fitted.endsWith(`-${index.target}.jpg`);
                if (mode !== fitMode && !anyMode)
                    continue;
                map[path] = entry.fitted;
                // a cover copy looks like the original, sharper: swapped in quietly. A filled one is framed
                // differently (the whole picture, blurred or carved room): it gets the transition
                if (mode === "cover")
                    copies[entry.fitted] = path;
            }
            copyOf = copies;
            fitted = map;
        } catch (e) {
            // half written (the next change brings it whole), or not there yet
        }
    }

    Timer {
        id: fitDelay

        interval: 500 // a few wallpapers picked in a row: only the last
        onTriggered: {
            if (!root.fitEnabled || !root.shownWalls.length)
                return;
            if (fitProc.running) {
                fitProc.again = true;
                return;
            }
            fitProc.command = ["python3", Quickshell.shellPath("scripts/caelestia4/wallpaper-fit.py"), ...root.shownWalls];
            fitProc.running = true;
        }
    }

    Process {
        id: fitProc

        property bool again

        onExited: {
            fitIndex.reload();
            if (again) {
                again = false;
                fitDelay.restart();
            }
        }
    }

    FileView {
        id: fitIndex

        path: `${Quickshell.env("XDG_CACHE_HOME") || `${Quickshell.env("HOME")}/.cache`}/caelestia4/wallpaper-fit/index.json`
        watchChanges: true // each copy as soon as it's made, not only when the run ends
        blockLoading: true // at startup the screens open on the copies, not on the originals first
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: root.fitted = {}
        onLoaded: root.readFitIndex()
    }

    // caelestia4: the video wallpaper's first frame (switchwall.sh: mpvpaper_thumbnails/<video's file name>.jpg), or ""
    // while the thumbnail path is still an earlier video's
    function videoStill(): string {
        if (!isVideo || !end4Thumbnail)
            return "";
        return end4Thumbnail.endsWith(`/${end4Current.slice(end4Current.lastIndexOf("/") + 1)}.jpg`) ? end4Thumbnail : "";
    }

    onEnd4ThumbnailChanged: {
        if (videoStill())
            actualCurrent = videoStill();
    }

    // end-4 wrote the new wallpaper path (colours are generated after this): follow it
    onEnd4CurrentChanged: {
        // caelestia4: a video: its first frame once switchwall.sh has written that video's (onEnd4ThumbnailChanged);
        // until then the still shown before stays
        if (!isVideo)
            actualCurrent = end4Current || fallback;
        else if (videoStill())
            actualCurrent = videoStill();
        // caelestia4: a wallpaper set elsewhere (end-4's selector, random, switchwall.sh) goes to the focused
        // workspace too; the first load at startup is not a change
        if (seenEnd4Current && end4Current && end4Current !== seenEnd4Current) {
            if (!WallpaperLib.samePicture(sharedPending, end4Current))
                assignToFocusedWorkspace(end4Current, true);
            sharedPending = "";
        }
        seenEnd4Current = end4Current;
    }

    // end-4's colours changed: the applied wallpaper's palette is in, the preview can go
    Connections {
        target: E4C.Appearance.m3colors

        function onM3primaryChanged(): void {
            root.previewColourLock = false;
        }
        function onM3surfaceChanged(): void {
            root.previewColourLock = false;
        }
    }

    Timer {
        id: lockTimeout

        interval: 15000 // same colours (or theming off): don't keep the preview forever
        onTriggered: root.previewColourLock = false
    }

    Timer {
        id: previewDebounce

        interval: 120 // scrolling through the list only computes the one it stops on
        onTriggered: {
            previewProc.running = false;
            // caelestia-cli prints the scheme it would make (current mode and variant); without it, matugen dry run
            previewProc.command = Colours.cliAvailable ? ["caelestia", "wallpaper", "-p", root.previewPath, ...(GlobalConfig.services.smartScheme ? [] : ["--no-smart"])] : [Quickshell.shellPath("modules/caelestia/utils/scripts/wallpreview.sh"), root.previewPath, Colours.currentLight ? "light" : "dark"];
            previewProc.running = true;
        }
    }

    Process {
        id: previewProc

        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.showPreview || !text)
                    return;
                try {
                    if (Colours.cliAvailable)
                        Colours.load(text, true);
                    else
                        Colours.loadPreview(text, Colours.currentLight);
                    Colours.showPreview = true;
                } catch (e) {
                    // cut off by a newer preview (fast scrolling): its own result follows
                }
            }
        }
    }

    list: wallpapers.entries
    key: "relativePath"
    useFuzzy: GlobalConfig.launcher.useFuzzy.wallpapers
    extraOpts: useFuzzy ? ({}) : ({
            forward: false
        })

    IpcHandler {
        function get(): string {
            return root.actualCurrent;
        }

        function set(path: string): void {
            root.setWallpaper(path);
        }

        function list(): string {
            return root.list.map(w => w.path).join("\n");
        }

        // caelestia4 (upstream #2210): forget one workspace's wallpaper, or all of them
        function clearWorkspace(name: string): void {
            if (!PersistentState.workspaceWallpapers.hasOwnProperty(name))
                return;
            const walls = Object.assign({}, PersistentState.workspaceWallpapers);
            delete walls[name];
            PersistentState.workspaceWallpapers = walls;
        }

        function clearWorkspaces(): void {
            PersistentState.workspaceWallpapers = {};
        }

        target: "wallpaper" // end-4 uses "wallpapers"/"wallpaperSelector"; no clash
    }

    FileSystemModel {
        id: wallpapers

        recursive: true
        path: Paths.wallsdir
        filter: FileSystemModel.Images | FileSystemModel.Videos // videos too (upstream d6cc0d5d); applying one goes to mpvpaper
    }
}
