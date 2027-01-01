pragma Singleton

// caelestia4 ADAPTER: Recorder
// Backed by end-4's scripts/videos/record.sh (now gpu-screen-recorder, like `caelestia record`)
// (caelestia-cli is not installed). record.sh toggles: running it while recording stops it.
// Contract used by Caelestia UI: running, paused, elapsed, start(extraArgs), stop(), togglePause().
// Caelestia args -> record.sh args:
//   []            full screen          -> --fullscreen
//   ["-r"]        region               -> (none; record.sh asks for a region with slurp)
//   ["-s"]        full screen + sound  -> --fullscreen --sound
//   ["-sr"/"-rs"] region + sound       -> --sound
// Pause: record.sh --pause (SIGUSR2 to gpu-screen-recorder); the paused state is a marker file the script keeps
// in $XDG_RUNTIME_DIR, watched here with a FileView.
// Polling (scripts/caelestia4/own-pids.sh: only the recording record.sh started) only runs while someone can see or
// needs the state: the recorder card is open (refCount, from its Ref), a recording is running (to count elapsed and
// notice the stop), or a start was asked for in the last minute (slurp may take a while). There is no idle poll: the
// bar shows a recording however it was started (keybind, overlay, region selector), so record.sh says when one starts
// (`qs ipc call recorder check`), and one that already runs when the shell starts is looked for once. Its elapsed time
// is then taken from the process age (ps etimes).

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/videos/record.sh")
    readonly property string ownPids: Quickshell.shellPath("scripts/caelestia4/own-pids.sh")
    property int refCount: 0 // recorder cards open (components/misc/Ref)
    property bool running: false
    property bool paused: false
    property bool pausedMarker: false // the marker file exists
    property bool startPending: false // a start was just asked for, until it runs or startTimeout ends
    readonly property bool active: refCount > 0 || running || startPending
    readonly property string pausedFile: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/caelestia4-recording-paused`
    property real elapsed: 0

    function mapArgs(extraArgs: var): list<string> {
        const a = (extraArgs ?? []).join("");
        const region = a.includes("r");
        const sound = a.includes("s");
        const out = [];
        if (!region)
            out.push("--fullscreen");
        if (sound)
            out.push("--sound");
        return out;
    }

    function start(extraArgs = []): void {
        if (running)
            return;
        Quickshell.execDetached(["bash", root.script, ...mapArgs(extraArgs)]);
        startPending = true;
        startTimeout.restart();
        pollTimer.restart();
    }

    function stop(): void {
        if (!running)
            return;
        Quickshell.execDetached(["bash", root.script]);
        pollTimer.restart();
    }

    function togglePause(): void {
        if (!running)
            return;
        Quickshell.execDetached(["bash", root.script, "--pause"]);
        root.paused = !root.paused; // optimistic; the marker file watch confirms it
    }

    function check(): void {
        checkProc.running = true;
    }

    // "1:05", "1:02:05"
    function clock(seconds: real): string {
        const two = n => n.toString().padStart(2, "0");
        const hours = Math.floor(seconds / 3600), mins = Math.floor(seconds % 3600 / 60), secs = Math.floor(seconds % 60);
        return hours > 0 ? `${hours}:${two(mins)}:${two(secs)}` : `${mins}:${two(secs)}`;
    }

    function updatePaused(): void {
        paused = running && pausedMarker;
    }

    onRunningChanged: {
        if (running) {
            elapsed = 0;
            // Started from here: count from detection, as before. Found already running (started elsewhere while
            // nothing polled): count from when it really started.
            if (!startPending)
                ageProc.running = true;
            startPending = false;
        }
        updatePaused();
    }
    onPausedMarkerChanged: updatePaused()
    Component.onCompleted: check()

    IpcHandler {
        target: "recorder"

        function check(): void {
            root.check();
        }

        function isRecording(): bool {
            return root.running;
        }
    }

    Timer {
        id: pollTimer

        interval: root.running ? 1000 : 2000
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (root.running && !root.paused)
                root.elapsed += interval / 1000;
            checkProc.running = true;
        }
    }

    Timer {
        id: startTimeout

        interval: 60000
        onTriggered: root.startPending = false
    }

    Process {
        id: checkProc

        // Only the recording record.sh started: a recorder or instant replay the user runs beside it is none of the
        // shell's to show, pause or stop
        command: ["bash", root.ownPids, "recorder"]
        onExited: code => root.running = code === 0
    }

    // Age in seconds of that recording (the oldest, should there be two), once per recording found
    Process {
        id: ageProc

        command: ["sh", "-c", 'pids=$(bash "$1" recorder) && ps -o etimes= -p "$(echo "$pids" | paste -sd,)"', "sh", root.ownPids]
        stdout: StdioCollector {
            onStreamFinished: {
                let age = -1;
                for (const line of text.split("\n")) {
                    if (/^\s*\d+\s*$/.test(line))
                        age = Math.max(age, parseInt(line));
                }
                if (age >= 0 && root.running)
                    root.elapsed = age;
            }
        }
    }

    // Only watched while active; an empty path drops the watch on $XDG_RUNTIME_DIR
    FileView {
        path: root.active ? root.pausedFile : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.pausedMarker = true
        onLoadFailed: root.pausedMarker = false
    }
}
