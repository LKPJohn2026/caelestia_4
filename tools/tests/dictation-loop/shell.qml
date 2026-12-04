// caelestia4: services/Dictation.qml run for real, offscreen, against the stub voxtype (tools/tests/voxtype-stub) on
// PATH. A plan of steps, each waiting for the service's state, then acting. What the service ran is read back from the
// stub's argv.log ($VOXSTUB_DIR); the stub's settings are files there, changed between steps. Prints PASS/FAIL/NOTE
// lines and "LOOP DONE fails=N". Run by run.sh. Transcripts are compared, never printed.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

ShellRoot {
    id: root
    property int fails: 0
    property int at: 0
    property real since: Date.now()
    property var mark: ({})
    property var transcripts: []
    property var failures: []
    property var host: null
    readonly property string vox: Quickshell.env("VOXSTUB_DIR")
    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR")
    readonly property string dictDir: root.runDir + "/caelestia4-temp/dictation"
    readonly property var opts: Config.options.ai.dictation
    readonly property var startArgs: ["--no-osd", "--no-auto-submit", "--no-smart-auto-submit"]
    // Control characters (bell, escape, a bidi override), spaces around, a second line
    readonly property string dirty: "  TRANSCRIPT-MARKER hel\u0007lo\u001b wor\u202eld\nline two\t \n"
    readonly property string clean: "TRANSCRIPT-MARKER hello world\nline two"

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok) root.fails += 1;
    }
    function sh(argv) { shellCmd.out = ""; shellCmd.ended = false; shellCmd.exec(argv); }
    // Stub settings: set(name, value) writes $VOXSTUB_DIR/<name>; a null value removes it
    function set(pairs) {
        const script = 'd=$1; shift; while [ $# -gt 0 ]; do if [ "$2" = "-" ]; then rm -f "$d/$1"; '
            + 'else printf "%s" "$2" > "$d/$1"; fi; shift 2; done';
        const args = [];
        for (const k in pairs) args.push(k, pairs[k] === null ? "-" : pairs[k]);
        sh(["sh", "-c", script, "sh", root.vox].concat(args));
    }
    function status(cls) {
        sh(["sh", "-c", 'printf \'{"class": "%s"}\\n\' "$2" >> "$1/status"', "sh", root.vox, cls]);
    }
    // The stub's calls, each a list of arguments
    function readCalls() { sh(["cat", root.vox + "/argv.log"]); }
    function calls() {
        return shellCmd.out.split("\n").filter(l => l !== "").map(l => JSON.parse(l));
    }
    function same(a, b) { return JSON.stringify(a) === JSON.stringify(b); }
    function lastFail() { return root.failures[root.failures.length - 1]; }
    function lastText() { return root.transcripts[root.transcripts.length - 1]; }
    function startRecording() {
        root.mark.t = root.transcripts.length;
        root.mark.n = root.failures.length;
        Dictation.start();
    }

    Component {
        id: hostComponent
        DictationHost {}
    }

    Connections {
        target: Dictation
        function onTranscript(text) { root.transcripts = [...root.transcripts, text]; }
        function onFailed(key) { root.failures = [...root.failures, key]; }
        function onAvailableChanged() { if (Dictation.available) root.mark.availableAt = Date.now(); }
    }
    function overrideCheck() {
        sh(["sh", "-c", 'test -e "$1/output_mode_override" && echo written || echo none', "sh", root.vox]);
    }

    // A round with one result: start, recording, stop, then the expected failure key
    function resultRound(result, key) {
        return [
            { name: result + " set", wait: () => Dictation.phase === "idle",
                run: () => set({ "VOXSTUB_RESULT": result, "VOXSTUB_DELAY_MS": "150" }) },
            { name: result + " start", wait: () => shellCmd.ended, run: () => {
                root.mark.n = root.failures.length;
                root.mark.t = root.transcripts.length;
                check(Dictation.start(), result + ": started");
            } },
            { name: result + " stop", wait: () => Dictation.phase === "recording", run: () => Dictation.stop() },
            { name: result + " result", wait: () => root.failures.length > root.mark.n, run: () => {
                check(lastFail() === key, result + ": failed(" + key + "): " + lastFail());
                check(root.transcripts.length === root.mark.t, result + ": no transcript");
                check(Dictation.phase === "idle" && !Dictation.ours, result + ": back to idle");
            } },
        ];
    }

    property var plan: [
        // ---- off
        { name: "off", run: () => {
            check(!Dictation.enabled && !Dictation.available && Dictation.why === "off", "off: not available, why off");
            check(Dictation.start() === false, "off: start() refused");
            Dictation.toggle();
            Dictation.stop();
            Dictation.cancel();
        } },
        { name: "off log", wait: () => Date.now() - root.since > 800, run: () => readCalls() },
        { name: "off calls", wait: () => shellCmd.ended, run: () => {
            check(calls().length === 0, "off: no process run at all: " + calls().length);
            check(Dictation.phase === "idle", "off: still idle");
            set({ "VOXSTUB_DOWN": "1" });
        } },
        // ---- the probe: the daemon down, then back without a restart of the shell
        { name: "down", wait: () => shellCmd.ended, run: () => {
            root.mark.availableAt = 0;
            root.opts.enabled = true;
        } },
        { name: "down why", wait: () => Dictation.why === "daemon-down", run: () => {
            check(!Dictation.available, "daemon down: not available");
            check(!root.mark.availableAt, "never available meanwhile: status exits 0 with class stopped, read as down");
            readCalls();
        } },
        { name: "down calls", wait: () => shellCmd.ended, run: () => {
            const c = calls();
            check(same(c[0], ["record", "stop", "--help"]) && same(c[1], ["status", "--format", "json"]),
                "probe: `record stop --help`, then `status --format json`: " + JSON.stringify(c.slice(0, 2)));
            set({ "VOXSTUB_DOWN": null });
        } },
        { name: "back up", wait: () => Dictation.available, run: () => {
            check(Dictation.why === "", "daemon back: available again, without a restart, why empty");
            check(Dictation.daemonState === "idle", "daemon back: state idle from the follow: "
                + Dictation.daemonState);
        } },
        // ---- too old: no --wait in the help
        { name: "too old set", run: () => set({ "VOXSTUB_NOWAIT": "1" }) },
        { name: "too old", wait: () => shellCmd.ended, run: () => {
            root.opts.enabled = false;
            check(Dictation.why === "off" && !Dictation.available, "switched off: off");
            root.opts.enabled = true;
        } },
        { name: "too old why", wait: () => Dictation.why === "too-old", run: () => {
            check(!Dictation.available, "too old: not available");
            root.mark.n = root.failures.length;
            check(Dictation.start(), "too old: start() probes again");
        } },
        { name: "too old start", wait: () => root.failures.length > root.mark.n && Dictation.phase === "idle",
            run: () => {
            check(lastFail() === "too-old", "too old: the start fails with too-old");
            readCalls();
        } },
        { name: "too old calls", wait: () => shellCmd.ended, run: () => {
            check(!calls().some(c => c[0] === "record" && c[1] === "start"), "too old: no record start");
            set({ "VOXSTUB_NOWAIT": null });
        } },
        { name: "new again", wait: () => shellCmd.ended, run: () => {
            root.opts.enabled = false;
            root.opts.enabled = true;
            // A start before the probe has answered (the key right after the Nexus switch): it waits for that probe
            root.mark.n = root.failures.length;
            check(Dictation.start(), "start() right after switching on: accepted");
        } },
        { name: "start at once", wait: () => Dictation.phase === "recording" || root.failures.length > root.mark.n,
            run: () => {
            check(Dictation.phase === "recording" && Dictation.ours,
                "the start waited for the probe, then recorded (one process at a time, none lost)");
            Dictation.cancel();
        } },
        { name: "available", wait: () => Dictation.available && Dictation.daemonState === "idle",
            run: () => status("streaming") },
        // ---- the daemon's state, also for a recording we did not start
        { name: "streaming", wait: () => Dictation.daemonState === "streaming", run: () => {
            check(!Dictation.ours && Dictation.phase === "idle", "streaming shown, not ours");
            status("recording");
        } },
        { name: "not ours", wait: () => Dictation.daemonState === "recording", run: () => {
            check(!Dictation.ours && Dictation.phase === "idle", "a recording we did not start shows as recording");
            readCalls();
        } },
        { name: "not ours start", wait: () => shellCmd.ended, run: () => {
            root.mark.starts = calls().filter(c => c[0] === "record" && c[1] === "start").length;
            root.mark.n = root.failures.length;
            check(Dictation.start(), "start() while Voxtype records for someone else: asked");
        } },
        { name: "not ours busy", wait: () => root.failures.length > root.mark.n, run: () => {
            check(lastFail() === "busy" && Dictation.phase === "idle" && !Dictation.ours,
                "refused: failed(busy), idle, not ours");
            readCalls();
        } },
        { name: "not ours calls", wait: () => shellCmd.ended, run: () => {
            check(calls().filter(c => c[0] === "record" && c[1] === "start").length === root.mark.starts,
                "busy: no record start");
            overrideCheck();
        } },
        { name: "not ours override", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "none", "busy: no output mode override left for the user's recording");
            status("bogus");
        } },
        { name: "bogus", wait: () => Dictation.daemonState === "unknown", run: () => {
            check(true, "an unknown class -> unknown");
            const line = 'printf \'{"class": "transcribing", "pad": "%04097d"}\\n\' 0 >> "$1/status"';
            sh(["sh", "-c", line, "sh", root.vox]);
        } },
        { name: "long line", wait: () => shellCmd.ended && Date.now() - root.since > 600, run: () => {
            check(Dictation.daemonState === "unknown", "a status line over 4 KiB is dropped: " + Dictation.daemonState);
            status("stopped");
        } },
        { name: "stopped", wait: () => Dictation.daemonState === "stopped", run: () => {
            check(!Dictation.available && Dictation.why === "daemon-down", "stopped: not available, daemon-down");
            status("idle");
        } },
        { name: "idle", wait: () => Dictation.daemonState === "idle" && Dictation.available, run: () => {
            // The follow says idle, but Voxtype is busy by now: the check just before `record start` refuses
            set({ "VOXSTUB_ONESHOT": "recording" });
        } },
        { name: "lag log", wait: () => shellCmd.ended, run: () => readCalls() },
        { name: "lag", wait: () => shellCmd.ended, run: () => {
            root.mark.starts = calls().filter(c => c[0] === "record" && c[1] === "start").length;
            startRecording();
        } },
        { name: "lag refused", wait: () => root.failures.length > root.mark.n, run: () => {
            check(lastFail() === "busy" && Dictation.phase === "idle" && !Dictation.ours,
                "busy by the one-shot status before the start: failed(busy), idle");
            readCalls();
        } },
        { name: "lag calls", wait: () => shellCmd.ended, run: () => {
            const c = calls();
            check(same(c[c.length - 1], ["status", "--format", "json"])
                && c.filter(a => a[0] === "record" && a[1] === "start").length === root.mark.starts,
                "a one-shot status, and no record start: " + JSON.stringify(c.slice(-2)));
            overrideCheck();
        } },
        { name: "lag override", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "none", "no output mode override left for the user's own recording");
            set({ "VOXSTUB_ONESHOT": null, "VOXSTUB_RESULT": "ok", "VOXSTUB_DELAY_MS": "200",
                "VOXSTUB_TEXT": root.dirty });
        } },
        // ---- a recording: argv, the folder, the transcript
        { name: "start", wait: () => shellCmd.ended, run: () => {
            sh(["sh", "-c", 'mkdir -p "$1" && touch "$1/d-0-1.txt" "$1/d-0-1.txt.done"', "sh", root.dictDir]);
        } },
        { name: "start 2", wait: () => shellCmd.ended, run: () => {
            check(Dictation.start(), "start() accepted");
            check(Dictation.start() === false, "a second start() while starting is refused");
        } },
        { name: "recording", wait: () => Dictation.phase === "recording", run: () => {
            check(Dictation.ours, "recording: ours");
            root.mark.path = Dictation.path;
            const re = new RegExp("^" + root.dictDir.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "/d-\\d+-\\d+\\.txt$");
            check(re.test(Dictation.path), "the transcript file is under the runtime dir, a new name");
            readCalls();
        } },
        { name: "start argv", wait: () => shellCmd.ended, run: () => {
            const starts = calls().filter(c => c[0] === "record" && c[1] === "start");
            const want = ["record", "start", "--file=" + root.mark.path].concat(root.startArgs);
            check(starts.length >= 1 && same(starts[starts.length - 1], want),
                "record start argv exactly --file=T --no-osd --no-auto-submit --no-smart-auto-submit");
            sh(["sh", "-c", 'stat -c %a "$1"; ls -A "$1"', "sh", root.dictDir]);
        } },
        { name: "dir", wait: () => shellCmd.ended, run: () => {
            const lines = shellCmd.out.trim().split("\n");
            check(lines[0] === "700", "the folder is 0700: " + lines[0]);
            check(!lines.includes("d-0-1.txt") && !lines.includes("d-0-1.txt.done"),
                "older d-* files removed at start");
            root.mark.t = root.transcripts.length;
            Dictation.stop();
            check(Dictation.phase === "transcribing", "stop(): transcribing");
        } },
        { name: "transcript", wait: () => root.transcripts.length > root.mark.t, run: () => {
            check(root.transcripts.length === root.mark.t + 1, "one transcript");
            check(lastText() === root.clean, "control characters stripped, trimmed, the newline kept");
            check(Dictation.phase === "idle" && !Dictation.ours, "after the result: idle");
        } },
        { name: "files gone", wait: () => Date.now() - root.since > 500, run: () => readCalls() },
        { name: "files gone 2", wait: () => shellCmd.ended, run: () => {
            const stops = calls().filter(c => c[0] === "record" && c[1] === "stop" && !c.includes("--help"));
            check(stops.length > 0 && stops.every(c => same(c, ["record", "stop"])),
                "record stop: never --wait, no other argument");
            sh(["ls", "-A", root.dictDir]);
        } },
        { name: "files gone 3", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "", "T and T.done removed after the result");
            set({ "VOXSTUB_TEXT": "ab\u0007" + "c".repeat(5000) });
        } },
        // The cap: maxChars
        { name: "cap", wait: () => shellCmd.ended, run: () => { root.opts.maxChars = 100; startRecording(); } },
        { name: "cap rec", wait: () => Dictation.phase === "recording", run: () => Dictation.stop() },
        { name: "cap text", wait: () => root.transcripts.length > root.mark.t, run: () => {
            const t = lastText();
            check(t.length === 100 && t.startsWith("abc"), "the transcript is cut at maxChars: " + t.length);
            root.opts.maxChars = 4000;
        } },
    ].concat(resultRound("empty", "no-speech"))
     .concat(resultRound("error", "error"))
     .concat(resultRound("garbage", "error"))
     .concat(resultRound("huge", "error"))
     .concat([
        // ---- no result: the timeout cancels
        { name: "none", wait: () => Dictation.phase === "idle", run: () => {
            set({ "VOXSTUB_RESULT": "none" });
            root.opts.timeoutSec = 2;
        } },
        { name: "none start", wait: () => shellCmd.ended, run: () => startRecording() },
        { name: "none stop", wait: () => Dictation.phase === "recording", run: () => {
            Dictation.stop();
            root.mark.at = Date.now();
        } },
        { name: "none result", wait: () => root.failures.length > root.mark.n, run: () => {
            const ms = Date.now() - root.mark.at;
            check(lastFail() === "timeout" && ms > 1800, "no result: timeout after timeoutSec: " + ms + " ms");
            check(Dictation.phase === "idle" && !Dictation.ours, "timeout: idle");
        } },
        { name: "none log", wait: () => Date.now() - root.since > 400, run: () => readCalls() },
        { name: "none cancel", wait: () => shellCmd.ended, run: () => {
            check(same(calls().pop(), ["record", "cancel"]), "timeout: record cancel sent");
            root.opts.timeoutSec = 120;
            set({ "VOXSTUB_RESULT": "ok", "VOXSTUB_TEXT": "TRANSCRIPT-MARKER", "VOXSTUB_DELAY_MS": "150" });
        } },
        // ---- cancel while recording
        { name: "cancel start", wait: () => shellCmd.ended, run: () => startRecording() },
        { name: "cancel", wait: () => Dictation.phase === "recording", run: () => {
            Dictation.cancel();
            check(Dictation.phase === "idle" && !Dictation.ours, "cancel(): idle at once");
        } },
        { name: "cancel log", wait: () => Date.now() - root.since > 700, run: () => readCalls() },
        { name: "cancel calls", wait: () => shellCmd.ended, run: () => {
            check(same(calls().pop(), ["record", "cancel"]), "cancel(): record cancel sent");
            check(root.transcripts.length === root.mark.t, "cancel(): no transcript");
            set({ "VOXSTUB_TEXT": "LATE-ONE", "VOXSTUB_DELAY_MS": "1500" });
        } },
        // ---- cancel while starting, before `record start` went out: no `record cancel` (it would drop a recording
        // the user started with Voxtype's own key)
        { name: "early cancel", wait: () => Dictation.phase === "idle", run: () => readCalls() },
        { name: "early cancel 2", wait: () => shellCmd.ended, run: () => {
            root.mark.calls = calls().length;
            startRecording();
            check(Dictation.phase === "starting", "start(): starting");
            Dictation.cancel();
            check(Dictation.phase === "idle", "cancel() while starting: idle");
        } },
        { name: "early cancel log", wait: () => Date.now() - root.since > 800, run: () => readCalls() },
        { name: "early cancel calls", wait: () => shellCmd.ended, run: () => {
            const c = calls().slice(root.mark.calls);
            check(c.length === 0, "cancel() before record start: no call of Voxtype: " + JSON.stringify(c));
            check(root.transcripts.length === root.mark.t && root.failures.length === root.mark.n,
                "cancel() while starting: no transcript, no failure");
        } },
        // ---- C19: a cancelled recording written late is not the next one's result
        { name: "late start", wait: () => shellCmd.ended, run: () => startRecording() },
        { name: "late stop", wait: () => Dictation.phase === "recording", run: () => {
            root.mark.late = Dictation.path;
            Dictation.stop();
        } },
        { name: "late cancel", wait: () => Dictation.phase === "transcribing", run: () => {
            Dictation.cancel();
            set({ "VOXSTUB_TEXT": "SECOND", "VOXSTUB_DELAY_MS": "150" });
        } },
        { name: "late next", wait: () => shellCmd.ended, run: () => Dictation.start() },
        { name: "late next rec", wait: () => Dictation.phase === "recording", run: () => {
            check(Dictation.path !== root.mark.late, "the next recording has a new file name");
        } },
        // The late write lands (1.5 s after the first stop) while the second recording is open
        { name: "late landed", wait: () => Date.now() - root.since > 2000, run: () => sh(["ls", "-A", root.dictDir]) },
        { name: "late stop 2", wait: () => shellCmd.ended, run: () => {
            const base = root.mark.late.split("/").pop();
            check(shellCmd.out.split("\n").includes(base + ".done"),
                "the cancelled recording's late T.done is on disk");
            check(root.transcripts.length === root.mark.t && Dictation.phase === "recording",
                "the late write is not taken");
            Dictation.stop();
        } },
        { name: "late result", wait: () => root.transcripts.length > root.mark.t, run: () => {
            check(root.transcripts.length === root.mark.t + 1 && lastText() === "SECOND",
                "the second recording's own text, once");
            check(!root.transcripts.includes("LATE-ONE"), "the cancelled recording's text never came out");
        } },
        // ---- stop() of a recording open for longer than timeoutSec: cancelled
        { name: "old", wait: () => Dictation.phase === "idle", run: () => {
            root.opts.timeoutSec = 1;
            startRecording();
        } },
        { name: "old rec", wait: () => Dictation.phase === "recording", run: () => {} },
        { name: "old stop", wait: () => Date.now() - root.since > 1300, run: () => {
            root.mark.n = root.failures.length;
            root.mark.t = root.transcripts.length;
            Dictation.stop();
            check(Dictation.phase === "idle" && lastFail() === "timeout",
                "stop() of an old recording: cancelled, timeout");
            root.opts.timeoutSec = 120;
        } },
        { name: "old log", wait: () => Date.now() - root.since > 600, run: () => readCalls() },
        { name: "old calls", wait: () => shellCmd.ended, run: () => {
            check(same(calls().pop(), ["record", "cancel"]), "stop() of an old recording: record cancel, no stop");
            check(root.transcripts.length === root.mark.t, "stop() of an old recording: no transcript");
        } },
        // ---- toggle and a stop asked for while starting
        { name: "toggle", run: () => {
            root.mark.t = root.transcripts.length;
            Dictation.toggle();
            check(Dictation.phase === "starting", "toggle(): starting");
            Dictation.toggle();
        } },
        { name: "toggle result", wait: () => root.transcripts.length > root.mark.t, run: () => {
            check(lastText() === "SECOND", "a toggle while starting stops once recording");
        } },
        // ---- the follow ended: restarted (after 5 s)
        { name: "kill follow", wait: () => Dictation.phase === "idle", run: () => readCalls() },
        { name: "kill follow 2", wait: () => shellCmd.ended, run: () => {
            root.mark.follows = calls().filter(c => c.includes("--follow")).length;
            sh(["sh", "-c", 'kill "$(cat "$1/follow.pid")"', "sh", root.vox]);
        } },
        { name: "unknown", wait: () => shellCmd.ended && Dictation.daemonState === "unknown", run: () => {} },
        { name: "restarted", wait: () => Dictation.daemonState === "idle", run: () => readCalls() },
        { name: "restarted calls", wait: () => shellCmd.ended, run: () => {
            const n = calls().filter(c => c.includes("--follow")).length;
            check(n === root.mark.follows + 1, "the status follow restarted: " + root.mark.follows + " -> " + n);
            status("transcribing");
        } },
        { name: "restarted follows", wait: () => Dictation.daemonState === "transcribing",
            run: () => check(true, "the new follow is read") },
        // ---- the command
        { name: "bad command", run: () => {
            for (const c of ["../voxtype", "-voxtype", "bin/voxtype", "vox type", "/x/../voxtype", "voxtype;rm"]) {
                root.opts.command = c;
                check(Dictation.why === "bad-command" && !Dictation.start(), "command refused: " + JSON.stringify(c));
            }
            root.opts.command = "voxtype-not-installed-here";
        } },
        { name: "not installed", wait: () => Dictation.why === "not-installed", run: () => {
            check(!Dictation.available, "a missing command: not-installed");
            root.opts.command = Quickshell.env("VOXSTUB_CMD");
        } },
        { name: "back", wait: () => Dictation.available, run: () => sh(["cat", root.vox + "/follow.pid"]) },
        // ---- off again: the follow ends
        { name: "off again", wait: () => shellCmd.ended, run: () => {
            root.mark.pid = shellCmd.out.trim();
            root.opts.enabled = false;
            check(!Dictation.available && Dictation.why === "off", "switched off");
        } },
        { name: "off follow", wait: () => Date.now() - root.since > 500, run: () => {
            sh(["sh", "-c", 'kill -0 "$1" 2>/dev/null && echo alive || echo gone', "sh", root.mark.pid]);
        } },
        { name: "off follow 2", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "gone", "off: the status follow ended");
            // The process queue: a job's then() that queues another while one waits must not start two at once
            root.mark.order = [];
            Dictation.run(["true"], false, code => {
                root.mark.order.push("A" + code);
                Dictation.run(["true"], false, c => root.mark.order.push("C" + c));
            });
            Dictation.run(["sh", "-c", "sleep 0.3; exit 3"], false, code => root.mark.order.push("B" + code));
        } },
        { name: "queue", wait: () => root.mark.order.length === 3 || Date.now() - root.since > 3000, run: () => {
            check(root.mark.order.join(" ") === "A0 B3 C0",
                "the queue runs one process at a time, in order, each then() with its own code: "
                + root.mark.order.join(" "));
        } },
        // ---- a reload while recording (DictationHost: Dictation.qml as a plain type, made by run.sh, destroyed as
        // the shell's reload destroys the singleton): our recording is cancelled
        { name: "reload", run: () => {
            status("idle"); // the daemon idle again (a start to a busy one is refused)
            root.opts.enabled = true;
        } },
        { name: "reload host", wait: () => Dictation.available, run: () => {
            root.host = hostComponent.createObject(root);
        } },
        { name: "reload start", wait: () => root.host.available, run: () => check(root.host.start(), "host: started") },
        { name: "reload rec", wait: () => root.host.phase === "recording", run: () => readCalls() },
        { name: "reload destroy", wait: () => shellCmd.ended, run: () => {
            root.mark.calls = calls().length;
            root.host.destroy();
            root.host = null;
        } },
        { name: "reload log", wait: () => Date.now() - root.since > 800, run: () => readCalls() },
        { name: "reload calls", wait: () => shellCmd.ended, run: () => {
            const c = calls().slice(root.mark.calls).filter(a => !a.includes("--follow"));
            check(c.length === 1 && same(c[0], ["record", "cancel"]), "destroyed while recording: record cancel sent: "
                + JSON.stringify(c));
        } },
    ])

    Process {
        id: shellCmd
        property string out: ""
        property bool ended: true
        stdout: SplitParser { onRead: l => shellCmd.out += l + "\n" }
        onExited: shellCmd.ended = true
    }

    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            const step = root.plan[root.at];
            if (!step) {
                console.log("LOOP DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (Date.now() - root.since > 20000) {
                root.check(false, "timeout at " + step.name + " (phase " + Dictation.phase + ", why " + Dictation.why
                    + ", state " + Dictation.daemonState + ")");
                console.log("LOOP DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (step.wait && !step.wait()) return;
            root.at += 1;
            root.since = Date.now();
            step.run();
        }
    }
}
