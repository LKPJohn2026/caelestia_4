pragma Singleton

// caelestia4 ADAPTER: GpuTurn
// One heavy app at a time on the graphics card (Nexus > Power & idle, caelestia.games.oneHeavyApp): what the status row
// there shows. Nothing here decides anything. Who has the card is decided by a lock that the gpu-turn command and the
// watcher hold (scripts/caelestia4/gpu-turn.py, gpu-turn-watch.py); the watcher writes what it sees to state.json in
// $XDG_RUNTIME_DIR/caelestia4/gpu-turn at each look, and this says what that file says.
//   The file is watched, and only while the switch is on and something shows it (`shown`, counted by the rows). Then one
// timer runs too: the watcher writes every 3 seconds, so a state older than 15 seconds means it isn't running, and no
// file change tells that. With the switch off, or with Nexus closed, nothing is read and nothing runs.
//   The watcher writes its first state a few seconds after its start. So for 10 seconds after the switch is turned on
// the row says nothing until that state comes (`starting`): "isn't running" in red, each time the switch is turned on,
// would be a false alarm.
//   Names of apps in the file are window and program names, which any program chooses: they are shown as plain text,
// without control characters and cut at 60 characters.

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.modules.common as E4C // caelestia4: keep (the two switches are end-4 options)

