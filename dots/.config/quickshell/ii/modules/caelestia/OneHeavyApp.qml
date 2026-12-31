import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common as E4C // caelestia4: keep

// caelestia4: Nexus > Power & idle > One heavy app at a time (caelestia.games.oneHeavyApp, off by default). The work is
// done outside the shell, by the watcher (scripts/caelestia4/gpu-turn-watch.py, the user unit
// caelestia4-gpu-turn.service) and the gpu-turn command, so that a restart of the shell never drops a turn or the fans.
// This only starts that unit while the switch is on and stops it while it is off, once the settings are read: the unit
// has no [Install] part, so nothing else starts it. Stopping also at the shell's start, with the switch off: the unit
// may still run from before the switch was turned off in the file. The second switch (fansFull) is read by the watcher
// itself.
//   A start that fails (no systemd, the unit not installed yet) changes nothing for anyone: nothing is held back then,
// and Nexus says that the watcher isn't running.
Scope {
    id: root

    readonly property string unit: "caelestia4-gpu-turn.service"
    readonly property bool ready: E4C.Config.ready
    readonly property bool wanted: ready && E4C.Config.options.caelestia.games.oneHeavyApp
    // What systemd was last asked for: "" nothing yet, else "start" or "stop"
    property string asked

    // One request at a time, and the last choice wins: a switch flipped twice while systemctl runs ends as it was left.
    // The option is read here, not taken from `wanted`: at the moment the settings become ready, `wanted` may still
    // hold what it was before, and a shell that starts with the switch on would first ask for a stop
    function apply(): void {
        if (!E4C.Config.ready || proc.running)
            return;
        const verb = E4C.Config.options.caelestia.games.oneHeavyApp ? "start" : "stop";
        if (verb === asked)
            return;
        asked = verb;
        // --no-block: the unit says when it is ready, and nothing here waits for that
        proc.command = ["systemctl", "--user", "--no-block", verb, unit];
        proc.running = true;
    }

    // Later: once everything that changes with the settings file has changed
    onWantedChanged: Qt.callLater(root.apply)
    onReadyChanged: Qt.callLater(root.apply)
    Component.onCompleted: Qt.callLater(root.apply)

    Process {
        id: proc

        stderr: StdioCollector {
            id: err
        }
        onExited: code => {
            // Stopping a unit that isn't installed fails too, and means nothing
            if (code !== 0 && root.asked === "start")
                console.warn(`OneHeavyApp: systemctl --user start ${root.unit} failed (${code}): ${err.text.trim()}`);
            Qt.callLater(root.apply);
        }
    }
}
