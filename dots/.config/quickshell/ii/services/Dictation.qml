pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import Quickshell
import Quickshell.Io
import QtQuick

/**
 * caelestia4: dictation into the assistant's input through Voxtype (https://github.com/peteonrails/voxtype), which
 * the user installs and runs. Off by default (ai.dictation.enabled): when off, no process runs at all.
 * - Text comes only through Voxtype's file contract (docs/INTEGRATIONS.md there): a recording is started with
 *   --file=T, and once Voxtype has written T it writes T.done, a small JSON record, exactly once. Nothing is typed or
 *   pasted into any window, and Voxtype's config is never read or changed (that file belongs to the user). The one
 *   thing of Voxtype's ever removed is the --file override of a recording of ours that ended with no transcript, while
 *   it still names our file (removeOverride()): Voxtype keeps it across a daemon restart, and the user's own next
 *   recording would go to that file.
 *   A recording with no speech in it gets no T.done at all (Voxtype 1.3.2: its voice detection drops it, and its own
 *   `record stop --wait` reports "empty" because the daemon went back to idle without a transcript). The same is
 *   read here: the daemon idle again after it was busy with our recording, and still no T.done 2 s later, is no speech.
 * - The transcript goes out by the transcript() signal only; the sidebar puts it in the input, unsent. It is also kept
 *   until a sidebar takes it (takeTranscript()): a drawer closed while recording (ai.dictation.cancelOnClose off) has
 *   no sidebar listening when the result comes, and the next one made takes it.
 * - A recording is started only while Voxtype is idle: `record start` to a busy daemon still exits 0, and its file
 *   override would take the user's own recording when that one ends.
 * - A recording of ours still open after timeoutSec (Longest recording) is cancelled while it records, as "timeout";
 *   one the user stops before that is always read, however long it took, and so is one Voxtype already stopped on
 *   its own limit and is transcribing then.
 * - Each recording has a new file name, and the folder's older files are removed at each start, so a cancelled
 *   recording that Voxtype still writes later can never be taken as a newer one's result.
 * - The daemon's state comes from `status --format json --follow` (documented), also for recordings we did not
 *   start (the user's own Voxtype key), so the bar shows the microphone truthfully.
 * - Logs: phase changes, exit codes and sizes. Never the transcript or Voxtype's messages (a failure's message goes
 *   to the sidebar only, cleaned and cut short, as the detail of failed()).
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.ai?.dictation?.enabled ?? false
    readonly property string command: Config.options?.ai?.dictation?.command ?? "voxtype"
    readonly property int timeoutSec: Math.max(1, Config.options?.ai?.dictation?.timeoutSec ?? 120)
    readonly property int maxChars: Math.max(1, Config.options?.ai?.dictation?.maxChars ?? 4000)
    readonly property bool cancelOnClose: Config.options?.ai?.dictation?.cancelOnClose ?? true
    readonly property bool commandOk: root.validCommand(root.command)

    // What the probe found: "" not yet, "ok", "not-installed", "too-old"
    property string install: ""
    property bool daemonUp: false
    property bool daemonKnown: false // daemonUp was read since the last reset
    property bool probing: false
    readonly property bool available: root.enabled && root.commandOk && root.install === "ok" && root.daemonUp
    // Why not available, a key for the sidebar's text: off, bad-command, probing, not-installed, too-old, daemon-down
    readonly property string why: !root.enabled ? "off" : !root.commandOk ? "bad-command"
        : root.install === "" ? "probing" : root.install !== "ok" ? root.install
        : !root.daemonKnown ? "probing" : !root.daemonUp ? "daemon-down" : ""
    property string daemonState: "unknown" // unknown, idle, recording, streaming, transcribing, stopped
    property bool ours: false // a recording we started is open (until its result is read or it is cancelled)
    property string phase: "idle" // idle, starting, recording, transcribing

    signal transcript(string text)
    // no-speech, error, timeout, busy (Voxtype records for someone else); or the why key when a start found Voxtype
    // unavailable. failDetail is read in the handler: Voxtype's own words for an "error" it reported (e.g. "Microphone
    // silent"), cleaned and at most 120 characters; "" for any other failure
    signal failed(string key)
    property string failDetail: ""
    // The last transcript no sidebar took yet (takeTranscript), "" when none
    property string pendingTranscript: ""

    readonly property string dir: `${Directories.tempBase}/dictation`
    property int counter: 0
    property int gen: 0 // a new value at each start and cancel: an answer for an older one is ignored
    property int probeGen: 0 // the same for the probe, new at each reset
    property int startSentGen: -1 // the gen whose `record start` went out
    property string recCmd: "" // the command our recording was started with: its stop and cancel go to the same
    // T of the open recording; set just before its `record start` is queued, so a cancel while starting cleans it up
    property string path: ""
    property bool stopAfterStart: false
    property var doneView: null
    property var probeWaiters: [] // then() of each probe() asked while one runs: all called with its one answer

    onEnabledChanged: root.reset()
    onCommandChanged: root.reset()
    Component.onCompleted: root.reset()
    // The shell's reload or end: our recording is cancelled, by a process of its own (the queue ends with us)
    Component.onDestruction: {
        if (root.ours || root.phase !== "idle") {
            if (root.validCommand(root.recCmd)) Quickshell.execDetached([root.recCmd, "record", "cancel"]);
            if (root.path !== "") Quickshell.execDetached(["rm", "-f", "--", root.path, root.path + ".done"]);
        }
    }

    // One word: a bare name looked up on PATH, or an absolute path; no option-like or ".." names. Called with the
    // value of the moment wherever a process starts (a binding read in onCommandChanged may not be updated yet)
    function validCommand(c: string): bool {
        return /^(?:[A-Za-z0-9._-]+|\/[A-Za-z0-9._\/-]+)$/.test(c) && !c.startsWith("-")
            && !c.split("/").some(p => /^\.+$/.test(p));
    }
    function cmdOk(): bool {
        return root.enabled && root.validCommand(root.command);
    }

    function setPhase(p: string) {
        if (root.phase === p) return;
        root.phase = p;
        console.log(`[Dictation] phase ${p}`);
    }

    // Off, or the command changed: end what runs, then probe again when on
    function reset() {
        if (root.ours || root.phase !== "idle") root.cancel();
        follower.running = false;
        followRestart.stop();
        root.probeGen += 1;
        root.probing = false;
        root.probeWaiters = [];
        root.backoff = 0;
        root.install = "";
        root.daemonUp = false;
        root.daemonKnown = false;
        root.daemonState = "unknown";
        if (root.cmdOk()) root.probe(null);
    }

    // ---- probe: `record stop --help` must offer --wait (the release with the .done contract), then
    // `status --format json` exit 0 with a class other than "stopped" means the daemon runs (Voxtype 1.3.2 exits 0
    // with no daemon too, printing class "stopped"). then(ok) is called once the answer is in; a probe asked while one
    // runs waits for that one's answer
    function probe(then) {
        if (!root.cmdOk()) {
            if (then) then(false);
            return;
        }
        if (then) root.probeWaiters = [...root.probeWaiters, then];
        if (root.probing) return;
        root.probing = true;
        const pg = root.probeGen;
        const cmd = root.command;
        const answer = ok => {
            const waiters = root.probeWaiters;
            root.probeWaiters = [];
            for (const w of waiters) w(ok);
        };
        root.run([cmd, "record", "stop", "--help"], true, (code, out) => {
            if (pg !== root.probeGen) return;
            if (code === 127) root.install = "not-installed";
            else if (!/(^|[^A-Za-z0-9-])--wait\b/.test(out.slice(0, 64 * 1024))) root.install = "too-old";
            else root.install = "ok";
            console.log(`[Dictation] probe: help exit ${code}, ${root.install}`);
            if (root.install !== "ok") {
                root.probing = false;
                follower.running = false;
                answer(false);
                return;
            }
            root.run([cmd, "status", "--format", "json"], true, (code2, out2) => {
                if (pg !== root.probeGen) return;
                root.probing = false;
                const cls = root.statusClass(out2);
                root.daemonUp = code2 === 0 && cls !== "stopped";
                root.daemonKnown = true;
                console.log(`[Dictation] probe: status exit ${code2}, ${cls}`);
                // Followed while installed, also when the daemon is down: its "stopped" -> "idle" brings it back
                if (!follower.running && root.validCommand(cmd)) {
                    follower.command = [cmd, "status", "--format", "json", "--follow"];
                    follower.running = true;
                }
                answer(root.available);
            });
        });
    }

    // The class of the first `status --format json` line in out: one of the known ones, else "unknown"
    function statusClass(out: string): string {
        let o = null;
        try { o = JSON.parse(String(out ?? "").slice(0, 4096).split("\n")[0]); } catch (e) { o = null; }
        const c = o !== null && typeof o === "object" ? o["class"] : undefined;
        return ["idle", "recording", "streaming", "transcribing", "stopped"].includes(c) ? c : "unknown";
    }


    // ---- the daemon's state, one JSON line per change
    property int backoff: 0
    Process {
        id: follower
        stdout: SplitParser {
            onRead: line => root.onStatusLine(line)
        }
        onRunningChanged: {
            if (follower.running || !root.enabled || root.install !== "ok") return;
            // Ended (or never started): its state is not known any more; probe again after 5 s, 30 s, then 120 s
            root.daemonState = "unknown";
            followRestart.interval = [5000, 30000][root.backoff] ?? 120000;
            root.backoff += 1;
            followRestart.restart();
        }
        onExited: (exitCode, exitStatus) => console.log(`[Dictation] status follow ended (exit code ${exitCode})`)
    }
    Timer {
        id: followRestart
        onTriggered: {
            if (root.enabled && !follower.running) root.probe(null);
        }
    }
    function onStatusLine(line: string) {
        if (line.length > 4096) return;
        let o = null;
        try { o = JSON.parse(line); } catch (e) { return; }
        if (o === null || typeof o !== "object") return;
        const c = o["class"];
        const known = ["idle", "recording", "streaming", "transcribing", "stopped"];
        root.daemonState = known.includes(c) ? c : "unknown";
        if (root.daemonState === "stopped") root.daemonUp = false;
        else if (root.daemonState !== "unknown") root.daemonUp = true;
        if (root.daemonState !== "unknown") root.daemonKnown = true;
        root.backoff = 0;
        if (!root.ours) return;
        // Our recording: busy, then idle again with no T.done is no speech (idleGrace); the daemon gone is the end
        if (["recording", "streaming", "transcribing"].includes(root.daemonState)) {
            root.sawBusy = true;
            idleGrace.stop();
        } else if (root.daemonState === "idle" && root.sawBusy) {
            idleGrace.restart();
        } else if (root.daemonState === "stopped") {
            // Asked once more before the recording is dropped: one line of the follow is not taken as the daemon gone
            const g = root.gen;
            root.run([root.recCmd, "status", "--format", "json"], true, (code, out) => {
                if (g !== root.gen || !root.ours) return;
                const cls = root.statusClass(out);
                if (code === 0 && cls !== "stopped") return;
                console.log("[Dictation] Voxtype stopped during the recording");
                root.cancel();
                root.fail("daemon-down");
            });
        }
    }

    // The daemon was busy with our recording since it began (set from the state it had then, then by the follow)
    property bool sawBusy: false
    // Long enough for a T.done written as the daemon turns idle to be read (the watch reloads it every 250 ms)
    Timer {
        id: idleGrace
        interval: 2000
        onTriggered: {
            if (!root.ours || root.daemonState !== "idle") return;
            console.log("[Dictation] Voxtype went idle with no completion record");
            root.finish("no-speech", "", "");
        }
    }

    // ---- start, stop, cancel

    function toggle() {
        if (root.phase === "idle") root.start();
        else if (root.phase === "starting" || root.phase === "recording") root.stop();
    }

    // true when a start is under way (its failure comes as failed(); "busy" while Voxtype records for someone else,
    // by the one-shot status begin() asks just before `record start`: the follow may lag, and our own cancel of a
    // moment ago may not be in it yet)
    function start(): bool {
        if (!root.cmdOk() || root.phase !== "idle") return false;
        root.pendingTranscript = "";
        root.gen += 1;
        const g = root.gen;
        root.stopAfterStart = false;
        root.setPhase("starting");
        if (root.available) root.begin(g);
        else root.probe(ok => {
            if (g !== root.gen) return;
            if (ok) root.begin(g);
            else {
                root.setPhase("idle");
                root.fail(root.why);
            }
        });
        return true;
    }

    function begin(g: int) {
        const cmd = root.command;
        root.recCmd = cmd;
        root.counter += 1;
        const t0 = Date.now();
        const file = `${root.dir}/d-${root.counter}-${t0}.txt`;
        // The folder 0700 (mkdir -m sets the mode only of a folder it makes), then the older recordings' files removed
        const prep = [["mkdir", "-p", "-m", "700", root.dir], ["chmod", "700", "--", root.dir],
            ["find", root.dir, "-maxdepth", "1", "-name", "d-*", "-delete"]];
        // Then Voxtype must be idle right now (the follow may lag): a start to a busy daemon exits 0 all the same, and
        // its file override would take the user's own recording when that one ends
        const idleCheck = then => root.run([cmd, "status", "--format", "json"], true, (code, out) => {
            if (g !== root.gen) return;
            const cls = root.statusClass(out);
            if (code === 0 && cls === "idle") return then();
            console.log(`[Dictation] not started: Voxtype is ${cls} (exit code ${code})`);
            root.setPhase("idle");
            root.fail(cls === "stopped" || code !== 0 ? "daemon-down" : "busy");
        });
        root.chain(g, prep, () => idleCheck(() => {
            root.startSentGen = g;
            root.path = file;
            // Exactly these flags: the file contract, no OSD of Voxtype's own, nothing submitted. Never an output mode
            // that types or pastes
            const argv = [cmd, "record", "start", "--file=" + file,
                "--no-osd", "--no-auto-submit", "--no-smart-auto-submit"];
            root.run(argv, false, code => {
                if (g !== root.gen) return;
                if (code !== 0) {
                    root.path = "";
                    root.startFailed("record start", code);
                    root.probe(null);
                    return;
                }
                // The follow may have told "recording" before this point: what it says now counts as the start
                root.sawBusy = ["recording", "streaming", "transcribing"].includes(root.daemonState);
                idleGrace.stop();
                root.ours = true;
                root.watchDone(g, file);
                root.setPhase("recording");
                // The longest recording, counted from here: still open then, it is cancelled (stop() ends the count)
                recordLimit.interval = root.timeoutSec * 1000;
                recordLimit.restart();
                if (root.stopAfterStart) root.stop();
            });
        }));
    }

    // Runs each argv in turn while the start is still the current one; then() once all exited 0
    function chain(g: int, steps, then) {
        if (steps.length === 0) return then();
        root.run(steps[0], false, code => {
            if (g !== root.gen) return;
            if (code !== 0) return root.startFailed(steps[0][0], code);
            root.chain(g, steps.slice(1), then);
        });
    }

    function logExit(what: string, code: int) {
        console.log(`[Dictation] ${what} (exit code ${code})`);
    }

    function startFailed(what: string, code: int) {
        console.log(`[Dictation] ${what} failed (exit code ${code})`);
        root.setPhase("idle");
        root.fail("error");
    }

    function stop() {
        if (root.phase === "starting") {
            root.stopAfterStart = true;
            return;
        }
        if (root.phase !== "recording" || !root.ours) return;
        // Always read once stopped, however long it was open: a recording too long is cancelled by recordLimit
        recordLimit.stop();
        // No --wait: the .done watch is the one reader of T.done (--wait would consume it)
        root.run([root.recCmd, "record", "stop"], false, code => root.logExit("record stop", code));
        root.setPhase("transcribing");
        resultTimeout.interval = root.timeoutSec * 1000;
        resultTimeout.restart();
    }

    // Drops the recording we started (Esc, the sidebar closed, shutdown). A recording we did not start is left alone
    function cancel() {
        if (!root.ours && root.phase === "idle") return;
        // Not sent before our `record start` went out: it would drop a recording the user started with Voxtype's key
        const sent = root.ours || root.startSentGen === root.gen;
        root.gen += 1;
        resultTimeout.stop();
        recordLimit.stop();
        idleGrace.stop();
        root.dropDoneView();
        if (sent) root.run([root.recCmd, "record", "cancel"], false, code => root.logExit("record cancel", code));
        // Also while starting once `record start` was queued (path is set then): that start runs before this cancel
        if (root.path !== "") {
            root.run(["rm", "-f", "--", root.path, root.path + ".done"], false, () => {});
            root.removeOverride(root.path);
        }
        root.path = "";
        root.ours = false;
        root.stopAfterStart = false;
        root.setPhase("idle");
    }

    // Voxtype 1.3.2 keeps a recording's --file override in its runtime folder until a stop reads it: across a restart
    // of its daemon, and through a `record cancel` sent while it is idle. Left there, the user's next recording with
    // Voxtype's own key would be written to our (removed) file instead of typed. Removed only while it still names our
    // file, with the two auto-submit overrides our start wrote beside it. Run at every end of ours with no transcript
    function removeOverride(file: string) {
        if (file === "") return;
        root.run(["sh", "-c", 'd="$XDG_RUNTIME_DIR/voxtype"; [ -n "$XDG_RUNTIME_DIR" ] || exit 0; '
            + '[ -f "$d/output_mode_override" ] && [ -r "$d/output_mode_override" ] || exit 0; '
            + '[ "$(head -c 4096 -- "$d/output_mode_override")" = "file:$1" ] || exit 0; '
            + 'rm -f -- "$d/output_mode_override" "$d/auto_submit_override" "$d/smart_auto_submit_override"',
            "sh", file], false, () => {});
    }

    // The longest recording (timeoutSec), armed when ours begins to record: nobody stopped it, so it is dropped
    Timer {
        id: recordLimit
        onTriggered: {
            if (!root.ours || root.phase !== "recording") return;
            // Voxtype already stopped on its own limit and is transcribing ours (or just went idle after it): the
            // result is on its way, so it is waited for as after a stop, not cancelled in the middle
            if (root.daemonState === "transcribing" || (root.daemonState === "idle" && root.sawBusy)) {
                console.log("[Dictation] the longest recording reached while Voxtype transcribes it, waiting");
                root.setPhase("transcribing");
                resultTimeout.interval = root.timeoutSec * 1000;
                resultTimeout.restart();
                return;
            }
            console.log("[Dictation] recording open for the longest recording, cancelled");
            root.cancel();
            root.fail("timeout");
        }
    }

    Timer {
        id: resultTimeout
        onTriggered: {
            if (!root.ours) return;
            console.log("[Dictation] no result in time");
            root.cancel();
            root.fail("timeout");
        }
    }

    // ---- the result: T.done, polled while the recording is ours (it also comes when Voxtype stops on its own)

    // One FileView per recording, its path never changed (a FileView whose path changes can give back stale text)
    property Component doneComponent: FileView {
        id: doneFile
        property int gen: 0
        printErrors: false
        onLoaded: root.onDone(doneFile.gen, doneFile.text())
    }
    property Component readComponent: FileView {
        blockLoading: true
        printErrors: false
    }

    function watchDone(g: int, file: string) {
        root.dropDoneView();
        root.doneView = root.doneComponent.createObject(root, { "gen": g, "path": file + ".done" });
    }
    function dropDoneView() {
        if (root.doneView !== null) root.doneView.destroy();
        root.doneView = null;
    }

    Timer {
        interval: 250
        repeat: true
        running: root.ours
        onTriggered: root.doneView?.reload()
    }

    function onDone(g: int, text: string) {
        if (g !== root.gen || !root.ours) return;
        let rec = null;
        if (text.length <= 4096) {
            try { rec = JSON.parse(text); } catch (e) { rec = null; }
        }
        let result = "error";
        let out = "";
        let detail = "";
        if (rec === null || typeof rec !== "object" || Array.isArray(rec)) {
            console.log(`[Dictation] the completion record could not be read (${text.length} bytes)`);
        } else if (rec.status === "ok") {
            const f = root.readComponent.createObject(root, { "path": root.path });
            out = root.clean(f.text());
            f.destroy();
            result = out === "" ? "no-speech" : "ok";
        } else if (rec.status === "empty") {
            result = "no-speech";
        } else {
            const msg = typeof rec.message === "string" ? rec.message : "";
            console.log(`[Dictation] Voxtype reported a failure (message: ${msg.length} chars)`);
            detail = root.clean(msg.slice(0, 4096)).replace(/\s+/g, " ").slice(0, 120).trim();
        }
        root.finish(result, out, detail);
    }

    // The end of our recording, read or inferred: its files removed, idle, then the transcript or the failure
    function finish(result: string, out: string, detail: string) {
        const file = root.path;
        console.log(`[Dictation] result ${result} (${out.length} chars)`);
        root.gen += 1;
        resultTimeout.stop();
        recordLimit.stop();
        idleGrace.stop();
        root.dropDoneView();
        if (file !== "") root.run(["rm", "-f", "--", file, file + ".done"], false, () => {});
        // No transcript (also an inferred end: no speech after a daemon restart, with no stop of ours to read it)
        if (result !== "ok") root.removeOverride(file);
        root.path = "";
        root.ours = false;
        root.setPhase("idle");
        if (result === "ok") {
            root.pendingTranscript = out;
            root.transcript(out);
        } else {
            root.fail(result, detail);
        }
    }

    // failed(key), with failDetail set for its handlers ("" unless Voxtype said why)
    function fail(key: string, detail) {
        root.failDetail = typeof detail === "string" ? detail : "";
        root.failed(key);
    }

    // The kept transcript, once: the sidebar that puts it in its input takes it (also one made after it came)
    function takeTranscript(): string {
        const t = root.pendingTranscript;
        root.pendingTranscript = "";
        return t;
    }

    // At most 64 KiB read, no control characters but the newline (and no bidi overrides), trimmed, then the cap
    function clean(text: string): string {
        const t = text.slice(0, 64 * 1024)
            .replace(/[\u0000-\u0009\u000B-\u001F\u007F-\u009F\u200E\u200F\u202A-\u202E\u2066-\u2069]/g, "")
            .trim();
        return t.slice(0, root.maxChars).trim();
    }

    // ---- one process at a time, in order. then(exitCode, stdout); 127 when the program could not be started
    property var jobs: []
    function run(argv, collect: bool, then) {
        root.jobs = [...root.jobs, { "argv": argv, "collect": collect, "then": then }];
        if (runner.job === null) root.nextJob();
    }
    // Never while a job runs: a job's then() may queue (and so start) the next one before jobEnded asks for it
    function nextJob() {
        if (runner.job !== null || root.jobs.length === 0) return;
        const job = root.jobs[0];
        root.jobs = root.jobs.slice(1);
        // The last check before a start: Voxtype's command must still be one word (mkdir, chmod, find and rm are ours)
        if (!["mkdir", "chmod", "find", "rm"].includes(job.argv[0]) && !root.validCommand(job.argv[0])) {
            try { job.then(127, ""); } catch (e) { console.warn("[Dictation] " + e); }
            Qt.callLater(root.nextJob);
            return;
        }
        runner.job = job;
        runner.didStart = false;
        runner.exited = false;
        runner.streamDone = !job.collect;
        runner.code = -1;
        runner.command = job.argv;
        runner.running = true;
        jobWatchdog.restart();
    }
    function jobEnded() {
        const job = runner.job;
        if (job === null) return;
        runner.job = null;
        jobWatchdog.stop();
        const out = job.collect && runner.didStart ? collector.text : "";
        try { job.then(runner.code, out); } catch (e) { console.warn("[Dictation] " + e); }
        root.nextJob();
    }
    Process {
        id: runner
        property var job: null
        property bool didStart: false
        property bool exited: false
        property bool streamDone: true
        property int code: -1
        stdout: StdioCollector {
            id: collector
            onStreamFinished: {
                runner.streamDone = true;
                if (runner.exited) root.jobEnded();
            }
        }
        onStarted: runner.didStart = true
        onExited: (exitCode, exitStatus) => {
            runner.code = exitCode;
            runner.exited = true;
            if (runner.streamDone) root.jobEnded();
        }
        onRunningChanged: {
            // Not started at all (Quickshell then sends no exit): taken as the shell's "not found"
            if (!runner.running && !runner.didStart && runner.job !== null) {
                runner.code = 127;
                Qt.callLater(root.jobEnded);
            }
        }
    }
    // A Voxtype that does not answer does not hold the queue: killed after 15 s
    Timer {
        id: jobWatchdog
        interval: 15000
        onTriggered: {
            if (runner.running) runner.signal(9);
            else root.jobEnded(); // ended, but its output never closed
        }
    }
}
