// caelestia4: Restart sound, from the shell's side, against a real PipeWire (see run.sh, whose systemctl plays the next
// case at each restart). `plan` runs in order: a step starts when its `wait` is true. Prints PASS/FAIL lines and
// "SOUND DONE fails=N"
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Caelestia
import qs.services
import qs.modules.caelestia
import qs.modules.caelestia.adapters

ShellRoot {
    id: root

    property int fails: 0
    property int at: 0
    property int told: 0 // aboutToRestart
    property var toasts: []
    property int oldId: -1

    readonly property var games: [
        { "class": "steam_app_1", "pid": 4242, "focusHistoryID": 1, "tags": [] },
        { "class": "browser", "pid": 5151, "focusHistoryID": 0, "tags": [] }]
    readonly property var gameFocused: [
        { "class": "steam_app_1", "pid": 4242, "focusHistoryID": 0, "tags": [] },
        { "class": "browser", "pid": 5151, "focusHistoryID": 1, "tags": [] }]

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }
    function stream(name) {
        return Pipewire.nodes.values.find(n => n.isStream && n.name === name && n.ready && n.audio) ?? null;
    }
    function allThere() {
        return Audio.sink?.ready && stream("game") && stream("voice") && stream("music");
    }
    // The toasts since the last look, "type title" each. A toast leaves the list by itself, so they are kept here
    function said() {
        const s = root.toasts.map(t => `${t.type} ${t.title}`).join(", ");
        root.toasts = [];
        return s;
    }

    // As in the real shell: Audio is there before Quickshell has reached PipeWire
    readonly property var early: Audio

    BackgroundMute { id: mute }

    Process { id: chooser }
    function choose(kind, name) {
        chooser.command = ["default", kind, name];
        chooser.running = true;
    }

    Connections {
        target: SoundRestart
        function onAboutToRestart() {
            root.told += 1;
        }
    }

    property var seen: []
    Connections {
        target: Toaster
        function onToastsChanged() {
            for (let i = 0; i < Toaster.toasts.length; i++) {
                const t = Toaster.toasts[i];
                if (!root.seen.includes(t)) {
                    root.seen = root.seen.concat([t]);
                    if (!t.title.includes("Config loaded")) // that one says when it wants
                        root.toasts = root.toasts.concat([{ "type": t.type, "title": t.title }]);
                }
            }
        }
    }

    property var plan: [
        { name: "the start", wait: () => root.allThere() && Audio.source?.ready, run: () => {
            root.check(Audio.sink.name === "out" && !SoundRestart.busy, "the output is there, nothing is under way");
            root.check(Audio.previousSinkName === "out" && root.said() === "", "it is remembered, without a message");
            root.stream("voice").audio.muted = true; // the user, before the game goes to the background
        } },
        { name: "muted by hand", wait: () => root.stream("voice").audio.muted, run: () => {
            HyprlandData.windowList = root.games;
        } },
        { name: "muted in the background", wait: () => root.stream("game").audio.muted && mute.mutedByUs[root.stream("game").id], run: () => {
            root.check(!mute.mutedByUs[root.stream("voice").id] && !root.stream("music").audio.muted, "only the game's other stream is muted by the shell");
            root.oldId = root.stream("game").id;
            root.said();
            SoundRestart.restart();
            root.check(SoundRestart.busy && root.told === 1, "restart(): under way, and it said so first");
            root.check(!root.stream("game").audio.muted && Object.keys(mute.mutedByUs).length === 0, "the game is unmuted at once");
            SoundRestart.restart();
            root.check(root.told === 1, "a second restart() meanwhile does nothing");
        } },
        { name: "restarted", wait: () => !SoundRestart.busy, run: () => {
            root.check(Audio.sink?.ready && Audio.sink.name === "out", "it is over once the new output is there");
            const s = root.said();
            root.check(s === `${Toast.Success} Sound restarted`, "one message, and none of a changed output: " + s);
        } },
        { name: "the game again", wait: () => root.allThere() && root.stream("voice").audio.muted && root.stream("game").audio.muted && mute.mutedByUs[root.stream("game").id], run: () => {
            root.check(!mute.mutedByUs[root.stream("voice").id], "the game is the shell's to unmute again, the user's stream isn't");
            HyprlandData.windowList = root.gameFocused;
        } },
        { name: "focused", wait: () => !root.stream("game").audio.muted, run: () => {
            root.check(root.stream("voice").audio.muted, "in front again: the game is heard, the user's stream stays muted");
            SoundRestart.restart(); // 2: it doesn't start again
        } },
        { name: "failed", wait: () => !SoundRestart.busy, run: () => {
            const s = root.said();
            root.check(s === `${Toast.Error} Couldn't restart sound`, "it doesn't start again: " + s);
            SoundRestart.restart(); // 3: no PipeWire on this computer
        } },
        { name: "no PipeWire", wait: () => !SoundRestart.busy, run: () => {
            const s = root.said();
            root.check(s === `${Toast.Error} Couldn't restart sound`, "a computer without PipeWire: " + s);
            root.check(SoundRestart.waitMs === 10000 && SoundRestart.settleMs === 2000, "an output has 10 s to come back, others than before 2 s to stay");
            SoundRestart.waitMs = SoundRestart.settleMs = 3600000;
            SoundRestart.restart(); // 4: the devices are found one after another
        } },
        { name: "Dummy Output", wait: () => Audio.sink?.ready && Audio.sink.name === "auto_null" && SoundRestart.waiting, run: () => {
            root.check(root.said() === "", "PulseAudio's Dummy Output isn't an output: it goes on waiting");
            root.choose("sink", "hdmi");
        } },
        { name: "the first device", wait: () => Audio.sink?.ready && Audio.sink.name === "hdmi", run: () => {
            root.check(SoundRestart.busy && root.said() === "", "another output than before: it waits whether that one stays");
            root.choose("source", "mic");
        } },
        { name: "the microphone", wait: () => Audio.source?.ready && Audio.source.name === "mic", run: () => {
            root.check(SoundRestart.busy && root.said() === "", "the microphone from before, but still another output");
            root.choose("sink", "out");
        } },
        { name: "all as before", wait: () => !SoundRestart.busy, run: () => {
            const s = root.said();
            root.check(s === `${Toast.Success} Sound restarted`, "all devices from before: over at once, and none is called a new one: " + s);
            SoundRestart.waitMs = 200;
            SoundRestart.restart(); // 5: only Dummy Output comes back
        } },
        { name: "only Dummy Output", wait: () => !SoundRestart.busy, run: () => {
            const s = root.said();
            root.check(Audio.sink?.name === "auto_null" && s === `${Toast.Warning} Sound restarted, but no output device is there yet`, "back with nothing but Dummy Output: " + s);
            SoundRestart.restart(); // 6: back without an output
        } },
        { name: "no output", wait: () => !SoundRestart.busy, run: () => {
            const s = root.said();
            root.check(s === `${Toast.Warning} Sound restarted, but no output device is there yet`, "back without an output: " + s);
            SoundRestart.waitMs = 3600000;
            SoundRestart.settleMs = 200;
            SoundRestart.restart(); // 7: back with another one
        } },
        { name: "another output", wait: () => !SoundRestart.busy && root.toasts.length > 1, run: () => {
            const s = root.said();
            root.check(s.includes("Sound restarted") && s.includes("Audio output changed") && Audio.sink.name === "other", "back with another output, which is said: " + s);
            console.log("SOUND DONE fails=" + root.fails);
            Qt.exit(root.fails > 0 ? 1 : 0);
        } }
    ]

    Timer {
        interval: 10
        repeat: true
        running: true
        onTriggered: {
            const step = root.plan[root.at];
            if (!step || (step.wait && !step.wait()))
                return;
            root.at += 1;
            console.log("AT " + step.name);
            step.run();
        }
    }
}
