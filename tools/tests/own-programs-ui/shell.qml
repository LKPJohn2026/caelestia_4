import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.caelestia.adapters

// Asked over IPC, looks with each of the shell's checks and says what they found; run.sh plays the programs and writes
// RegionCaelestia, RegionEnd4 and Players from the shell's own files
ShellRoot {
    id: root

    property string round
    property var found: ({})

    function got(what: string, value: var): void {
        found[what] = value;
        if (["region", "region-end4", "players"].every(k => found[k] !== undefined))
            settle.restart();
    }

    IpcHandler {
        target: "test"

        function look(round: string): void {
            root.round = round;
            root.found = {};
            Recorder.check();
            region.look();
            regionEnd4.look();
            players.look();
        }
    }

    RegionCaelestia { id: region; onAnswered: yes => root.got("region", yes) }
    RegionEnd4 { id: regionEnd4; onAnswered: yes => root.got("region-end4", yes) }
    Players { id: players; onAnswered: yes => root.got("players", yes) }

    // The adapter has no signal for "looked, and nothing changed", and asks for a recording's age after it found one
    Timer {
        id: settle
        interval: 2000
        onTriggered: console.log("ANSWERS", root.round, `recorder=${Recorder.running}`, `elapsed=${Math.round(Recorder.elapsed)}`,
            ...Object.keys(root.found).map(k => `${k}=${root.found[k]}`))
    }

    Component.onCompleted: console.log("TEST UP")
}
