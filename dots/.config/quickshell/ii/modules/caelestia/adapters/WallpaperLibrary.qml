pragma Singleton

// caelestia4: what is known about the wallpapers in the wallpaper folder besides their names: size and main colours,
// from the index scripts/caelestia4/wallpaper-index.py keeps in ~/.cache/caelestia4. Nothing is read, and the script
// doesn't run, until someone asks with want(): never at login and never on a timer.

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.caelestia.adapters
import "wallpaperlib.js" as Lib

Singleton {
    id: root

    property var index: ({}) // path -> {w, h, c: [colour names]}, or {e: 1} for a file that can't be read
    readonly property bool indexing: job.running
    property bool missingPillow
    property bool wanted

    // The screen the user is at, as it stands (0: unknown), for "My screen's shape"
    readonly property real screenRatio: Lib.ratioOf(Hypr.focusedMonitor?.lastIpcObject) || Lib.ratioOf(Quickshell.screens[0])

    // Bring the index up to date with the wallpaper folder. Files that are in it already cost next to nothing, so this is
    // asked each time the selector opens
    function want(): void {
        wanted = true;
        if (job.running || !Wallpapers.list.length) // (an empty list: not read yet, see below)
            return;
        job.input = JSON.stringify(Wallpapers.list.map(w => w.path));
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

        path: root.wanted ? `${Quickshell.env("XDG_CACHE_HOME") || `${Quickshell.env("HOME")}/.cache`}/caelestia4/wallpaper-index.json` : ""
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
