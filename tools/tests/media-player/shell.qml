// caelestia4: which player the media keys control (tools/tests/media-player/run.sh): the real Players.qml and
// MprisController.qml with real MPRIS players on a D-Bus of the test's own (players.cpp). The keys' shortcuts are pressed
// through a stub of CustomShortcut.qml, so their real handlers run. Every step waits for what it needs, never for a time
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs
import qs.modules.common
import qs.modules.caelestia.adapters
import qs.services

ShellRoot {
    id: root

    property int at: 0
    property int fails: 0
    property var calls: []
    property real since: Date.now()

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }
    function tell(what) {
        driver.write(JSON.stringify(what) + "\n");
    }
    function player(name) {
        return Mpris.players.values.find(p => p.identity === name) ?? null;
    }
    function playing(name) {
        return player(name)?.isPlaying ?? false;
    }
    // Both sides of the shell name the same player
    function shown() {
        const a = Players.active, b = MprisController.activePlayer;
        return a === b ? a?.identity ?? "none" : `${a?.identity} and ${b?.identity}`;
    }
    function press(key) {
        root.calls = [];
        Shortcuts.all[key].pressed();
    }
    readonly property bool called: calls.length > 0

    property var plan: [
        { what: "the browser is there first, paused", run: () => { Players.list; root.tell({ add: "Browser" }); } },
        { wait: () => root.player("Browser"), run: () => {
            root.check(root.shown() === "Browser", "one player: shown: " + root.shown());
            root.tell({ add: "Music", status: "Playing", length: 200 });
        } },
        { wait: () => root.playing("Music"), run: () => {
            root.check(root.shown() === "Music", "the one that plays is shown, not the first one: " + root.shown());
            root.press("mediaToggle");
        } },
        { wait: () => root.called && !root.playing("Music"), run: () => {
            root.check(root.calls.join() === "Music Pause", "Play/pause pauses it: " + root.calls.join());
            root.check(root.shown() === "Music", "and it stays the one shown: " + root.shown());
            root.press("mediaToggle");
        } },
        { wait: () => root.called && root.playing("Music"), run: () => {
            root.check(root.calls.join() === "Music Play", "pressed again: the same one plays on: " + root.calls.join());
            root.press("mediaPrev");
        } },
        { wait: () => root.called, run: () => {
            root.check(root.calls.join() === "Music Previous", "Previous: " + root.calls.join());
            root.press("mediaNext");
        } },
        { wait: () => root.called, run: () => {
            root.check(root.calls.join() === "Music Next", "Next: " + root.calls.join());
            root.tell({ set: "Browser", status: "Playing" });
        } },
        // A video in a tab: shown while it is the last one started; once it stops, the music that still plays is back
        { wait: () => root.playing("Browser"), run: () => {
            root.check(root.shown() === "Browser", "the last one started: " + root.shown());
            root.tell({ set: "Browser", status: "Paused" });
        } },
        { wait: () => !root.playing("Browser"), run: () => {
            root.check(root.shown() === "Music", "it stops while another one plays: that one: " + root.shown());
            root.press("mediaToggle");
        } },
        { wait: () => root.called && !root.playing("Music"), run: () => {
            root.check(root.calls.join() === "Music Pause", "and the keys follow: " + root.calls.join());
            root.tell({ set: "Music", status: "Playing" });
        } },
        { wait: () => root.playing("Music"), run: () => root.tell({ set: "Browser", status: "Playing" }) },
        // The other way round: the one that isn't shown stops
        { wait: () => root.playing("Browser"), run: () => {
            root.check(root.shown() === "Browser", "started again: " + root.shown());
            root.tell({ set: "Music", status: "Paused" });
        } },
        { wait: () => !root.playing("Music"), run: () => {
            root.check(root.shown() === "Browser", "one that stops doesn't take the place of one that plays: " + root.shown());
            root.tell({ add: "Copy", bus: "playerctld", status: "Playing" });
        } },
        { wait: () => root.playing("Copy"), run: () => {
            root.check(root.shown() === "Browser", "playerctld's copy of a player is never the one: " + root.shown());
            root.tell({ quit: "Copy" });
        } },
        { wait: () => !root.player("Copy"), run: () => root.tell({ set: "Music", status: "Playing" }) },
        { wait: () => root.playing("Music"), run: () => root.tell({ quit: "Music" }) },
        { wait: () => !root.player("Music"), run: () => {
            root.check(root.shown() === "Browser", "closed while it plays: the other one that plays: " + root.shown());
            // A player that can't skip: Next goes to its end
            root.tell({ add: "Film", status: "Playing", canNext: false, length: 100.6 });
        } },
        { wait: () => root.playing("Film") && root.player("Film").lengthSupported, run: () => root.press("mediaNext") },
        { wait: () => root.called, run: () => {
            root.check(root.calls.join() === "Film SetPosition 100", "Next where there is none: the end: " + root.calls.join());
            root.tell({ add: "Live", status: "Playing", canNext: false, length: 9223372036854 });
        } },
        { wait: () => root.playing("Live"), run: () => {
            root.press("mediaNext");
            root.press("mediaToggle");
        } },
        { wait: () => root.called, run: () => {
            root.check(root.calls.join() === "Live Pause", "a live stream has no end to go to: " + root.calls.join());
            // The user's choice: the Default player (ServiceLoader hands it to MprisController), then one picked
            Config.options.bar.media.preferredPlayer = "Film";
            root.check(root.shown() === "Film", "the Default player comes before the last one started: " + root.shown());
            Players.manualActive = root.player("Browser");
            root.check(root.shown() === "Browser", "and one picked on the dashboard before that: " + root.shown());
            root.press("mediaToggle");
        } },
        { wait: () => root.called, run: () => {
            root.check(root.calls.join() === "Browser Pause", "the keys follow it: " + root.calls.join());
            root.tell({ quit: "Browser" });
        } },
        { wait: () => !root.player("Browser"), run: () => {
            root.check(root.shown() === "Film", "the picked one is gone: the Default player again: " + root.shown());
            for (const name of ["Film", "Live"])
                root.tell({ quit: name });
        } },
        { wait: () => Mpris.players.values.length === 0, run: () => {
            root.check(root.shown() === "none", "no player: none: " + root.shown());
            for (const key of ["mediaToggle", "mediaNext", "mediaPrev"])
                root.press(key);
        } }
    ]

    Process {
        id: driver
        running: true
        stdinEnabled: true
        command: [Quickshell.env("PLAYERS")]
        stdout: SplitParser {
            onRead: line => root.calls = [...root.calls, line.replace(/^CALL /, "")]
        }
    }

    Timer {
        interval: 20
        repeat: true
        running: true
        onTriggered: {
            const step = root.plan[root.at];
            if (step?.wait && !step.wait()) {
                if (Date.now() - root.since < 30000) // only so that a failure ends
                    return;
                root.check(false, `step ${root.at} never came: shown ${root.shown()}, calls ${root.calls.join()}`);
                root.at = root.plan.length;
            }
            if (root.at >= root.plan.length) {
                running = false;
                console.log("LOOP DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            try {
                step.run();
            } catch (e) {
                root.check(false, `step ${root.at}: ${e}`);
            }
            root.at += 1;
            root.since = Date.now();
        }
    }
}
