pragma Singleton

// caelestia4: what is known about the wallpapers besides their names.
// Size and main colours: from the index scripts/caelestia4/wallpaper-index.py keeps in ~/.cache/caelestia4. Nothing is
// read, and the script doesn't run, until someone asks with want(), or with look() for what is there already. That is the
// selector, and a wallpaper change that is due (services/WallpaperShuffle.qml): never at login.
// Favourites: a list of paths in ~/.local/state/quickshell/states.json (Persistent), from any folder. One whose file is
// gone (a drive that isn't there, a file moved away for a while) stays in the list and is only not shown.

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common as E4C // caelestia4: keep (Persistent)
import qs.modules.caelestia.adapters
import "wallpaperlib.js" as Lib

Singleton {
    id: root

    property var index: ({}) // path -> {w, h, c: [colour names]}, or {e: 1} for a file that can't be read
    readonly property bool indexing: job.running
    property bool missingPillow
    property bool wanted
    property bool looking

    // The index as it is, without bringing it up to date
    function look(): void {
        looking = true;
    }

    // The screen the user is at, as it stands (0: unknown), for "My screen's shape"
    readonly property real screenRatio: Lib.ratioOf(Hypr.focusedMonitor?.lastIpcObject) || Lib.ratioOf(Quickshell.screens[0])

    readonly property list<string> favourites: E4C.Persistent.states.wallpaper.favourites
    property list<string> missingFavourites
    readonly property list<string> shownFavourites: favourites.filter(p => !missingFavourites.includes(p))

    function isFavourite(path: string): bool {
        return favourites.includes(path);
    }

    function toggleFavourite(path: string): void {
        // (before states.json is read, a write would replace it)
        if (!path || !E4C.Persistent.ready)
            return;
        E4C.Persistent.states.wallpaper.favourites = Lib.toggled(favourites, path);
        if (wanted)
            want(); // one from another folder isn't in the index yet
    }

    // Asked by whoever is about to show them: nobody watches the files in between
    function checkFavourites(): void {
        checkProc.exec(["sh", "-c", 'for p; do [ -f "$p" ] || printf "%s\\0" "$p"; done', "sh", ...favourites]);
    }

    Process {
        id: checkProc

        stdout: StdioCollector {
            onStreamFinished: root.missingFavourites = text.split("\0").filter(p => p)
        }
    }

    // Bring the index up to date with the wallpaper folder and the favourites. Files that are in it already cost next to nothing, so this is
    // asked each time the selector opens
    function want(): void {
        wanted = true;
        if (job.running || !Wallpapers.list.length) // (an empty list: not read yet, see below)
            return;
        job.input = JSON.stringify([...new Set([...Wallpapers.list.map(w => w.path), ...favourites])]);
        job.stdinEnabled = true;
        job.running = true;
    }

    Connections {
        function onListChanged(): void {
            if (root.wanted && !Object.keys(root.index).length)
                root.want();
        }

        target: Wallpapers
    }

    Process {
        id: job

        property string input

        command: ["python3", "-I", Quickshell.shellPath("scripts/caelestia4/wallpaper-index.py")]
        onStarted: {
            write(input);
            input = "";
            stdinEnabled = false; // the end of the list
        }
        onExited: code => {
            root.missingPillow = code === 3;
            file.reload();
        }
    }

    FileView {
        id: file

        path: root.wanted || root.looking ? `${Quickshell.env("XDG_CACHE_HOME") || `${Quickshell.env("HOME")}/.cache`}/caelestia4/wallpaper-index.json` : ""
        watchChanges: true // the shapes, then the colours a hundred files at a time
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.index = JSON.parse(text()).walls ?? {};
            } catch (e) {
                // not an index: the script writes a new one
            }
        }
    }
}
