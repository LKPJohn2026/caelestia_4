pragma Singleton

import QtQuick
import qs.modules.common
import qs.modules.caelestia.adapters as CA
import Quickshell
import Quickshell.Io
import "wallpaperTone.js" as Tone

/**
 * caelestia4: which part of the wallpaper is its subject, a person or an object, for the desktop clock to stand behind
 * (Nexus > Wallpaper & style > Desktop > Clock, background.depth, off by default). scripts/caelestia4/subject-cut.py
 * finds it, once for each picture; this starts it for what the screens show and reads its index.
 * modules/caelestia/background/SubjectMask.qml and ClockBehindSubject.qml draw with it.
 * The script needs a model that isn't shipped. It is downloaded by getModel() alone, which only Nexus calls, after asking:
 * the option set any other way (config file, assistant, profile) downloads nothing, and the clock stays as it is.
 * Off, nothing runs and nothing is read.
 */
Singleton {
    id: root

    readonly property var options: Config.options.background.depth
    readonly property bool enabled: Config.ready && options.enable

    // The model: "" not looked at yet, "none", "there"
    property string model: ""
    readonly property bool downloading: (modelProc.running && modelProc.task === "get") || modelProc.next === "get"
    property string downloadError: "" // "", "failed", "wrong" (not the file that was expected)

    property var entries: ({}) // the script's index: picture -> {ok, reason, mask, cover, cells, width, height}
    property bool broken: false // the script itself failed the last time
    // screen name -> what its clock makes of the subject there: "behind", "front" (it would hide too much of the clock)
    // or "apart". From ClockBehindSubject.qml, for Nexus to say
    property var verdicts: ({}) // {by: the clock, verdict}

    // What the screens show, as the script gets it: the original for a copy that looks the same, but the copy itself when
    // it is framed differently. Not what is only looked at in the launcher, a video's first frame or the stand-in picture
    readonly property list<string> wanted: enabled ? [...new Set(CA.Wallpapers.shownWalls.filter(p => !leftOut(p)).map(p => pictureOf(CA.Wallpapers.displayPath(p))))] : []
    // Not while a game runs or copies for the screens are being made (another framing would be another picture): after that
    readonly property bool mayRun: enabled && model !== "none" && !CA.GameMode.enabled && !CA.Wallpapers.fitting && wanted.length > 0
    readonly property string work: mayRun ? JSON.stringify(wanted) : ""
    property int delay: 500 // a few wallpapers picked in a row: only the last
    property string doneWork // what the script went through last
    readonly property bool upToDate: work !== "" && work === doneWork

    // (also when it came another way, by hand for one: the download that failed before is no news any more)
    onModelChanged: {
        if (model === "there")
            downloadError = "";
    }

    onWorkChanged: {
        if (work)
            startTimer.restart();
        else
            startTimer.stop();
    }

    function pictureOf(path: string): string {
        return CA.Wallpapers.copyOf[path] ?? path;
    }

    function leftOut(path: string): bool {
        return options.skip.includes(CA.Wallpapers.originalOf(path));
    }

    function leaveOut(path: string, out: bool): void {
        const original = CA.Wallpapers.originalOf(path);
        const others = [...options.skip].filter(p => p !== original);
        options.skip = out ? others.concat(original) : others;
    }

    // The subject of a shown picture, when it has one to stand behind; else null
    function entryFor(path: string): var {
        if (!enabled || !path || leftOut(path))
            return null;
        const entry = entries[pictureOf(path)];
        return entry?.ok ? entry : null;
    }

    // What there is to say about a shown picture: "off", "no-model", "left-out", "working", "ready", "refused", "video" or
    // "failed"
    function stateOf(path: string): string {
        if (!enabled)
            return "off";
        if (model === "none")
            return "no-model";
        // (its own path until its first frame is there)
        if (CA.Wallpapers.isVideo && (path === CA.Wallpapers.end4Thumbnail || path === CA.Wallpapers.end4Current))
            return "video";
        if (leftOut(path))
            return "left-out";
        const entry = entries[pictureOf(path)];
        if (entry)
            return entry.ok ? "ready" : entry.reason === "video" ? "video" : entry.reason === "unreadable" ? "failed" : "refused";
        if (broken)
            return "failed";
        // (done, and still nothing: the stand-in picture, which is never looked at)
        return !path || path === CA.Wallpapers.fallback || upToDate ? "refused" : "working";
    }

    // The mask's coarse grid as wallpaperTone.js' patch() takes it
    function coverOf(entry: var): var {
        return entry?.cover ? { width: entry.width, height: entry.height, cols: entry.cells, rows: entry.cells, cells: entry.cover } : null;
    }

    // The share of a rectangle of the box the picture fills that its subject takes
    function hides(entry: var, boxWidth: real, boxHeight: real, x: real, y: real, width: real, height: real): real {
        return Tone.hides(coverOf(entry), boxWidth, boxHeight, x, y, width, height);
    }

    // The most it may take of one of `count` pieces side by side in it, a time's digits
    function hidesOne(entry: var, boxWidth: real, boxHeight: real, x: real, y: real, width: real, height: real, count: int): real {
        return Tone.hidesOne(coverOf(entry), boxWidth, boxHeight, x, y, width, height, count);
    }

    // (one clock goes after the next has come when the style is changed: its last word doesn't count then)
    function report(screen: string, by: Item, verdict: string): void {
        if (!screen || (!verdict && verdicts[screen]?.by !== by))
            return;
        const all = Object.assign({}, verdicts);
        if (verdict)
            all[screen] = { by: by, verdict: verdict };
        else
            delete all[screen];
        verdicts = all;
    }

    // Is the model there? (Nexus, when its page opens)
    function checkModel(): void {
        runModel("check");
    }

    // After the user said yes. Turns the option on when it is there
    function getModel(): void {
        downloadError = "";
        runModel("get");
    }

    // With every mask; turns the option off
    function removeModel(): void {
        options.enable = false;
        entries = {};
        runModel("remove");
    }

    function runModel(task: string): void {
        if (modelProc.running) {
            if (task !== "check") // (what is running says as much)
                modelProc.next = task;
            return;
        }
        modelProc.task = task;
        modelProc.command = ["python3", Quickshell.shellPath("scripts/caelestia4/subject-cut.py"), `--${task}-model`];
        modelProc.running = true;
    }

    function readIndex(): void {
        try {
            entries = JSON.parse(index.text()).walls ?? {};
        } catch (e) {
            // not there yet
        }
    }

    Process {
        id: modelProc

        property string task
        property string next // asked for while another was running

        onExited: code => {
            if (task === "remove") {
                root.model = "none";
            } else if (code === 0) {
                root.model = "there";
                if (task === "get")
                    root.options.enable = true;
            } else if (task === "check") {
                root.model = "none";
            } else {
                root.model = "none";
                root.downloadError = code === 3 ? "wrong" : "failed";
            }
            const then = next;
            next = "";
            if (then)
                Qt.callLater(root.runModel, then);
        }
    }

    Timer {
        id: startTimer

        interval: root.delay
        onTriggered: {
            if (cutProc.running) {
                cutProc.again = true;
                return;
            }
            cutProc.its = root.work;
            cutProc.command = [Quickshell.shellPath("scripts/caelestia4/subject-cut-venv.sh"), ...root.wanted];
            cutProc.running = true;
        }
    }

    Process {
        id: cutProc

        property bool again
        property string its // the work it was started for

        onExited: code => {
            root.broken = code !== 0 && code !== 4;
            root.doneWork = its;
            if (code === 4)
                root.model = "none";
            else if (code === 0)
                root.model = "there";
            index.reload();
            if (again) {
                again = false;
                if (root.work)
                    startTimer.restart();
            }
        }
    }

    FileView {
        id: index

        path: root.enabled ? `${Quickshell.env("XDG_CACHE_HOME") || `${Quickshell.env("HOME")}/.cache`}/caelestia4/subject/index.json` : ""
        watchChanges: true // each picture as soon as it is done
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.readIndex()
        onLoadFailed: root.entries = {}
    }
}