Singleton {
    id: root

    readonly property bool wanted: E4C.Config.ready && E4C.Config.options.caelestia.games.oneHeavyApp
    readonly property bool fansWanted: wanted && E4C.Config.options.caelestia.games.fansFull

    // How many rows show it now (each adds one while it is there)
    property int shown: 0
    readonly property bool watching: wanted && shown > 0

    readonly property string folder: {
        const run = Quickshell.env("XDG_RUNTIME_DIR");
        return run ? `${run}/caelestia4/gpu-turn` : "";
    }
    readonly property string statePath: folder ? `${folder}/state.json` : ""
    // The root part's stamp (tools/fans-full-setup.sh): there while the fans are set up
    readonly property string fansStamp: "/usr/local/lib/caelestia4/fans-full.stamp"
    // The state as last read, null for none or one that isn't whole
    property var state: null
    property real now: Date.now()
    property int staleSeconds: 15
    // The watcher wrote within the last 15 seconds. (A clock set back makes the state look new for a while, not old)
    readonly property bool running: watching && state !== null && now / 1000 - state.at <= staleSeconds
    // The switch was only just turned on, and no new state came since: too early to say that the watcher isn't running
    // (the state of an earlier watcher may still lie there). Over with the first new state, and when the time is up. A
    // row that comes later than that, when Nexus is opened, says at once what is so
    property int startSeconds: 10
    property real wantedAt: 0
    property bool fresh: false
    readonly property bool starting: watching && !fresh && now >= wantedAt && now - wantedAt < startSeconds * 1000

    readonly property var heavy: running ? state.heavy : []
    readonly property var waiting: running ? state.waiting : []
    // Who has the card: the lock's holder, else the oldest heavy app the watcher saw
    readonly property string user: !running ? "" : state.holder ? state.holder.name : heavy.length > 0 ? heavy[0].name : ""
    readonly property string fans: running ? state.fans.state : ""
    // Unknown until the stamp was looked for once, so that "not set up" never shows for a moment where it is set up
    readonly property bool fansMissing: stamp.known && !stamp.there

    readonly property string usingText: {
        if (starting)
            return "";
        if (!running)
            return Tr.tr("The watcher isn't running: nothing is held back");
        if (!user)
            return Tr.tr("Nothing heavy is running");
        if (waiting.length > 0)
            return Tr.tr("%1 is using it, %2 is waiting").arg(user).arg(waiting.join(", "));
        return Tr.tr("%1 is using it").arg(user);
    }

    // Empty with the second switch off: the fans are left alone then, so there is nothing to say
    readonly property string fansText: {
        if (!fansWanted)
            return "";
        // The watcher says so too, by the socket, also with nothing heavy running. The stamp is for when that says nothing:
        // the watcher isn't running, or a setup that was broken off left the socket without the stamp
        if (fans === "not-set-up" || (fansMissing && (fans === "" || fans === "off" || fans === "soon")))
            return Tr.tr("Fans: not set up. Run once: %1").arg(setupCommand);
        if (fans === "full")
            return Tr.tr("Fans: full speed");
        if (fans === "partial") {
            // Only these two reasons mean the board's fans were left alone on purpose. Any other is a fan that should
            // have gone up and didn't
            const why = state.fans.why;
            return why === "driver" || why === "no-lease" ? Tr.tr("Fans: only the graphics card's. The fan driver doesn't know this board yet") : Tr.tr("Fans: couldn't be set");
        }
        if (fans === "failed")
            return Tr.tr("Fans: couldn't be set");
        return running ? Tr.tr("Fans: normal") : "";
    }

    // With the clone's folder where it is known (where tools/install-main.sh was last run from), so that it can be
    // pasted into any terminal. Asked for only while the fans' switch is on: the first look at SystemUpdates makes it, and
    // it then checks for updates over the network, now and every 2 hours
    readonly property string setupCommand: {
        const clone = fansWanted ? SystemUpdates.caelestia4.path ?? "" : "";
        return clone ? `sudo '${clone}/tools/fans-full-setup.sh' enable` : "sudo tools/fans-full-setup.sh enable";
    }

    // A name from the file, safe to show: one line, no control characters, 60 characters at most
    function clean(name: var): string {
        if (typeof name !== "string")
            return "";
        const s = name.replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029\u202a-\u202e\u2066-\u2069]/g, " ").replace(/ +/g, " ").trim();
        return Array.from(s).slice(0, 60).join("");
    }

    // state.json as the watcher writes it, {"v":1,"at":EPOCH,"holder":{...}|null,"heavy":[{...}],"waiting":["name"],
    // "ollama":"open"|"paused","fans":{"state","gpu":[full,all],"board":[full,all],"why"}}: only what is shown is kept.
    // A part that isn't of the agreed kind makes the whole state none, so that half a state is never shown as a whole
    // one; an app without a name is still an app, and shows as "?"
    function parse(text: string): var {
        try {
            const s = JSON.parse(text);
            if (!s || typeof s !== "object" || s.v !== 1 || typeof s.at !== "number" || !isFinite(s.at))
                return null;
            const isJob = e => e !== null && typeof e === "object" && !(e instanceof Array);
            const named = name => root.clean(name) || "?";
            if (s.holder !== null && !isJob(s.holder))
                return null;
            if (!(s.heavy instanceof Array) || !s.heavy.every(isJob))
                return null;
            if (!(s.waiting instanceof Array) || !s.waiting.every(name => typeof name === "string"))
                return null;
            const f = s.fans;
            if (!isJob(f) || !["off", "soon", "full", "partial", "not-set-up", "failed"].includes(f.state))
                return null;
            return {
                at: s.at,
                holder: s.holder ? {
                    name: named(s.holder.name)
                } : null,
                heavy: s.heavy.map(job => ({
                            name: named(job.name)
                        })),
                waiting: s.waiting.map(named),
                fans: {
                    state: f.state,
                    why: typeof f.why === "string" ? f.why : ""
                }
            };
        } catch (e) {}
        return null;
    }

    function take(next: var): void {
        now = Date.now();
        if (next !== null && now / 1000 - next.at <= staleSeconds)
            fresh = true;
        state = next;
    }

    // A fresh look at both files: a folder that wasn't there when the watch was set isn't watched
    function look(): void {
        now = Date.now();
        if (watching)
            file.reload();
        stamp.reload();
    }

    onWatchingChanged: {
        if (watching)
            look();
        else
            state = null;
    }

    // (Not for the value it has when this is made: a switch that was on all along isn't one that was just turned on)
    onWantedChanged: {
        if (wanted) {
            fresh = false;
            wantedAt = Date.now();
            now = wantedAt;
        }
    }

    // Only while the row waits for the watcher's first state: when that time is up
    Timer {
        interval: 1000
        repeat: true
        running: root.starting
        onTriggered: root.now = Date.now()
    }

    // Only while it is shown with the switch on. Every 3 seconds, as the watcher writes: the age of the state for the
    // "isn't running" line, and a read where the watch said nothing for two of the watcher's looks (its folder is made
    // by the watcher, so it may be newer than the watch). Never on its own account while the switch is off
    Timer {
        interval: 3000
        repeat: true
        running: root.watching
        onTriggered: {
            root.now = Date.now();
            if (root.state === null || root.now / 1000 - root.state.at > 6)
                file.reload();
            // Set up while the page is open: its folder is new, so no watch tells
            if (root.fansMissing)
                stamp.reload();
        }
    }

    FileView {
        id: file

        path: root.watching ? root.statePath : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.take(root.parse(text()))
        onLoadFailed: root.take(null)
    }

    FileView {
        id: stamp

        property bool there
        property bool known

        path: root.fansWanted && root.shown > 0 ? root.fansStamp : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            there = true;
            known = true;
        }
        onLoadFailed: {
            there = false;
            known = true;
        }
    }
}
