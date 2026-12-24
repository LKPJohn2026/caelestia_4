// caelestia4: services/Dictation.qml run for real, offscreen, against the stub voxtype (tools/tests/voxtype-stub) on
// PATH. A plan of steps, each waiting for the service's state, then acting. What the service ran is read back from the
// stub's argv.log ($VOXSTUB_DIR); the stub's settings are files there, changed between steps. The plan is in two halves
// (DICTATION_PART), which run.sh runs side by side, each with a stub of its own. Prints PASS/FAIL/NOTE lines and
// "LOOP DONE fails=N". Run by run.sh. Transcripts are compared, never printed.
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
    property var details: [] // Dictation.failDetail as each failed() came
    property var host: null
    readonly property string vox: Quickshell.env("VOXSTUB_DIR")
    readonly property string voxRun: Quickshell.env("XDG_RUNTIME_DIR") + "/voxtype" // Voxtype's runtime folder
    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR")
    readonly property string dictDir: root.runDir + "/caelestia4-temp/dictation"
    readonly property var opts: Config.options.ai.dictation
    readonly property var startArgs: ["--no-osd", "--no-auto-submit", "--no-smart-auto-submit"]
    // Control characters (bell, escape, a bidi override), spaces around, a second line
    readonly property string dirty: "  TRANSCRIPT-MARKER hel\u0007lo\u001b wor\u202eld\nline two\t \n"
    readonly property string clean: "TRANSCRIPT-MARKER hello world\nline two"
    // The stub's ERROR_MESSAGE (run.sh checks it never reaches the output)
    readonly property string voxMessage: "VOXSTUB-ERROR-MESSAGE: the microphone said something private"
    // A message with control characters, a bidi override, runs of spaces, a second line, and far over 120 characters
    readonly property string dirtyMessage: "  VOXSTUB-ERROR-MESSAGE DIRTY-DETAIL mic\u0007 \u001b[31mred\u202e\n\tnext   line  "
        + "y".repeat(400) + "\n"
    readonly property string dirtyDetail: ("VOXSTUB-ERROR-MESSAGE DIRTY-DETAIL mic [31mred next line " + "y".repeat(400))
        .slice(0, 120)

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok) root.fails += 1;
    }
    // One after another: exec() alone would end the command still running, half way through what it writes
    function sh(argv) {
        shellCmd.next.push(argv);
        if (shellCmd.ended) shellCmd.go();
    }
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
    function lastDetail() { return root.details[root.details.length - 1]; }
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
        function onFailed(key) {
            root.details = [...root.details, Dictation.failDetail];
            root.failures = [...root.failures, key];
        }
        function onAvailableChanged() { if (Dictation.available) root.mark.availableAt = Date.now(); }
    }
    // Voxtype's --file override (and the two auto-submit ones) as its `record start` leaves them, naming file
    function writeOverride(file) {
        sh(["sh", "-c", 'mkdir -p "$1" && printf "file:%s\\n" "$2" > "$1/output_mode_override" && printf false > "$1/auto_submit_override" && printf false > "$1/smart_auto_submit_override"',
            "sh", root.voxRun, file]);
    }
    // Whether that file is in the recordings' folder; looks again each time until it is
    function landed(name) {
        if (!shellCmd.ended) return false;
        if (shellCmd.out.split("\n").includes(name)) return true;
        sh(["ls", "-A", root.dictDir]);
        return false;
    }
    // Whether the last state the stub noted is cls; looks again each time until it is
    function stubSays(cls) {
        if (!shellCmd.ended) return false;
        if (shellCmd.out.trim().endsWith(`"class": "${cls}"}`)) return true;
        sh(["sh", "-c", 'tail -n 1 "$1/status" | sed "s/, .tooltip.*/}/"', "sh", root.vox]);
        return false;
    }
    function overrideCheck() {
        sh(["sh", "-c", 'test -e "$1/output_mode_override" && echo written || echo none', "sh", root.vox]);
    }

    // A round with one result: start, recording, stop, then the expected failure key. detail: the failDetail it must
    // come with ("" when Voxtype gave no message), or a function that checks it; extra: more stub settings
    function resultRound(result, key, detail, extra) {
        const tag = extra ? result + " (" + Object.keys(extra).join(", ") + ")" : result;
        return [
            { name: tag + " set", wait: () => Dictation.phase === "idle",
                run: () => set(Object.assign({ "VOXSTUB_RESULT": result, "VOXSTUB_DELAY_MS": "150" }, extra ?? {})) },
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
                if (typeof detail === "function") detail(lastDetail());
                else check(lastDetail() === detail, tag + ": failDetail "
                    + (detail === "" ? "empty: " + lastDetail().length + " chars" : "is Voxtype's message"));
            } },
        ];
    }
    // A round that gives a transcript (after a failure: the service is not stuck)
    function okRound(tag) {
        return [
            { name: tag + " ok set", wait: () => Dictation.phase === "idle", run: () => {
                set({ "VOXSTUB_RESULT": "ok", "VOXSTUB_TEXT": "TRANSCRIPT-MARKER", "VOXSTUB_DELAY_MS": "150" });
            } },
            { name: tag + " ok start", wait: () => shellCmd.ended && Dictation.available, run: () => startRecording() },
            { name: tag + " ok stop", wait: () => Dictation.phase === "recording", run: () => Dictation.stop() },
            { name: tag + " ok result", wait: () => root.transcripts.length > root.mark.t
                || root.failures.length > root.mark.n, run: () => {
                check(root.transcripts.length === root.mark.t + 1 && lastText() === "TRANSCRIPT-MARKER"
                    && root.failures.length === root.mark.n, tag + ": the next recording gives its transcript");
                check(Dictation.phase === "idle" && !Dictation.ours, tag + ": then idle");
            } },
        ];
    }

    readonly property var plan: Quickshell.env("DICTATION_PART") === "second" ? root.second : root.first
    // Off, the probe, the daemon's state, a recording and its results
    readonly property var first: [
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
        // (the stub's own state too: the service may not have been told of the recording yet, still say idle, and the
        // cancel's "idle" would then come after the "streaming")
        { name: "available", wait: () => Dictation.available && Dictation.daemonState === "idle" && stubSays("idle"),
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
    ].concat(resultRound("empty", "no-speech", ""))
     .concat(resultRound("error", "error", root.voxMessage))
     // A transcript after a failure, then a failure with no message of Voxtype's: its failDetail is empty again
     .concat(okRound("after error"))
     .concat(resultRound("garbage", "error", ""))
     .concat(resultRound("huge", "error", ""))
     // Voxtype's message with control characters and far too long: cleaned, one line, at most 120 characters
     .concat(resultRound("error", "error", d => {
        check(d.length > 0 && d.length <= 120, "dirty message: failDetail at most 120 characters: " + d.length);
        check(!/[\u0000-\u001F\u007F-\u009F\u200E\u200F\u202A-\u202E\u2066-\u2069]/.test(d),
            "dirty message: failDetail has no control characters, no newline, no bidi override");
        check(!/\s\s/.test(d) && d === d.trim(), "dirty message: whitespace collapsed and trimmed");
        check(d === root.dirtyDetail, "dirty message: failDetail is the cleaned message, cut at 120");
     }, { "VOXSTUB_MESSAGE": root.dirtyMessage }))
     .concat([
        // ---- no speech, as the real Voxtype 1.3.2 has it: no T.done at all, the daemon idle again. Read as
        // no-speech after the 2 s grace, long before timeoutSec
        { name: "none", wait: () => Dictation.phase === "idle", run: () => {
            set({ "VOXSTUB_RESULT": "none", "VOXSTUB_MESSAGE": null, "VOXSTUB_DELAY_MS": "150" });
        } },
        { name: "none start", wait: () => shellCmd.ended, run: () => {
            check(Dictation.timeoutSec === 120, "no speech: timeoutSec is 120 s");
            startRecording();
        } },
        { name: "none other", wait: () => Dictation.phase === "recording",
            run: () => writeOverride("/elsewhere/notes.txt") },
        { name: "none stop", wait: () => shellCmd.ended, run: () => {
            Dictation.stop();
            root.mark.at = Date.now();
        } },
        { name: "none result", wait: () => root.failures.length > root.mark.n, run: () => {
            const ms = Date.now() - root.mark.at;
            check(lastFail() === "no-speech", "no speech (daemon idle, no T.done): failed(no-speech): " + lastFail());
            check(ms >= 1500 && ms < 4000, "no speech: after the idle grace, well before timeoutSec: " + ms + " ms");
            check(Dictation.phase === "idle" && !Dictation.ours, "no speech: idle, not ours");
            check(root.transcripts.length === root.mark.t, "no speech: no transcript");
            check(lastDetail() === "", "no speech: failDetail empty");
        } },
        { name: "none files", wait: () => Date.now() - root.since > 300, run: () => sh(["ls", "-A", root.dictDir]) },
        { name: "none files 2", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "", "no speech: no file left in the dictation folder");
            sh(["sh", "-c", 'cat "$1/output_mode_override"; rm -f -- "$1"/*_override', "sh", root.voxRun]);
        } },
        { name: "none other left", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "file:/elsewhere/notes.txt",
                "no speech: an override naming another file is left alone: " + shellCmd.out.trim());
        } },
     ])
     .concat(okRound("after no speech"))
     .concat([
        // ---- R10: Voxtype restarted during our recording: no stop sent, idle again, no T.done, read as no speech.
        // Voxtype keeps our --file override across its restart: it is removed with that end, or the user's next
        // recording on Voxtype's own key would go to our removed file
        { name: "restart", wait: () => Dictation.phase === "idle" && shellCmd.ended, run: () => startRecording() },
        { name: "restart rec", wait: () => Dictation.phase === "recording" && Dictation.sawBusy,
            run: () => writeOverride(Dictation.path) },
        { name: "restart idle", wait: () => shellCmd.ended, run: () => status("idle") },
        { name: "restart result", wait: () => root.failures.length > root.mark.n, run: () => {
            check(lastFail() === "no-speech", "daemon restarted while recording: failed(no-speech): " + lastFail());
            check(Dictation.phase === "idle" && !Dictation.ours, "daemon restarted: idle, not ours");
        } },
        { name: "restart log", wait: () => Date.now() - root.since > 500, run: () => sh(["ls", "-A", root.voxRun]) },
        { name: "restart override gone", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "", "inferred no speech: Voxtype's override naming our file removed, with "
                + "the two auto-submit ones: [" + shellCmd.out.trim().replace(/\n/g, " ") + "]");
        } },
     ])
    // Timeouts, a daemon that stops, cancels, the longest recording, the follow, the command, a reload
    readonly property var second: [
        { name: "second", run: () => { root.opts.enabled = true; } },
        { name: "second ready", wait: () => Dictation.available && Dictation.daemonState === "idle", run: () => {} },
        // ---- a hung daemon: nothing written, still transcribing. The timeout cancels
        { name: "hang", wait: () => Dictation.phase === "idle", run: () => {
            set({ "VOXSTUB_RESULT": "hang" });
            root.opts.timeoutSec = 2;
        } },
        { name: "hang start", wait: () => shellCmd.ended, run: () => startRecording() },
        { name: "hang stop", wait: () => Dictation.phase === "recording", run: () => {
            Dictation.stop();
            root.mark.at = Date.now();
        } },
        { name: "hang result", wait: () => root.failures.length > root.mark.n, run: () => {
            const ms = Date.now() - root.mark.at;
            check(lastFail() === "timeout" && ms > 1800, "hung daemon: timeout after timeoutSec: " + ms + " ms");
            check(Dictation.phase === "idle" && !Dictation.ours, "timeout: idle");
            check(lastDetail() === "", "timeout: failDetail empty");
        } },
        { name: "hang log", wait: () => Date.now() - root.since > 400, run: () => readCalls() },
        { name: "hang cancel", wait: () => shellCmd.ended, run: () => {
            check(same(calls().pop(), ["record", "cancel"]), "timeout: record cancel sent");
            root.opts.timeoutSec = 120;
            set({ "VOXSTUB_RESULT": "ok", "VOXSTUB_TEXT": "TRANSCRIPT-MARKER", "VOXSTUB_DELAY_MS": "150" });
        } },
        // ---- the daemon stops while our recording is open: daemon-down at once, not a wait for the timeout
        { name: "down rec", wait: () => shellCmd.ended && Dictation.available && Dictation.daemonState === "idle",
            run: () => startRecording() },
        { name: "down rec 2", wait: () => Dictation.phase === "recording", run: () => {
            sh(["sh", "-c", 'mkdir -p "$1" && printf "file:/elsewhere/notes.txt\\n" > "$1/output_mode_override"', "sh", root.voxRun]);
        } },
        { name: "down rec 3", wait: () => shellCmd.ended, run: () => {
            root.mark.at = Date.now();
            set({ "VOXSTUB_DOWN": "1" });
        } },
        { name: "down rec result", wait: () => root.failures.length > root.mark.n, run: () => {
            const ms = Date.now() - root.mark.at;
            check(lastFail() === "daemon-down", "daemon stopped while recording: failed(daemon-down): " + lastFail());
            check(ms < 1500, "daemon stopped: failed at once, not after a timeout: " + ms + " ms");
            check(Dictation.phase === "idle" && !Dictation.ours, "daemon stopped: idle, not ours");
            check(!Dictation.available && Dictation.why === "daemon-down", "daemon stopped: not available");
            check(root.transcripts.length === root.mark.t && lastDetail() === "",
                "daemon stopped: no transcript, failDetail empty");
        } },
        { name: "down rec log", wait: () => Date.now() - root.since > 400, run: () => readCalls() },
        { name: "down rec calls", wait: () => shellCmd.ended, run: () => {
            check(same(calls().pop(), ["record", "cancel"]), "daemon stopped: record cancel sent");
            set({ "VOXSTUB_DOWN": null });
        } },
        { name: "down rec other override", wait: () => shellCmd.ended, run: () => {
            sh(["sh", "-c", 'cat "$1/output_mode_override"; rm -f "$1/output_mode_override"', "sh", root.voxRun]);
        } },
        { name: "down rec other override left", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "file:/elsewhere/notes.txt", "an override naming another file is left alone");
        } },
        { name: "down rec back", wait: () => Dictation.available && Dictation.daemonState === "idle",
            run: () => check(Dictation.phase === "idle", "daemon back: available again") },
        // ---- R10: the same with an override naming our file: removed with the daemon-down end
        { name: "down ours", wait: () => shellCmd.ended, run: () => startRecording() },
        { name: "down ours rec", wait: () => Dictation.phase === "recording", run: () => writeOverride(Dictation.path) },
        { name: "down ours stop", wait: () => shellCmd.ended, run: () => set({ "VOXSTUB_DOWN": "1" }) },
        { name: "down ours result", wait: () => root.failures.length > root.mark.n, run: () => {
            check(lastFail() === "daemon-down", "daemon stopped (our override): failed(daemon-down): " + lastFail());
        } },
        { name: "down ours log", wait: () => Date.now() - root.since > 500, run: () => sh(["ls", "-A", root.voxRun]) },
        { name: "down ours gone", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "", "daemon-down: Voxtype's override naming our file removed: ["
                + shellCmd.out.trim().replace(/\n/g, " ") + "]");
            set({ "VOXSTUB_DOWN": null });
        } },
        { name: "down ours back", wait: () => shellCmd.ended && Dictation.available && Dictation.daemonState === "idle",
            run: () => {} },
        // ---- cancel while recording
        { name: "cancel start", wait: () => shellCmd.ended, run: () => startRecording() },
        // Voxtype keeps a --file override in its runtime folder through a restart of its daemon: ours goes with cancel
        { name: "cancel override", wait: () => Dictation.phase === "recording", run: () => {
            sh(["sh", "-c", 'mkdir -p "$1" && printf "file:%s\\n" "$2" > "$1/output_mode_override" && printf false > "$1/auto_submit_override" && printf false > "$1/smart_auto_submit_override"',
                "sh", root.voxRun, Dictation.path]);
        } },
        { name: "cancel", wait: () => shellCmd.ended, run: () => {
            Dictation.cancel();
            check(Dictation.phase === "idle" && !Dictation.ours, "cancel(): idle at once");
        } },
        { name: "cancel log", wait: () => Date.now() - root.since > 700, run: () => readCalls() },
        { name: "cancel calls", wait: () => shellCmd.ended, run: () => {
            check(same(calls().pop(), ["record", "cancel"]), "cancel(): record cancel sent");
            check(root.transcripts.length === root.mark.t, "cancel(): no transcript");
            sh(["sh", "-c", 'ls -A "$1"', "sh", root.voxRun]);
        } },
        { name: "cancel override gone", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "", "cancel(): Voxtype's override naming our file removed, with the two auto-submit ones: ["
                + shellCmd.out.trim() + "]");
            set({ "VOXSTUB_TEXT": "LATE-ONE", "VOXSTUB_HOLD": "1" });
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
        // ---- R11: cancel while starting, after `record start` went out (a slow start): the start is cancelled and
        // the --file override it leaves (VOXSTUB_OVERRIDE, as Voxtype writes it) is removed, though no answer of the
        // start was read
        { name: "sent cancel", wait: () => shellCmd.ended, run: () => {
            set({ "VOXSTUB_OVERRIDE": "1", "VOXSTUB_START_DELAY_MS": "600" });
        } },
        { name: "sent cancel log", wait: () => shellCmd.ended, run: () => readCalls() },
        { name: "sent cancel start", wait: () => shellCmd.ended, run: () => {
            root.mark.calls = calls().length;
            startRecording();
        } },
        { name: "sent cancel 2", wait: () => Dictation.phase === "starting" && Dictation.startSentGen === Dictation.gen,
            run: () => {
            Dictation.cancel();
            check(Dictation.phase === "idle" && !Dictation.ours, "cancel() after record start went out: idle");
        } },
        { name: "sent cancel log 2", wait: () => Date.now() - root.since > 1500, run: () => readCalls() },
        { name: "sent cancel calls", wait: () => shellCmd.ended, run: () => {
            const c = calls().slice(root.mark.calls).filter(a => a[0] === "record");
            check(c.length === 2 && c[0][1] === "start" && same(c[1], ["record", "cancel"]),
                "cancel() after record start went out: record start, then record cancel: " + JSON.stringify(c.map(a => a[1])));
            check(root.transcripts.length === root.mark.t && root.failures.length === root.mark.n,
                "cancel() after record start went out: no transcript, no failure");
            sh(["ls", "-A", root.voxRun]);
        } },
        { name: "sent cancel gone", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "", "cancel() after record start went out: Voxtype's override naming our file "
                + "removed: [" + shellCmd.out.trim().replace(/\n/g, " ") + "]");
            set({ "VOXSTUB_OVERRIDE": null, "VOXSTUB_START_DELAY_MS": null });
        } },
        // ---- C19: a cancelled recording written late is not the next one's result
        { name: "late start", wait: () => shellCmd.ended, run: () => startRecording() },
        { name: "late stop", wait: () => Dictation.phase === "recording", run: () => {
            root.mark.late = Dictation.path;
            Dictation.stop();
        } },
        // (the stub's own state too: the service says so as it sends the stop, and a stub that starts late would read
        // the settings meant for the second recording)
        { name: "late cancel", wait: () => Dictation.phase === "transcribing" && stubSays("transcribing"), run: () => {
            Dictation.cancel();
            set({ "VOXSTUB_TEXT": "SECOND", "VOXSTUB_HOLD": null });
        } },
        { name: "late next", wait: () => shellCmd.ended, run: () => Dictation.start() },
        { name: "late next rec", wait: () => Dictation.phase === "recording", run: () => {
            check(Dictation.path !== root.mark.late, "the next recording has a new file name");
            set({ "release": "1" });
        } },
        // The late write lands (let go of above) while the second recording is open. The service then has
        // 700 ms to take it by mistake (it looks every 250). No longer: the stub calls itself idle with that write, and
        // an idle daemon for 2 s ends the second recording as one without speech
        { name: "late landed", wait: () => landed(root.mark.late.split("/").pop() + ".done"), run: () => {} },
        { name: "late stop 2", wait: () => Date.now() - root.since > 700, run: () => {
            const base = root.mark.late.split("/").pop();
            check(shellCmd.out.split("\n").includes(base + ".done"),
                "the cancelled recording's late T.done is on disk");
            check(root.transcripts.length === root.mark.t && Dictation.phase === "recording",
                "the late write is not taken");
            set({ "release": null });
            Dictation.stop();
        } },
        { name: "late result", wait: () => root.transcripts.length > root.mark.t, run: () => {
            check(root.transcripts.length === root.mark.t + 1 && lastText() === "SECOND",
                "the second recording's own text, once");
            check(!root.transcripts.includes("LATE-ONE"), "the cancelled recording's text never came out");
        } },
        // ---- R9: a recording nobody stops is cancelled once open for timeoutSec (the longest recording), while it
        // records: failed(timeout), `record cancel`, no stop
        { name: "old", wait: () => Dictation.phase === "idle" && shellCmd.ended, run: () => {
            root.opts.timeoutSec = 1;
            startRecording();
        } },
        { name: "old rec", wait: () => Dictation.phase === "recording", run: () => {
            root.mark.at = Date.now();
            readCalls();
        } },
        { name: "old rec calls", wait: () => shellCmd.ended, run: () => { root.mark.calls = calls().length; } },
        { name: "old limit", wait: () => root.failures.length > root.mark.n, run: () => {
            const ms = Date.now() - root.mark.at;
            check(lastFail() === "timeout", "a recording open for timeoutSec: failed(timeout): " + lastFail());
            check(ms >= 600 && ms < 2500, "the longest recording ends it while recording, about timeoutSec: " + ms + " ms");
            check(Dictation.phase === "idle" && !Dictation.ours && lastDetail() === "",
                "the longest recording: idle, not ours, failDetail empty");
            root.opts.timeoutSec = 120;
        } },
        { name: "old log", wait: () => Date.now() - root.since > 600, run: () => readCalls() },
        { name: "old calls", wait: () => shellCmd.ended, run: () => {
            const c = calls().slice(root.mark.calls).filter(a => !a.includes("--follow"));
            check(c.length === 1 && same(c[0], ["record", "cancel"]),
                "the longest recording: record cancel, no stop: " + JSON.stringify(c));
            check(root.transcripts.length === root.mark.t, "the longest recording: no transcript");
        } },
        // ---- R9: a stop is always transcribed, also one after the recording was open for longer than timeoutSec by
        // the clock (the limit is the timer armed when recording began, at 120 s; lowered to 1 s while it records)
        { name: "long", wait: () => Dictation.phase === "idle", run: () => startRecording() },
        { name: "long rec", wait: () => Dictation.phase === "recording", run: () => { root.opts.timeoutSec = 1; } },
        { name: "long stop", wait: () => Date.now() - root.since > 1400, run: () => {
            Dictation.stop();
            check(Dictation.phase === "transcribing", "stop() after more than timeoutSec by the clock: transcribing");
        } },
        { name: "long result", wait: () => root.transcripts.length > root.mark.t || root.failures.length > root.mark.n,
            run: () => {
            check(root.transcripts.length === root.mark.t + 1 && lastText() === "SECOND"
                && root.failures.length === root.mark.n, "a stopped recording is transcribed, not dropped as timed out: "
                + (root.failures.length > root.mark.n ? "failed(" + lastFail() + ")" : "transcript"));
            root.opts.timeoutSec = 120;
        } },
        // ---- R9: Voxtype stops on its own limit before ours and is still transcribing when the longest recording is
        // reached: not cancelled, waited for, and the transcript written after the limit still comes
        { name: "self", wait: () => Dictation.phase === "idle" && shellCmd.ended, run: () => {
            root.opts.timeoutSec = 2;
            startRecording();
        } },
        { name: "self rec", wait: () => Dictation.phase === "recording", run: () => {
            root.mark.at = Date.now();
            readCalls();
        } },
        { name: "self rec calls", wait: () => shellCmd.ended, run: () => {
            root.mark.calls = calls().length;
            // Voxtype's own limit: it stops recording and transcribes, with no stop of ours
            sh(["sh", "-c", ': > "$1/current"; printf \'{"class": "transcribing"}\\n\' >> "$1/status"', "sh", root.vox]);
        } },
        { name: "self transcribing", wait: () => shellCmd.ended && Dictation.daemonState === "transcribing", run: () => {} },
        { name: "self limit", wait: () => Date.now() - root.mark.at > 2600, run: () => {
            check(Dictation.phase === "transcribing" && Dictation.ours && root.failures.length === root.mark.n,
                "the longest recording while Voxtype transcribes on its own: waiting, not cancelled: " + Dictation.phase
                + (root.failures.length > root.mark.n ? " failed(" + lastFail() + ")" : ""));
            // The transcript lands after the limit, as a slow model writes it
            sh(["sh", "-c", 'printf SELF-STOPPED > "$2.tmp" && mv "$2.tmp" "$2" && printf \'{"status": "ok", "chars": 12}\' '
                + '> "$2.done.tmp" && mv "$2.done.tmp" "$2.done" && printf \'{"class": "idle"}\\n\' >> "$1/status"',
                "sh", root.vox, Dictation.path]);
        } },
        { name: "self result", wait: () => root.transcripts.length > root.mark.t || root.failures.length > root.mark.n,
            run: () => {
            check(root.transcripts.length === root.mark.t + 1 && lastText() === "SELF-STOPPED"
                && root.failures.length === root.mark.n, "Voxtype's own stop transcribed past the longest recording is "
                + "read: " + (root.failures.length > root.mark.n ? "failed(" + lastFail() + ")" : "transcript"));
            root.opts.timeoutSec = 120;
            readCalls();
        } },
        { name: "self calls", wait: () => shellCmd.ended, run: () => {
            const c = calls().slice(root.mark.calls).filter(a => a[0] === "record");
            check(c.length === 0, "Voxtype's own stop: no record cancel or stop sent: " + JSON.stringify(c));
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
    ]

    Process {
        id: shellCmd
        property string out: ""
        property bool ended: true
        property var next: []
        function go() {
            shellCmd.out = "";
            shellCmd.ended = false;
            shellCmd.exec(shellCmd.next.shift());
        }
        stdout: SplitParser { onRead: l => shellCmd.out += l + "\n" }
        onExited: {
            if (shellCmd.next.length > 0) shellCmd.go();
            else shellCmd.ended = true;
        }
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
